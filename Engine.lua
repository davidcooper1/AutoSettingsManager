local _, ns = ...

local Rules = ns.Rules
local DIALOG = "AUTOSETTINGSMANAGER_CONFIRM_CHANGES"

local ARROW = " > "
local BULLET = "- "

-- ---------------------------------------------------------------------------
-- Planning
-- ---------------------------------------------------------------------------
local function CurrentValue(action)
	if action.kind == "editmode" then
		return ns.EditMode:GetActiveLayoutName()
	end
	local entry = ns.AceDB:FindDatabase(action)
	return entry and ns.AceDB:GetCurrentProfile(entry)
end

local function DesiredValue(action)
	return action.kind == "editmode" and action.layout or action.profile
end

-- Builds the list of changes for a set of actions. Later actions on the same
-- target replace earlier ones. Actions already in effect are left out.
function ns:BuildPlan(actionSources)
	local final, order = {}, {}
	for _, src in ipairs(actionSources) do
		local target = Rules.ActionTarget(src.action)
		if not final[target] then
			table.insert(order, target)
		end
		final[target] = src
	end
	local plan = { changes = {}, problems = {} }
	for _, target in ipairs(order) do
		local src = final[target]
		local action = src.action
		local label, value = Rules.ActionLabel(action)
		local problem = Rules.ActionProblem(action)
		if problem then
			table.insert(plan.problems, { label = label, text = problem, ruleIndex = src.ruleIndex })
		else
			local current = CurrentValue(action)
			if current ~= DesiredValue(action) then
				table.insert(plan.changes, {
					action = action, label = label, from = current, to = value, ruleIndex = src.ruleIndex,
				})
			end
		end
	end
	return plan
end

function ns:GetStatuses()
	return Rules.EvaluateAll(ns:GetRules(), ns.GetContext())
end

function ns:PlanForMatches(statuses)
	local sources = {}
	for i, rule in ipairs(ns:GetRules()) do
		if statuses[i].state == "match" then
			for _, action in ipairs(rule.actions) do
				table.insert(sources, { action = action, ruleIndex = i })
			end
		end
	end
	return ns:BuildPlan(sources)
end

local function PlanSignature(plan)
	local parts = {}
	for _, c in ipairs(plan.changes) do
		table.insert(parts, c.label .. "=" .. tostring(c.to))
	end
	for _, p in ipairs(plan.problems) do
		table.insert(parts, "!" .. p.text)
	end
	return table.concat(parts, ";")
end

local function DescribePlan(plan, intro)
	local lines = { intro }
	if #plan.changes > 0 then
		table.insert(lines, "")
		for _, c in ipairs(plan.changes) do
			local from = c.from and ("|cff9d9d9d" .. c.from .. "|r" .. ARROW) or ""
			table.insert(lines, BULLET .. "|cffffd100" .. c.label .. ":|r " .. from .. "|cffffffff" .. c.to .. "|r")
		end
	end
	if #plan.problems > 0 then
		table.insert(lines, "")
		table.insert(lines, "|cffff4040These actions can't be applied:|r")
		for _, p in ipairs(plan.problems) do
			table.insert(lines, BULLET .. "|cffff4040" .. p.text .. "|r")
		end
	end
	return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------------------
-- Applying
-- ---------------------------------------------------------------------------
local pendingAfterCombat

function ns:ApplyPlan(plan)
	if InCombatLockdown() then
		pendingAfterCombat = plan
		ns:Print("In combat; changes will be applied when combat ends.")
		return
	end
	for _, c in ipairs(plan.changes) do
		local ok
		if c.action.kind == "editmode" then
			ok = ns.EditMode:Apply(c.action)
		else
			ok = ns.AceDB:Apply(c.action)
		end
		if ok then
			ns:Print(c.label .. " set to " .. c.to .. ".")
		else
			ns:Print("|cffff4040Couldn't apply " .. c.label .. ".|r")
		end
	end
	ns:Fire("StateChanged")
end

StaticPopupDialogs[DIALOG] = {
	text = "%s",
	button1 = "Apply",
	button2 = "Not Now",
	OnAccept = function(_, data)
		if data then
			ns:ApplyPlan(data)
		end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = false,
	preferredIndex = 3,
}

local lastPromptKey

-- Checks every rule against the current character and asks before changing anything.
function ns:Evaluate(reason)
	if not ns.db then
		return
	end
	if InCombatLockdown() then
		pendingAfterCombat = "evaluate"
		return
	end
	local ctx = ns.GetContext()
	local statuses = Rules.EvaluateAll(ns:GetRules(), ctx)
	local plan = ns:PlanForMatches(statuses)
	ns:Fire("StatusChanged")

	local key = ns.ContextSignature(ctx) .. "#" .. PlanSignature(plan)
	if reason ~= "manual" and key == lastPromptKey then
		return
	end
	lastPromptKey = key

	if #plan.changes == 0 then
		if #plan.problems > 0 then
			ns:Print(DescribePlan(plan, "Matching rules have actions that can't be applied:"))
		elseif reason == "manual" then
			ns:Print("Everything already matches your rules.")
		end
		return
	end

	if ns.db.options.promptOnMatch == false then
		ns:ApplyPlan(plan)
		return
	end
	StaticPopup_Hide(DIALOG)
	StaticPopup_Show(DIALOG, DescribePlan(plan, "|cffffd100" .. ns.TITLE .. "|r wants to make these changes:"), nil, plan)
end

-- "Run Now" on a rule: apply its actions straight away, ignoring its conditions.
function ns:RunRule(rule)
	local sources = {}
	for _, action in ipairs(rule.actions) do
		table.insert(sources, { action = action })
	end
	local plan = ns:BuildPlan(sources)
	for _, p in ipairs(plan.problems) do
		ns:Print("|cffff4040" .. p.text .. "|r")
	end
	if #plan.changes == 0 then
		if #plan.problems == 0 then
			ns:Print("Nothing to change; this rule's settings are already active.")
		end
		return
	end
	ns:ApplyPlan(plan)
end

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------
local timer
local function Schedule(delay)
	if timer then
		timer:Cancel()
	end
	timer = C_Timer.NewTimer(delay or 1.5, function()
		timer = nil
		ns:Evaluate("auto")
	end)
end

ns:On("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
	-- Give other addons a moment to create their AceDB databases.
	Schedule((isLogin or isReload) and 4 or 2)
end)

for _, event in ipairs({
	"ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED",
	"DISPLAY_SIZE_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED",
}) do
	ns:OnOptional(event, function() Schedule() end)
end

ns:OnOptional("PLAYER_SPECIALIZATION_CHANGED", function(_, unit)
	if unit == nil or unit == "player" then
		Schedule()
	end
end)

ns:On("PLAYER_REGEN_ENABLED", function()
	local pending = pendingAfterCombat
	pendingAfterCombat = nil
	if pending == "evaluate" then
		Schedule(0.5)
	elseif type(pending) == "table" then
		ns:ApplyPlan(pending)
	end
end)

-- Rule edits don't prompt while the player is still editing; once the
-- Settings window closes, check again.
local rulesEdited = false
ns:RegisterCallback("RulesChanged", function()
	rulesEdited = true
	ns:Fire("StatusChanged")
end)

function ns:OnSettingsClosed()
	if rulesEdited then
		rulesEdited = false
		Schedule(0.5)
	end
end
