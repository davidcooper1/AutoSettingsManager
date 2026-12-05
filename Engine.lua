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
	elseif Rules.IsAddOnStateAction(action) then
		return ns.AddOnState:IsEnabled(action.addon) and "Enabled" or "Disabled"
	elseif action.kind == "swapspec" then
		local active = ns.SpecSwap:Active()
		return active and ns.SpecSwap:Label(active)
	elseif action.kind == "talentbuild" then
		if ns.Talents:IsActive(action) then
			return select(2, Rules.ActionLabel(action))
		end
		return (ns.Talents:GetActiveName(action.specID))
	elseif action.kind == "equipset" then
		-- Two sets can hold the same gear; the target counts if it's equipped.
		local set = ns.EquipSets:Find(action)
		if set and set.isEquipped then
			return set.name
		end
		return ns.EquipSets:GetEquippedName()
	end
	local entry = ns.AceDB:FindDatabase(action)
	return entry and ns.AceDB:GetCurrentProfile(entry)
end

local function DesiredValue(action)
	if action.kind == "editmode" then
		return action.layout
	elseif Rules.IsAddOnStateAction(action) then
		return action.kind == "enableaddon" and "Enabled" or "Disabled"
	elseif action.kind == "equipset" then
		local set = ns.EquipSets:Find(action)
		return set and set.name
	elseif action.kind == "talentbuild" or action.kind == "swapspec" then
		return select(2, Rules.ActionLabel(action))
	end
	return action.profile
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
		elseif not Rules.ActionAppliesNow(action) then
			-- e.g. a talent build for another spec: nothing to do here.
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
	local rules, labels = ns:GetAllRules()
	return Rules.EvaluateAll(rules, ns.GetContext(), labels)
end

function ns:PlanForMatches(statuses)
	local sources = {}
	for i, rule in ipairs((ns:GetAllRules())) do
		if statuses[i].state == "match" then
			Rules.Expand(rule.actions, ns:GetActions(), i, sources)
		end
	end
	-- Encounter Talents run after every rule, so they win for talents.
	local build = ns.Encounters and ns.Encounters:CurrentBuild()
	if build then
		table.insert(sources, { action = build })
	end
	return ns:BuildPlan(sources)
end

local function PlanSignature(plan)
	local parts = {}
	for _, c in ipairs(plan.changes) do
		table.insert(parts, c.label .. "=" .. tostring(c.to))
	end
	return table.concat(parts, ";")
end

local function ChangeLines(plan)
	local lines = {}
	for _, c in ipairs(plan.changes) do
		local from = c.from and ("|cff9d9d9d" .. c.from .. "|r" .. ARROW) or ""
		table.insert(lines, BULLET .. "|cffffd100" .. c.label .. ":|r " .. from .. "|cffffffff" .. c.to .. "|r")
	end
	return table.concat(lines, "\n")
end

-- The dialog's own text is always centered, so the heading and the list of
-- changes go in a left-aligned block passed as StaticPopup_Show's
-- insertedFrame, which the dialog centers under its (empty) text.
-- Dialog width: "wide" makes GameDialogMixin:GetInitialWidth return 420
-- instead of 320, and "wideText" sizes the text area to 360 to match. The
-- block uses that 360px text area, leaving the usual margin to the border.
local CONTENT_WIDTH = 360
local changeList = CreateFrame("Frame")
changeList:Hide()

changeList.heading = changeList:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
changeList.heading:SetPoint("TOPLEFT")
changeList.heading:SetWidth(CONTENT_WIDTH)
changeList.heading:SetJustifyH("LEFT")
changeList.heading:SetText("|cffffd100" .. ns.TITLE .. "|r wants to make these changes:")

changeList.text = changeList:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
changeList.text:SetPoint("TOPLEFT", changeList.heading, "BOTTOMLEFT", 0, -10)
changeList.text:SetWidth(CONTENT_WIDTH)
changeList.text:SetJustifyH("LEFT")
changeList.text:SetJustifyV("TOP")
changeList.text:SetSpacing(2)

