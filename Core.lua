local ADDON_NAME, ns = ...

ns.ADDON_NAME = ADDON_NAME
ns.TITLE = "Auto Settings Manager"
ns.DB_VERSION = 1

local eventFrame = CreateFrame("Frame")
ns.eventFrame = eventFrame

local handlers = {}

-- Registers fn to run when event fires. Several modules may listen to one event.
function ns:On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		eventFrame:RegisterEvent(event)
	end
	table.insert(handlers[event], fn)
end

-- Like ns:On, for events that may not exist in every game flavor.
function ns:OnOptional(event, fn)
	if not handlers[event] then
		if not pcall(eventFrame.RegisterEvent, eventFrame, event) then
			return false
		end
		handlers[event] = {}
	end
	table.insert(handlers[event], fn)
	return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then
		return
	end
	for _, fn in ipairs(list) do
		local ok, err = pcall(fn, event, ...)
		if not ok then
			geterrorhandler()(err)
		end
	end
end)

-- Simple callback registry so the UI can refresh when data changes.
local callbacks = {}
function ns:RegisterCallback(name, fn)
	callbacks[name] = callbacks[name] or {}
	table.insert(callbacks[name], fn)
end

function ns:Fire(name, ...)
	for _, fn in ipairs(callbacks[name] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok then
			geterrorhandler()(err)
		end
	end
end

function ns:Print(...)
	print("|cffffd100" .. ns.TITLE .. ":|r", ...)
end

local idCounter = 0
function ns:NewID()
	idCounter = idCounter + 1
	return string.format("%x%04x", time(), idCounter % 65536)
end

-- True when two values hold the same data (tables compared key by key).
function ns.DeepEqual(a, b)
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for k, v in pairs(a) do
		if not ns.DeepEqual(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

function ns.DeepCopy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = ns.DeepCopy(v)
	end
	return copy
end

local function MigrateDB(db)
	db.version = db.version or ns.DB_VERSION
	db.rules = db.rules or {}
	db.actions = db.actions or {}   -- pre-built actions from the Actions tab
	db.options = db.options or {}
	if db.options.promptOnMatch == nil then
		db.options.promptOnMatch = true
	end
	return db
end

ns:On("ADDON_LOADED", function(_, name)
	if name ~= ADDON_NAME then
		return
	end
	AutoSettingsManagerDB = MigrateDB(AutoSettingsManagerDB or {})
	ns.db = AutoSettingsManagerDB
	-- Character rules are saved per character; account rules and actions
	-- are shared by every character.
	AutoSettingsManagerCharDB = AutoSettingsManagerCharDB or {}
	AutoSettingsManagerCharDB.rules = AutoSettingsManagerCharDB.rules or {}
	-- Encounter Talents tab, per spec:
	-- bySpec[specID] = { dungeons = { [challengeMapID] = build },
	--                    bosses = { [journalEncounterID] = build } }
	-- where each build is a Set Talent Build action.
	local et = AutoSettingsManagerCharDB.encounterTalents or {}
	et.bySpec = et.bySpec or {}
	-- Older format: one list for all specs. Each pick knows its spec.
	for _, kind in ipairs({ "dungeons", "bosses" }) do
		for id, build in pairs(et[kind] or {}) do
			if build.specID then
				local spec = et.bySpec[build.specID] or { dungeons = {}, bosses = {} }
				et.bySpec[build.specID] = spec
				spec[kind][id] = spec[kind][id] or build
			end
		end
		et[kind] = nil
	end
	AutoSettingsManagerCharDB.encounterTalents = et
	-- WoW Forever: Set Talent Build used to switch dual specialization; that
	-- is now its own action, Swap Specialization.
	if ns.IsForever then
		for _, rule in ipairs(AutoSettingsManagerCharDB.rules) do
			for _, action in ipairs(rule.actions or {}) do
				if action.kind == "talentbuild" and action.specGroup then
					action.kind = "swapspec"
				end
			end
		end
	end
	ns.charDB = AutoSettingsManagerCharDB
	ns:Fire("DatabaseReady")
end)

-- Account-wide rules (every character).
function ns:GetRules()
	return ns.db and ns.db.rules or {}
end

-- This character's Encounter Talents: { bySpec = { [specID] = { dungeons, bosses } } }.
function ns:GetEncounterTalents()
	return ns.charDB and ns.charDB.encounterTalents or { bySpec = {} }
end

-- This character's own rules.
function ns:GetCharacterRules()
	return ns.charDB and ns.charDB.rules or {}
end

-- Every rule in the order they run: account rules first, then this
-- character's rules, so a character rule wins when both change the same
-- setting. Also returns a name for each ("Account Rule 2").
function ns.CombineRules(accountRules, characterRules)
	local all, labels = {}, {}
	for i, rule in ipairs(accountRules) do
		table.insert(all, rule)
		table.insert(labels, "Account Rule " .. i)
	end
	for i, rule in ipairs(characterRules) do
		table.insert(all, rule)
		table.insert(labels, "Character Rule " .. i)
	end
	return all, labels
end

function ns:GetAllRules()
	return ns.CombineRules(ns:GetRules(), ns:GetCharacterRules())
end

function ns:GetActions()
	return ns.db and ns.db.actions or {}
end

SLASH_AUTOSETTINGSMANAGER1 = "/asm"
SLASH_AUTOSETTINGSMANAGER2 = "/autosettings"
SlashCmdList.AUTOSETTINGSMANAGER = function(msg)
	msg = strtrim(msg or ""):lower()
	if msg == "check" or msg == "run" then
		ns:Evaluate("manual")
	elseif msg == "debug" then
		ns.Encounters:Debug()
	elseif msg == "minimap" then
		ns:ToggleMinimapButton()
	else
		ns:OpenSettings()
	end
end

function AutoSettingsManager_OnAddonCompartmentClick()
	ns:OpenSettings()
end
