local _, ns = ...

-- Rule shape (saved in AutoSettingsManagerDB.rules):
--   { id, root = node, actions = { action, ... } }
-- node:
--   { kind = "empty" }
--   { kind = "cond", type = "class", op = "is", value = "MAGE" }
--   { kind = "group", logic = "AND" | "OR", children = { node, ... } }
-- action:
--   { kind = "editmode", layout = "Raid" }
--   { kind = "addon", addon = "Plater", sv = "PlaterDB", addonTitle = "Plater", profile = "Raid" }

local Rules = {}
ns.Rules = Rules

function Rules.Empty()
	return { kind = "empty" }
end

function Rules.Condition(typeKey)
	local t = ns.ConditionTypeByKey[typeKey]
	return { kind = "cond", type = typeKey, op = t and t.ops[1] or "is", value = (t and t.noValue) or nil }
end

function Rules.Group(logic, children)
	return { kind = "group", logic = logic, children = children or {} }
end

-- A rule whose condition is Always: its settings are kept in place.
function Rules.IsAlways(rule)
	return rule.root and rule.root.kind == "cond" and rule.root.type == "always"
end

function Rules.NewRule()
	return { id = ns:NewID(), root = Rules.Empty(), actions = {} }
end

-- Groups with one child collapse into that child; empty groups disappear.
local function Normalize(node)
	if node.kind ~= "group" then
		return node
	end
	local kept = {}
	for _, child in ipairs(node.children) do
		local n = Normalize(child)
		if n then
			table.insert(kept, n)
		end
	end
	node.children = kept
	if #kept == 0 then
		return nil
	elseif #kept == 1 then
		return kept[1]
	end
	return node
end

function Rules.Normalize(rule)
	rule.root = Normalize(rule.root) or Rules.Empty()
end

-- A group inside a group with the same AND/OR adds nothing:
-- A AND (B AND C) is A AND B AND C. Merge such groups into their parent,
-- keeping the conditions in place. Returns how many groups were merged.
local function Flatten(node)
	if node.kind ~= "group" then
		return 0
	end
	local merged, kept = 0, {}
	for _, child in ipairs(node.children) do
		merged = merged + Flatten(child)
		if child.kind == "group" and child.logic == node.logic then
			for _, grandchild in ipairs(child.children) do
				table.insert(kept, grandchild)
			end
			merged = merged + 1
		else
			table.insert(kept, child)
		end
	end
	node.children = kept
	return merged
end

function Rules.Simplify(rule)
	Rules.Normalize(rule)
	local merged = Flatten(rule.root)
	Rules.Normalize(rule)
	return merged
end

-- Finds node in rule; returns parent group (or nil for root) and index.
function Rules.Locate(rule, target)
	local function walk(node, parent, index)
		if node == target then
			return true, parent, index
		end
		if node.kind == "group" then
			for i, child in ipairs(node.children) do
				local found, p, idx = walk(child, node, i)
				if found then
					return found, p, idx
				end
			end
		end
	end
	local found, parent, index = walk(rule.root, nil, nil)
	if found then
		return parent, index
	end
end

function Rules.Replace(rule, target, replacement)
	local parent, index = Rules.Locate(rule, target)
	if parent then
		if replacement then
			parent.children[index] = replacement
		else
			table.remove(parent.children, index)
		end
	elseif rule.root == target then
		rule.root = replacement or Rules.Empty()
	end
	Rules.Normalize(rule)
end