local function ChangeListFrame(plan)
	changeList.text:SetText(ChangeLines(plan))
	local height = changeList.heading:GetStringHeight() + 10 + changeList.text:GetStringHeight() + 6
	changeList:SetSize(CONTENT_WIDTH, height)
	return changeList
end

-- ---------------------------------------------------------------------------
-- Applying
-- ---------------------------------------------------------------------------
local pendingAfterCombat

-- Applies the plan's changes. Each one is re-checked first, so anything that
-- has already become true (or can no longer be applied) is skipped, and chat
-- only reports the changes that were actually made.
function ns:ApplyPlan(plan)
	if InCombatLockdown() then
		pendingAfterCombat = plan
		return
	end
	for _, c in ipairs(plan.changes) do
		local action = c.action
		if not Rules.ActionProblem(action) and Rules.ActionAppliesNow(action)
			and CurrentValue(action) ~= DesiredValue(action) then
			local ok
			if action.kind == "editmode" then
				ok = ns.EditMode:Apply(action)
			elseif Rules.IsAddOnStateAction(action) then
				ok = ns.AddOnState:Apply(action)
			elseif action.kind == "equipset" then
				ok = ns.EquipSets:Apply(action)
			elseif action.kind == "talentbuild" then
				ok = ns.Talents:Apply(action)
			elseif action.kind == "swapspec" then
				ok = ns.SpecSwap:Apply(action)
			else
				ok = ns.AceDB:Apply(action)
			end
			if ok then
				if Rules.IsAddOnStateAction(action) then
					ns:Print(c.label .. " " .. c.to:lower() .. ".")
				elseif action.kind == "equipset" then
					ns:Print("Equipped " .. c.to .. ".")
				elseif action.kind == "talentbuild" then
					ns:Print("Talent build set to " .. c.to .. ".")
				elseif action.kind == "swapspec" then
					ns:Print("Switching specialization to " .. c.to .. ".")
				else
					ns:Print(c.label .. " set to " .. c.to .. ".")
				end
			end
		end
	end
	ns:Fire("StateChanged")
	-- Enabling or disabling an addon only takes effect after a reload.
	if ns.reloadNeeded then
		ns.reloadNeeded = false
		StaticPopup_Show("AUTOSETTINGSMANAGER_RELOAD")
	end
end

