local ADDON_NAME, ns = ...

-- ===========================================================================
-- AceDB profiles
--
-- Nothing here reads addon files. Every addon that uses AceDB-3.0 registers
-- its database object with the shared library at runtime; we read that live
-- registry, so any AceDB addon the player has loaded shows up automatically.
-- ===========================================================================
local AceDBProvider = {}
ns.AceDB = AceDBProvider

local dbOwner = {}   -- db object -> addon folder name
local dbSVName = {}  -- db object -> SavedVariables global name

local function GetAceDB()
	return LibStub and LibStub("AceDB-3.0", true)
end

local function Normalize(text)
	return (tostring(text or ""):lower():gsub("[^%w]", ""))
end

local function StripColor(text)
	text = tostring(text or "")
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
	return strtrim(text)
end

local GetNumAddOns = C_AddOns and C_AddOns.GetNumAddOns or GetNumAddOns
local GetAddOnInfo = C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
local IsAddOnLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
local GetAddOnMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata

local function FindSVName(db)
	if dbSVName[db] ~= nil then
		return dbSVName[db] or nil
	end
	local sv = db.sv
	if type(sv) == "table" then
		for k, v in pairs(_G) do
			if v == sv and type(k) == "string" then
				dbSVName[db] = k
				return k
			end
		end
	end
	dbSVName[db] = false
	return nil
end