-- The "+ AND" / "+ OR" buttons: a condition becomes a group with a new empty
-- slot. Inside a group of the same logic we just add a sibling.
-- Group nesting is limited to two levels: the top group can contain groups,
-- but those child groups can't. depth is the condition's depth in the tree
-- (0 = the rule's root, 1 = inside the top group, 2 = inside a child group).
Rules.MAX_GROUP_DEPTH = 2

function Rules.CanNestAt(depth)
	return depth < Rules.MAX_GROUP_DEPTH
end

local function DepthOf(rule, target)
	local depth = 0
	local function walk(node, d)
		if node == target then
			depth = d
			return true
		end
		if node.kind == "group" then
			for _, child in ipairs(node.children) do
				if walk(child, d + 1) then
					return true
				end
			end
		end
	end
	walk(rule.root, 0)
	return depth
end

function Rules.Extend(rule, target, logic)
	local parent, index = Rules.Locate(rule, target)
	if parent and parent.logic == logic then
		table.insert(parent.children, index + 1, Rules.Empty())
	elseif Rules.CanNestAt(DepthOf(rule, target)) then
		Rules.Replace(rule, target, Rules.Group(logic, { target, Rules.Empty() }))
	end
end

-- ---------------------------------------------------------------------------
-- Evaluation
-- ---------------------------------------------------------------------------
local function EvalCondition(node, ctx)
	if node.type == "always" then
		return true
	end
	if node.value == nil then
		return nil
	end
	local current = ctx[node.type]
	if node.type == "resolution" and node.op ~= "is" then
		local cw, ch = ns.ParseResolution(current)
		local w, h = ns.ParseResolution(node.value)
		if not cw or not w then
			return false
		end
		if node.op == "is at least" then
			return cw >= w and ch >= h
		end
		return cw <= w and ch <= h
	end
	if node.op == "is not" then
		return current ~= node.value
	end
	return current == node.value
end

-- Returns true, false, or nil when the rule isn't complete yet.
function Rules.Eval(node, ctx)
	if node.kind == "empty" then
		return nil
	elseif node.kind == "cond" then
		return EvalCondition(node, ctx)
	end
	if #node.children == 0 then
		return nil
	end
	local sawNil, sawTrue, sawFalse = false, false, false
	for _, child in ipairs(node.children) do
		local r = Rules.Eval(child, ctx)
		if r == nil then
			sawNil = true
		elseif r then
			sawTrue = true
		else
			sawFalse = true
		end
	end
	if node.logic == "AND" then
		if sawFalse then return false end
		if sawNil then return nil end
		return true
	end
	if sawTrue then return true end
	if sawNil then return nil end
	return false
end

-- Conditions a rule can't match without (reachable through AND groups only).
-- Is this part of a rule ruled out by facts (conditions already true in
-- earlier matched rules)? Returns the facts responsible, or nil.
--   a condition is ruled out when a fact conflicts with it;
--   an AND group when any of its children is;
--   an OR group only when every one of its children is.
local function RuledOut(node, facts)
	if node.kind == "cond" then
		for _, f in ipairs(facts) do
			if Rules.Conflicts(f.cond, node) then
				return { f }
			end
		end
	elseif node.kind == "group" and node.logic == "AND" then
		for _, child in ipairs(node.children) do
			local why = RuledOut(child, facts)
			if why then
				return why
			end
		end
	elseif node.kind == "group" and node.logic == "OR" and #node.children > 0 then
		local all = {}
		for _, child in ipairs(node.children) do
			local why = RuledOut(child, facts)
			if not why then
				return nil
			end
			for _, f in ipairs(why) do
				table.insert(all, f)
			end
		end
		return all
	end
	return nil
end

-- "Account Rule 2 matched on Class is Mage and Account Rule 3 matched on
-- Role is Tank, so this rule can't match." Facts from one rule are joined:
-- "Account Rule 2 matched on Class is Mage and Role is Tank".
local function SkipReason(why, labels)
	local order, byRule, seen = {}, {}, {}
	for _, f in ipairs(why) do
		local text = Rules.ConditionText(f.cond)
		if not byRule[f.ruleIndex] then
			byRule[f.ruleIndex] = {}
			table.insert(order, f.ruleIndex)
		end
		local key = f.ruleIndex .. "\0" .. text
		if not seen[key] then
			seen[key] = true
			table.insert(byRule[f.ruleIndex], text)
		end
	end
	local parts = {}
	for _, index in ipairs(order) do
		local name = labels and labels[index] or ("Rule " .. index)
		table.insert(parts, name .. " matched on " .. table.concat(byRule[index], " and "))
	end
	return table.concat(parts, " and ") .. ", so this rule can't match."
end

local function TrueConditions(node, ctx, out)
	if node.kind == "cond" then
		if EvalCondition(node, ctx) == true then
			table.insert(out, node)
		end
	elseif node.kind == "group" then
		for _, child in ipairs(node.children) do
			TrueConditions(child, ctx, out)
		end
	end
	return out
end

-- Does fact (already true in an earlier rule) rule out requirement c?
function Rules.Conflicts(fact, c)
	if fact.value == nil or c.value == nil or fact.type == "always" or c.type == "always" then
		return false
	end
	local fIs, cIs = fact.op == "is", c.op == "is"
	local fNot, cNot = fact.op == "is not", c.op == "is not"
	if fact.type == c.type then
		if fact.type == "resolution" and (not fIs or not cIs) then
			return false
		end
		if fIs and cIs then return fact.value ~= c.value end
		if fIs and cNot then return fact.value == c.value end
		if fNot and cIs then return fact.value == c.value end
		return false
	end
	-- Class vs specialization, in either direction.
	local class, spec
	if fact.type == "class" and c.type == "spec" then
		class, spec = fact, c
	elseif fact.type == "spec" and c.type == "class" then
		class, spec = c, fact
	else
		return false
	end
	local specClass = ns.GetSpecClassFile(spec.value)
	if not specClass or spec.op ~= "is" then
		return false
	end
	if class.op == "is" then
		return specClass ~= class.value
	end
	return specClass == class.value
end

function Rules.ConditionText(c)
	if c.type == "always" then
		return "Always"
	end
	local t = ns.ConditionTypeByKey[c.type]
	return (t and t.label or c.type) .. " " .. c.op .. " " .. ns.FormatValue(c.type, c.value)
end

-- Evaluates every rule top to bottom.
-- Returns statuses[i] = { state = "match"|"skip"|"nomatch"|"incomplete", reason }
-- labels: optional names for the rules, used in conflict messages.
function Rules.EvaluateAll(rules, ctx, labels)
	local facts, statuses = {}, {}
	for i, rule in ipairs(rules) do
		local status
		local why = RuledOut(rule.root, facts)
		if why then
			status = { state = "skip", reason = SkipReason(why, labels) }
		end
		if not status then
			local result = Rules.Eval(rule.root, ctx)
			if result == true then
				status = { state = "match" }
				for _, c in ipairs(TrueConditions(rule.root, ctx, {})) do
					table.insert(facts, { cond = c, ruleIndex = i })
				end
			elseif result == false then
				status = { state = "nomatch" }
			else
				status = { state = "incomplete" }
			end
		end
		statuses[i] = status
	end
	return statuses
end

-- ---------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------
-- A pre-built action from the Actions tab: { id, name, steps = { action, ... } }.
-- Steps use every action type except "runaction".
function Rules.NewPrebuilt()
	return { id = ns:NewID(), name = "", steps = {} }
end

function Rules.FindPrebuilt(actions, id)
	for _, p in ipairs(actions or {}) do
		if p.id == id then
			return p
		end
	end
end

function Rules.PrebuiltName(p)
	return (p and p.name and strtrim(p.name) ~= "") and p.name or "Unnamed action"
end

-- Replaces each "Run Action" with the steps of the action it names.
-- Returns a list of { action, ruleIndex }.
function Rules.Expand(list, actions, ruleIndex, out)
	out = out or {}
	for _, action in ipairs(list) do
		if action.kind == "runaction" then
			local p = Rules.FindPrebuilt(actions, action.actionId)
			if p then
				for _, step in ipairs(p.steps) do
					if step.kind ~= "runaction" then
						table.insert(out, { action = step, ruleIndex = ruleIndex })
					end
				end
			end
		else
			table.insert(out, { action = action, ruleIndex = ruleIndex })
		end
	end
	return out
end

function Rules.IsAddOnStateAction(action)
	return action.kind == "enableaddon" or action.kind == "disableaddon"
end

-- Actions on the same target replace each other (the later rule wins), so
-- enabling and disabling the same addon share a target.
function Rules.ActionTarget(action)
	if action.kind == "editmode" then
		return "editmode"
	elseif Rules.IsAddOnStateAction(action) then
		return "addonstate:" .. tostring(action.addon)
	elseif action.kind == "equipset" then
		return "equipset"
	elseif action.kind == "swapspec" then
		return "spec"
	elseif action.kind == "talentbuild" then
		-- One build per spec can be active.
		return "talentbuild:" .. tostring(action.specID)
	end
	return "addon:" .. tostring(action.sv or action.addon)
end

function Rules.ActionLabel(action)
	if action.kind == "editmode" then
		return "Edit Mode layout", action.layout or "?"
	elseif Rules.IsAddOnStateAction(action) then
		return action.addonTitle or action.addon or "Addon", action.kind == "enableaddon" and "Enabled" or "Disabled"
	elseif action.kind == "equipset" then
		local set = ns.EquipSets:Find(action)
		return "Equipment Set", set and set.name or action.setName or "?"
	elseif action.kind == "swapspec" then
		local value = ns.SpecSwap:Choice(action)
		return "Specialization", value and ns.SpecSwap:Label(value) or "?"
	elseif action.kind == "talentbuild" then
		local how, _, _, name = ns.Talents:Resolve(action)
		name = name or action.name or "?"
		if how == "fallback" then
			name = name .. " (in place of " .. (action.name or "?") .. ")"
		end
		return "Talent Build", name
	end
	return (action.addonTitle or action.addon or action.sv or "Addon") .. " profile", action.profile or "?"
end

-- Can this action be applied without the confirmation dialog when its rule
-- has Bypass Confirmation ticked? Switching specialization is a spell cast,
-- which needs a click, so it always asks.
function Rules.CanBypass(action)
	return action.kind ~= "swapspec"
end

-- A note about an action that still works (shown in orange), or nil.
function Rules.ActionWarning(action)
	if action.kind == "talentbuild" then
		return ns.Talents:GetWarning(action)
	end
end

-- False when an action has nothing to do in the current situation (a talent
-- build for a spec the character isn't in right now).
function Rules.ActionAppliesNow(action)
	if action.kind == "talentbuild" then
		return ns.Talents:AppliesNow(action)
	end
	return true
end

function Rules.ActionProblem(action, actions)
	if action.kind == "runaction" then
		if not action.actionId then
			return "No action selected."
		end
		if not Rules.FindPrebuilt(actions or ns:GetActions(), action.actionId) then
			return "The action this used has been deleted."
		end
		return nil
	elseif action.kind == "editmode" then
		return ns.EditMode:GetProblem(action)
	elseif Rules.IsAddOnStateAction(action) then
		return ns.AddOnState:GetProblem(action)
	elseif action.kind == "equipset" then
		return ns.EquipSets:GetProblem(action)
	elseif action.kind == "talentbuild" then
		return ns.Talents:GetProblem(action)
	elseif action.kind == "swapspec" then
		return ns.SpecSwap:GetProblem(action)
	end
	return ns.AceDB:GetProblem(action)
end