StaticPopupDialogs.AUTOSETTINGSMANAGER_RELOAD = {
	text = "Addons were enabled or disabled. Reload the UI now for the change to take effect?",
	button1 = RELOADUI or "Reload UI",
	button2 = "Later",
	OnAccept = function()
		ReloadUI()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

StaticPopupDialogs[DIALOG] = {
	text = "%s",
	wide = true,
	wideText = true,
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
		if reason == "settings" and pendingAfterCombat == nil then
			pendingAfterCombat = "settings"
		elseif type(pendingAfterCombat) ~= "table" then
			pendingAfterCombat = "evaluate"
		end
		return
	end
	-- Pick up databases created since the last check.
	ns.AceDB:WatchProfiles()
	local ctx = ns.GetContext()
	local rules, labels = ns:GetAllRules()
	local statuses = Rules.EvaluateAll(rules, ctx, labels)
	local plan = ns:PlanForMatches(statuses)
	ns:Fire("StatusChanged")

	-- A setting was changed by hand (not the situation): only rules set to
	-- Always put it back. Other rules wait for the situation to change.
	if reason == "settings" then
		local kept = {}
		for _, c in ipairs(plan.changes) do
			if c.ruleIndex and rules[c.ruleIndex] and Rules.IsAlways(rules[c.ruleIndex]) then
				table.insert(kept, c)
			end
		end
		if #kept == 0 then
			return
		end
		plan.changes = kept
	end

	local key = ns.ContextSignature(ctx) .. "#" .. PlanSignature(plan)
	if reason ~= "manual" and key == lastPromptKey then
		return
	end
	lastPromptKey = key

	-- Only prompt for changes that would actually do something. Actions that
	-- can't be applied are flagged on the settings page, not here.
	if #plan.changes == 0 then
		return
	end

	if ns.db.options.promptOnMatch == false then
		ns:ApplyPlan(plan)
		return
	end

	-- Changes from rules with Bypass Confirmation are applied straight away;
	-- the rest are listed in the dialog.
	local now, ask = {}, {}
	for _, c in ipairs(plan.changes) do
		local rule = c.ruleIndex and rules[c.ruleIndex]
		if rule and rule.bypassConfirm and Rules.CanBypass(c.action) then
			table.insert(now, c)
		else
			table.insert(ask, c)
		end
	end
	if #now > 0 then
		ns:ApplyPlan({ changes = now, problems = {} })
	end
	if #ask == 0 then
		return
	end
	plan.changes = ask
	StaticPopup_Hide(DIALOG)
	StaticPopup_Show(DIALOG, "", nil, plan, ChangeListFrame(plan))
end

-- "Run Now" on a rule: apply its actions straight away, ignoring its conditions.
-- actions: the pre-built actions to use for "Run Action" (the page's draft).
function ns:RunRule(rule, actions)
	local sources = Rules.Expand(rule.actions, actions or ns:GetActions())
	local plan = ns:BuildPlan(sources)
	if #plan.changes > 0 then
		ns:ApplyPlan(plan)
	end
end

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------
-- reason "settings": only a setting changed (see Evaluate). If the
-- situation changed too while waiting, a full check runs instead.
local timer, pendingReason
local function Schedule(delay, reason)
	if timer then
		timer:Cancel()
	end
	if reason ~= "settings" or (pendingReason and pendingReason ~= "settings") then
		pendingReason = "auto"
	else
		pendingReason = "settings"
	end
	timer = C_Timer.NewTimer(delay or 1.5, function()
		timer = nil
		local r = pendingReason
		pendingReason = nil
		ns:Evaluate(r)
	end)
end

-- Fired by the providers when a layout, profile or equipped gear changes,
-- whether by hand or by this addon (then there is nothing to do).
ns:RegisterCallback("SettingsChanged", function()
	if ns.db then
		Schedule(1.5, "settings")
	end
end)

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

-- Raid entries of Encounter Talents react to walking into a boss's area
-- (the minimap's subzone). Nothing is done in combat (talents can't change
-- then), and only when this spec has any boss picks.
local function HasBossPicks()
	local data = ns:GetEncounterTalents()
	local specID = ns.Talents.CurrentSpecID()
	local spec = specID and data.bySpec and data.bySpec[specID]
	return spec ~= nil and next(spec.bosses) ~= nil
end

for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }) do
	ns:OnOptional(event, function()
		if not ns.db or InCombatLockdown() then
			return
		end
		if select(2, GetInstanceInfo()) == "raid" and HasBossPicks() then
			Schedule(0.5)
		end
	end)
end

ns:On("PLAYER_REGEN_ENABLED", function()
	local pending = pendingAfterCombat
	pendingAfterCombat = nil
	if pending == "evaluate" then
		Schedule(0.5)
	elseif pending == "settings" then
		Schedule(0.5, "settings")
	elseif type(pending) == "table" then
		ns:ApplyPlan(pending)
	elseif ns.db and select(2, GetInstanceInfo()) == "raid" and HasBossPicks() then
		-- Still in a boss's area now that combat is over?
		Schedule(0.5)
	end
end)

-- Called by the Save button with every tab. Rules being edited are never
-- evaluated; only saved rules are, so nothing runs while the player is still
-- building them.
function ns:SaveAll(rules, characterRules, actions, encounterTalents)
	ns.db.rules = rules
	ns.charDB.rules = characterRules
	if encounterTalents then
		ns.charDB.encounterTalents = encounterTalents
	end
	ns.db.actions = actions
	lastPromptKey = nil
	ns:Fire("StatusChanged")
	Schedule(0.5)
end