-- Fallback when the database was created before we could watch ADDON_LOADED:
-- pick the loaded addon whose name best prefixes the SavedVariables name.
local function GuessOwner(svName)
	local target = Normalize(svName)
	if target == "" then
		return nil
	end
	local best, bestLen
	for i = 1, GetNumAddOns() do
		local name = GetAddOnInfo(i)
		if name and IsAddOnLoaded(name) then
			local n = Normalize(name)
			if n ~= "" and target:sub(1, #n) == n and (not bestLen or #n > bestLen) then
				best, bestLen = name, #n
			end
		end
	end
	return best
end

local function ScanRegistry(attributeTo)
	local AceDB = GetAceDB()
	if not AceDB or type(AceDB.db_registry) ~= "table" then
		return
	end
	for db in pairs(AceDB.db_registry) do
		if type(db) == "table" and not db.parent and dbOwner[db] == nil then
			-- Prefer matching the SavedVariables name to a loaded addon; fall back to
			-- the addon whose ADDON_LOADED event we're handling.
			local owner = GuessOwner(FindSVName(db))
			if not owner and attributeTo and attributeTo ~= ADDON_NAME then
				owner = attributeTo
			end
			dbOwner[db] = owner or false
		end
	end
end

-- Databases created by addons that loaded before this one.
ScanRegistry(nil)

ns:On("ADDON_LOADED", function(_, name)
	ScanRegistry(name)
	ns:Fire("ProvidersChanged")
end)

ns:On("PLAYER_LOGIN", function()
	ScanRegistry(nil)
	ns:Fire("ProvidersChanged")
end)

local function AddOnTitle(name)
	local title = GetAddOnMetadata and GetAddOnMetadata(name, "Title")
	title = StripColor(title)
	return title ~= "" and title or name
end

-- Returns a list of { key, addon, sv, title, db } for every AceDB database
-- currently registered. key is what rules store.
function AceDBProvider:GetDatabases()
	ScanRegistry(nil)
	local AceDB = GetAceDB()
	local list = {}
	if not AceDB or type(AceDB.db_registry) ~= "table" then
		return list
	end
	local perAddon = {}
	for db in pairs(AceDB.db_registry) do
		if type(db) == "table" and not db.parent and type(db.GetProfiles) == "function" then
			local sv = FindSVName(db)
			local addon = dbOwner[db] or nil
			local entry = {
				db = db,
				sv = sv,
				addon = addon,
				key = (addon or "?") .. ":" .. (sv or "?"),
			}
			table.insert(list, entry)
			if addon then
				perAddon[addon] = (perAddon[addon] or 0) + 1
			end
		end
	end
	for _, e in ipairs(list) do
		local base = e.addon and AddOnTitle(e.addon) or (e.sv or "Unknown addon")
		if e.addon and perAddon[e.addon] > 1 and e.sv then
			base = base .. " (" .. e.sv .. ")"
		end
		e.title = base
	end
	for _, a in ipairs(list) do
		a.sortKey = a.title:lower()
	end
	table.sort(list, function(a, b) return a.sortKey < b.sortKey end)
	addOnList = list
	return list
end

function AceDBProvider:FindDatabase(action)
	for _, e in ipairs(self:GetDatabases()) do
		if action.sv and e.sv == action.sv then
			return e
		end
	end
	if action.addon then
		for _, e in ipairs(self:GetDatabases()) do
			if e.addon == action.addon then
				return e
			end
		end
	end
end

function AceDBProvider:GetProfiles(entry)
	local profiles = {}
	if entry and entry.db then
		local list = entry.db:GetProfiles()
		for _, name in ipairs(list or {}) do
			table.insert(profiles, name)
		end
		table.sort(profiles, function(a, b) return a:lower() < b:lower() end)
	end
	return profiles
end

function AceDBProvider:GetCurrentProfile(entry)
	return entry and entry.db and entry.db:GetCurrentProfile()
end

function AceDBProvider:HasProfile(entry, profile)
	for _, name in ipairs(self:GetProfiles(entry)) do
		if name == profile then
			return true
		end
	end
	return false
end

-- Describes why an addon action can't be applied, or nil if it can.
function AceDBProvider:GetProblem(action)
	if not action.addon and not action.sv then
		return "No addon selected."
	end
	local entry = self:FindDatabase(action)
	if not entry then
		local label = action.addonTitle or action.addon or action.sv
		if action.addon and GetAddOnInfo then
			local ok, name, _, _, _, reason = pcall(GetAddOnInfo, action.addon)
			if not ok then
				name = nil
			end
			if not name or reason == "MISSING" then
				return label .. " is no longer installed."
			elseif reason == "DISABLED" then
				return label .. " is disabled."
			end
		end
		return label .. " isn't loaded or no longer uses AceDB profiles."
	end
	if not action.profile then
		return "No profile selected."
	end
	if not self:HasProfile(entry, action.profile) then
		return entry.title .. " has no profile named \"" .. action.profile .. "\"."
	end
end

-- Watch every database for profile changes (made in the addon's own options
-- or by this addon) so rules set to Always can put a profile back.
local watched = {}
function AceDBProvider:WatchProfiles()
	for _, entry in ipairs(self:GetDatabases()) do
		local db = entry.db
		if db and not watched[db] and db.RegisterCallback then
			watched[db] = true
			pcall(db.RegisterCallback, watched, "OnProfileChanged", function()
				ns:Fire("SettingsChanged")
			end)
		end
	end
end

function AceDBProvider:Apply(action)
	local entry = self:FindDatabase(action)
	if entry and action.profile and self:HasProfile(entry, action.profile) then
		entry.db:SetProfile(action.profile)
		return true
	end
	return false
end

-- ===========================================================================
-- Edit Mode layouts
-- ===========================================================================
local EditModeProvider = {}
ns.EditMode = EditModeProvider

function EditModeProvider:IsAvailable()
	return C_EditMode ~= nil and C_EditMode.GetLayouts ~= nil and C_EditMode.SetActiveLayout ~= nil
end

-- Layouts as the Edit Mode dropdown shows them: presets first, then saved
-- layouts. The index is what C_EditMode.SetActiveLayout expects.
function EditModeProvider:GetLayouts()
	local list = {}
	if not self:IsAvailable() then
		return list
	end
	local layouts
	if EditModeManagerFrame and EditModeManagerFrame.GetLayouts and EditModeManagerFrame.layoutInfo then
		layouts = EditModeManagerFrame:GetLayouts()
	else
		local info = C_EditMode.GetLayouts()
		layouts = {}
		if EditModePresetLayoutManager and EditModePresetLayoutManager.GetCopyOfPresetLayouts then
			layouts = EditModePresetLayoutManager:GetCopyOfPresetLayouts()
		end
		for _, l in ipairs(info and info.layouts or {}) do
			table.insert(layouts, l)
		end
	end
	for index, layout in ipairs(layouts or {}) do
		if layout.layoutName then
			table.insert(list, { index = index, name = layout.layoutName })
		end
	end
	return list
end

function EditModeProvider:GetActiveLayoutName()
	if not self:IsAvailable() then
		return nil
	end
	local active
	if EditModeManagerFrame and EditModeManagerFrame.layoutInfo then
		active = EditModeManagerFrame.layoutInfo.activeLayout
	end
	if not active then
		local info = C_EditMode.GetLayouts()
		active = info and info.activeLayout
	end
	for _, l in ipairs(self:GetLayouts()) do
		if l.index == active then
			return l.name
		end
	end
end

function EditModeProvider:FindLayout(name)
	for _, l in ipairs(self:GetLayouts()) do
		if l.name == name then
			return l
		end
	end
end

function EditModeProvider:GetProblem(action)
	if not self:IsAvailable() then
		return "Edit Mode isn't available in this version of the game."
	end
	if not action.layout then
		return "No layout selected."
	end
	if not self:FindLayout(action.layout) then
		return "The Edit Mode layout \"" .. action.layout .. "\" no longer exists."
	end
end

function EditModeProvider:Apply(action)
	local layout = self:FindLayout(action.layout)
	if not layout then
		return false
	end
	-- Call the C API directly rather than EditModeManagerFrame:SelectLayout so the
	-- Edit Mode frames aren't tainted; the manager picks the change up from the
	-- EDIT_MODE_LAYOUTS_UPDATED event.
	C_EditMode.SetActiveLayout(layout.index)
	return true
end

ns:On("EDIT_MODE_LAYOUTS_UPDATED", function()
	ns:Fire("ProvidersChanged")
	ns:Fire("SettingsChanged")
end)

-- ===========================================================================
-- Addon enable / disable
--
-- Works like the game's own AddOn list in-game: changes apply to the current
-- character and take effect after the UI is reloaded.
-- ===========================================================================
local AddOnState = {}
ns.AddOnState = AddOnState

local EnableAddOn = C_AddOns and C_AddOns.EnableAddOn or EnableAddOn
local DisableAddOn = C_AddOns and C_AddOns.DisableAddOn or DisableAddOn
local GetAddOnEnableState = C_AddOns and C_AddOns.GetAddOnEnableState or GetAddOnEnableState
local SaveAddOns = C_AddOns and C_AddOns.SaveAddOns or SaveAddOns
local DoesAddOnExist = C_AddOns and C_AddOns.DoesAddOnExist

local function Character()
	return UnitGUID("player")
end

local function Exists(name)
	if not name then
		return false
	end
	if DoesAddOnExist then
		local ok, exists = pcall(DoesAddOnExist, name)
		return ok and exists
	end
	local ok, found = pcall(GetAddOnInfo, name)
	return ok and found ~= nil
end

-- An addon's icon as text markup, the way the game's AddOn list shows it:
-- the TOC's IconTexture, else its IconAtlas, else a question mark.
local QUESTION_MARK = [[Interface\ICONS\INV_Misc_QuestionMark]]

local function IconMarkup(name, size)
	local texture = GetAddOnMetadata(name, "IconTexture")
	local atlas = GetAddOnMetadata(name, "IconAtlas")
	if not texture and not atlas then
		texture = QUESTION_MARK
	end
	if texture then
		if CreateSimpleTextureMarkup then
			return CreateSimpleTextureMarkup(texture, size, size)
		end
		return string.format("|T%s:%d:%d|t", texture, size, size)
	end
	if CreateAtlasMarkup then
		return CreateAtlasMarkup(atlas, size, size)
	end
	return string.format("|A:%s:%d:%d|a", atlas, size, size)
end

-- Every installed addon except this one, for the addon dropdown.
-- The installed addons don't change while the game is running, so the list
-- (titles and icons) is built once and reused.
local addOnList

function AddOnState:GetAddOns()
	if addOnList then
		return addOnList
	end
	local list = {}
	for i = 1, GetNumAddOns() do
		local name, title = GetAddOnInfo(i)
		if name and name ~= ADDON_NAME then
			title = StripColor(title)
			table.insert(list, { name = name, title = title ~= "" and title or name, icon = IconMarkup(name, 16) })
		end
	end
	for _, a in ipairs(list) do
		a.sortKey = a.title:lower()
	end
	table.sort(list, function(a, b) return a.sortKey < b.sortKey end)
	addOnList = list
	return list
end

function AddOnState:Title(name)
	return name and AddOnTitle(name) or "?"
end

function AddOnState:IsEnabled(name)
	local ok, state = pcall(GetAddOnEnableState, name, Character())
	if not ok or not state then
		return false
	end
	local none = Enum and Enum.AddOnEnableState and Enum.AddOnEnableState.None or 0
	return state > none
end

function AddOnState:GetProblem(action)
	if not action.addon then
		return "No addon selected."
	end
	if not Exists(action.addon) then
		return (action.addonTitle or action.addon) .. " is no longer installed."
	end
end

function AddOnState:Apply(action)
	if self:GetProblem(action) then
		return false
	end
	if action.kind == "enableaddon" then
		EnableAddOn(action.addon, Character())
	else
		DisableAddOn(action.addon, Character())
	end
	if SaveAddOns then
		SaveAddOns()
	end
	ns.reloadNeeded = true
	return true
end

-- ---------------------------------------------------------------------------
-- Equipment Manager sets (character rules only)
--
-- Actions store the set's ID, so a renamed set is still found, and its name
-- at the time it was picked (setName), shown if the set is later deleted.
-- ---------------------------------------------------------------------------
local EquipSets = {}
ns.EquipSets = EquipSets

function EquipSets:IsAvailable()
	return C_EquipmentSet ~= nil and C_EquipmentSet.GetEquipmentSetIDs ~= nil
		and C_EquipmentSet.UseEquipmentSet ~= nil
end

local function SetIcon(icon, size)
	if not icon then
		icon = QUESTION_MARK
	end
	if CreateSimpleTextureMarkup then
		return CreateSimpleTextureMarkup(icon, size, size)
	end
	return string.format("|T%s:%d:%d|t", tostring(icon), size, size)
end

local function Info(id)
	local name, icon, setID, isEquipped = C_EquipmentSet.GetEquipmentSetInfo(id)
	if not name then
		return nil
	end
	return { id = setID or id, name = name, icon = SetIcon(icon, 16), isEquipped = isEquipped }
end

-- The player's sets, sorted by name like the Equipment Manager.
function EquipSets:GetSets()
	local list = {}
	if not self:IsAvailable() then
		return list
	end
	for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
		local info = Info(id)
		if info then
			table.insert(list, info)
		end
	end
	table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
	return list
end

-- The set an action points at: by ID, or by name for an action without one.
function EquipSets:Find(action)
	if not self:IsAvailable() then
		return nil
	end
	if action.setID then
		return Info(action.setID)
	end
	if action.setName and C_EquipmentSet.GetEquipmentSetID then
		local id = C_EquipmentSet.GetEquipmentSetID(action.setName)
		return id and Info(id)
	end
end

-- Name of the set that is fully equipped right now, or "None".
function EquipSets:GetEquippedName()
	for _, set in ipairs(self:GetSets()) do
		if set.isEquipped then
			return set.name
		end
	end
	return "None"
end

function EquipSets:GetProblem(action)
	if not self:IsAvailable() then
		return "Equipment sets aren't available in this version of the game."
	end
	if not action.setID and not action.setName then
		return "No equipment set selected."
	end
	if not self:Find(action) then
		return "The equipment set " .. (action.setName or "") .. " no longer exists."
	end
end

function EquipSets:Apply(action)
	local set = self:Find(action)
	if not set then
		return false
	end
	if set.isEquipped then
		return true
	end
	return C_EquipmentSet.UseEquipmentSet(set.id) ~= false
end

-- Sets were added, removed, renamed or re-iconed.
ns:OnOptional("EQUIPMENT_SETS_CHANGED", function()
	ns:Fire("ProvidersChanged")
end)

-- Gear was swapped (a set equipped, or an item changed by hand).
ns:OnOptional("EQUIPMENT_SWAP_FINISHED", function()
	ns:Fire("SettingsChanged")
end)
ns:OnOptional("PLAYER_EQUIPMENT_CHANGED", function()
	ns:Fire("SettingsChanged")
end)
