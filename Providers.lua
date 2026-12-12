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

-- The SavedVariables name of each database. A database doesn't know its own
-- name, so the globals are searched for the table it saves to. That search
-- covers well over 100,000 globals, so every database still unnamed is looked
-- for in the same single pass.
local function FindSVNames(list)
	local wanted, count = {}, 0
	for _, db in ipairs(list) do
		if dbSVName[db] == nil then
			if type(db.sv) == "table" then
				wanted[db.sv] = wanted[db.sv] or {}
				table.insert(wanted[db.sv], db)
				count = count + 1
			else
				dbSVName[db] = false
			end
		end
	end
	if count > 0 then
		for k, v in pairs(_G) do
			local dbs = wanted[v]
			if dbs and type(k) == "string" then
				for _, db in ipairs(dbs) do
					dbSVName[db] = k
				end
				wanted[v] = nil
				count = count - #dbs
				if count == 0 then
					break
				end
			end
		end
	end
	for _, dbs in pairs(wanted) do
		for _, db in ipairs(dbs) do
			dbSVName[db] = false
		end
	end
end

local function FindSVName(db)
	if dbSVName[db] == nil then
		FindSVNames({ db })
	end
	return dbSVName[db] or nil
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

-- Set when a database is found that the cached list (GetDatabases) lacks.
local listStale = true

local function ScanRegistry(attributeTo)
	local AceDB = GetAceDB()
	if not AceDB or type(AceDB.db_registry) ~= "table" then
		return
	end
	local new = {}
	for db in pairs(AceDB.db_registry) do
		if type(db) == "table" and not db.parent and dbOwner[db] == nil then
			table.insert(new, db)
		end
	end
	if #new == 0 then
		return
	end
	listStale = true
	FindSVNames(new)
	for _, db in ipairs(new) do
		-- Prefer matching the SavedVariables name to a loaded addon; fall back to
		-- the addon whose ADDON_LOADED event we're handling.
		local owner = GuessOwner(FindSVName(db))
		if not owner and attributeTo and attributeTo ~= ADDON_NAME then
			owner = attributeTo
		end
		dbOwner[db] = owner or false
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
-- The list is kept and reused: it is asked for many times on every check and
-- page refresh (each addon action's dropdown, warning and current profile),
-- and only changes when an addon creates a new database.
local databaseList

function AceDBProvider:GetDatabases()
	ScanRegistry(nil)
	if databaseList and not listStale then
		return databaseList
	end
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
	databaseList = list
	listStale = false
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

-- ---------------------------------------------------------------------------
-- Talent builds (character rules only, Retail)
--
-- With Furied Loadout Manager (FLM) installed, builds come from its public API
-- (FuriedLoadoutManagerAPI): each Blizzard loadout plus the "variations" FLM
-- stores under it. Without it, Blizzard's saved loadouts are used.
--
-- An action stores:
--   specID       the spec the build belongs to (it only applies in that spec)
--   loadoutID    the Blizzard loadout (config) ID
--   variationID  for an FLM variation, its ID under that loadout (else nil)
--   source       "flm" for a variation, "blizzard" for a loadout's own build
--   name         the build's name when picked, shown if it disappears
--   parentName   for a variation: its loadout's name. If the variation is
--                gone (or FLM isn't loaded), the loadout is used instead.
-- Older actions with source "tlm" (Talent Loadout Manager) fall back to their
-- parentID loadout the same way.
-- ---------------------------------------------------------------------------
local Talents = {}
ns.Talents = Talents

local function FLM()
	local api = _G.FuriedLoadoutManagerAPI
	if api and (api.version or 0) >= 1 then
		return api
	end
end
Talents.FLM = FLM

function Talents:IsAvailable()
	return C_ClassTalents ~= nil and C_ClassTalents.GetConfigIDsBySpecID ~= nil
		and C_ClassTalents.LoadConfig ~= nil and C_Traits ~= nil
end

local function CurrentSpecID()
	local index = GetSpecialization and GetSpecialization()
	return index and GetSpecializationInfo(index) or nil
end
Talents.CurrentSpecID = CurrentSpecID

local function BlizzardName(configID)
	local info = configID and C_Traits.GetConfigInfo(configID)
	return info and info.name
end

-- The player's specs: { id, name, icon }.
function Talents:GetSpecs()
	local list = {}
	for i = 1, (GetNumSpecializations and GetNumSpecializations() or 0) do
		local id, name, _, icon = GetSpecializationInfo(i)
		if id then
			table.insert(list, { id = id, name = name, icon = icon })
		end
	end
	return list
end

-- A build's key in the dropdowns: "configID" or "configID:variationID".
local function BuildKey(configID, variationID)
	return variationID and (tostring(configID) .. ":" .. tostring(variationID)) or tostring(configID)
end
Talents.BuildKey = BuildKey

-- Builds for one spec: { id (key), configID, variationID, name, displayName,
-- parentName, source }.
function Talents:GetBuilds(specID)
	local list = {}
	local api = FLM()
	if api then
		for _, b in ipairs(api.GetBuilds(specID) or {}) do
			table.insert(list, {
				id = BuildKey(b.configID, b.variationID),
				configID = b.configID,
				variationID = b.variationID,
				name = b.name,
				-- Variations are listed under their loadout.
				displayName = b.isVariation and ("   " .. (b.parentName or "?") .. " / " .. b.name) or b.name,
				parentName = b.parentName,
				source = b.isVariation and "flm" or "blizzard",
			})
		end
	else
		for _, configID in ipairs(C_ClassTalents.GetConfigIDsBySpecID(specID) or {}) do
			local name = BlizzardName(configID)
			if name then
				table.insert(list, {
					id = BuildKey(configID), configID = configID, name = name, displayName = name, source = "blizzard",
				})
			end
		end
	end
	return list
end

-- Store a picked build ({ spec, build } from the talent build dropdown) in a
-- Set Talent Build action.
function Talents.Fill(action, pick)
	action.kind = "talentbuild"
	action.specID = pick.spec.id
	action.loadoutID = pick.build.configID
	action.variationID = pick.build.variationID
	action.source = pick.build.source
	action.name = pick.build.name
	action.parentName = pick.build.parentName
	action.parentID = nil
end

-- The key the dropdown uses for the action's current pick.
function Talents.KeyFor(action)
	if not action or not action.loadoutID then
		return nil
	end
	return BuildKey(action.loadoutID, action.variationID)
end

local function BlizzardBuildExists(configID, specID)
	if not configID then
		return false
	end
	for _, id in ipairs(C_ClassTalents.GetConfigIDsBySpecID(specID) or {}) do
		if id == configID then
			return true
		end
	end
	return false
end

-- Is the FLM variation still there? Returns its current name.
local function VariationName(action)
	local api = FLM()
	if not api or not action.variationID then
		return nil
	end
	for _, b in ipairs(api.GetBuilds(action.specID) or {}) do
		if b.configID == action.loadoutID and b.variationID == action.variationID then
			return b.name
		end
	end
end

-- What applying this action would load right now:
--   "build", configID, variationID, name      the chosen build
--   "fallback", configID, nil, name           the chosen variation is gone (or
--                                             FLM isn't loaded); its loadout
--   nil                                       nothing can be loaded
function Talents:Resolve(action)
	if not self:IsAvailable() or not action.loadoutID then
		return nil
	end
	if action.source == "flm" then
		local name = VariationName(action)
		if name then
			return "build", action.loadoutID, action.variationID, name
		end
		if BlizzardBuildExists(action.loadoutID, action.specID) then
			return "fallback", action.loadoutID, nil, BlizzardName(action.loadoutID) or action.parentName
		end
		return nil
	end
	if action.source == "tlm" then
		-- A pick from the old Talent Loadout Manager support: use its loadout.
		if BlizzardBuildExists(action.parentID, action.specID) then
			return "fallback", action.parentID, nil, BlizzardName(action.parentID) or action.parentName
		end
		return nil
	end
	if BlizzardBuildExists(action.loadoutID, action.specID) then
		return "build", action.loadoutID, nil, BlizzardName(action.loadoutID) or action.name
	end
	return nil
end

-- The action only does anything while the character is in its spec.
function Talents:AppliesNow(action)
	return action.specID ~= nil and action.specID == CurrentSpecID()
end

-- Name of the build that is active now, and its configID and variationID.
function Talents:GetActiveName(specID)
	specID = specID or CurrentSpecID()
	local api = FLM()
	if api then
		local configID, variationID, isKnown, isStarterBuild = api.GetAppliedBuild(specID)
		if isStarterBuild then
			return "Starter Build"
		end
		if configID and isKnown then
			for _, b in ipairs(api.GetBuilds(specID) or {}) do
				if b.configID == configID and b.variationID == variationID then
					return b.name, configID, variationID
				end
			end
		end
		if configID then
			return (BlizzardName(configID) or "?") .. (isKnown and "" or " (edited)"), configID, variationID
		end
		return "None"
	end
	local configID = C_ClassTalents.GetLastSelectedSavedConfigID
		and C_ClassTalents.GetLastSelectedSavedConfigID(specID)
	return BlizzardName(configID) or "None", configID
end

-- Is the build this action would load already active?
function Talents:IsActive(action)
	local _, configID, variationID = self:Resolve(action)
	if not configID then
		return false
	end
	local _, activeConfig, activeVariation = self:GetActiveName(action.specID)
	return activeConfig == configID and activeVariation == variationID
end

function Talents:GetProblem(action)
	if not self:IsAvailable() then
		return "Talent builds aren't available in this version of the game."
	end
	if not action.loadoutID and not action.parentID then
		return "No talent build selected."
	end
	if not self:Resolve(action) then
		if action.source == "flm" or action.source == "tlm" then
			return "The talent build " .. (action.name or "") .. " is gone, and so is the loadout it was under."
		end
		return "The talent build " .. (action.name or "") .. " no longer exists."
	end
end

-- A warning that doesn't stop the action: the variation is gone (or its addon
-- isn't loaded), so its loadout is used instead.
function Talents:GetWarning(action)
	if action.source ~= "flm" and action.source ~= "tlm" then
		return nil
	end
	local how, _, _, name = self:Resolve(action)
	if how ~= "fallback" then
		return nil
	end
	-- Picks made with the old Talent Loadout Manager support ("tlm") are
	-- worded like a missing Furied Loadout Manager build.
	local why
	if FLM() then
		why = "isn't in Furied Loadout Manager"
	else
		why = "needs Furied Loadout Manager, which isn't loaded"
	end
	return "The talent build " .. (action.name or "") .. " " .. why .. ". Its loadout, " .. (name or "?") .. ", will be used instead."
end

function Talents:Apply(action)
	local how, configID, variationID = self:Resolve(action)
	if not how then
		return false
	end
	local api = FLM()
	if api then
		local ok, reason = api.CanApplyBuild(configID, variationID)
		if not ok then
			ns:Print("Can't change talents right now" .. (reason and (": " .. reason) or "."))
			return false
		end
		if how == "fallback" then
			ns:Print("|cffff8000Warning:|r " .. self:GetWarning(action))
		end
		local started, why = api.ApplyBuild(configID, variationID)
		if not started and why then
			ns:Print("Couldn't change talents: " .. why)
		end
		if started then
			-- Remember it, so a later failure is only reported for our own change.
			-- (A talent change takes a few seconds; after a minute it's stale.)
			Talents.pending = { configID = configID, variationID = variationID, time = GetTime() }
		end
		return started and true or false
	end
	if C_ClassTalents.CanChangeTalents then
		local canChange, _, reason = C_ClassTalents.CanChangeTalents()
		if not canChange then
			ns:Print("Can't change talents right now" .. (reason and reason ~= "" and (": " .. reason) or "."))
			return false
		end
	end
	if how == "fallback" then
		ns:Print("|cffff8000Warning:|r " .. self:GetWarning(action))
	end
	local result = C_ClassTalents.LoadConfig(configID, true)
	local errorResult = Enum.LoadConfigResult and Enum.LoadConfigResult.Error or 0
	local ok = result ~= errorResult
	if ok and C_ClassTalents.UpdateLastSelectedSavedConfigID then
		C_ClassTalents.UpdateLastSelectedSavedConfigID(action.specID, configID)
	end
	return ok
end

-- Can the Set Talent Build action be offered on this character? Retail
-- only: WoW Forever has no saved loadouts.
function Talents:CanOffer()
	return not ns.IsForever and self:IsAvailable()
end

-- ---------------------------------------------------------------------------
-- Swap Specialization (character rules)
--
-- Retail: switch to one of the class's specializations; the action stores
-- specID. WoW Forever: switch between the two talent specializations of
-- dual specialization (once unlocked); the action stores specGroup = 1 / 2.
-- ---------------------------------------------------------------------------
local SpecSwap = {}
ns.SpecSwap = SpecSwap

local function DualSpecUnlocked()
	return GetNumSpecGroups ~= nil and (GetNumSpecGroups() or 0) > 1
end

local function SpecGroupLabel(index)
	if index == 1 then
		return DUAL_SPEC_PRIMARY or "Primary"
	elseif index == 2 then
		return DUAL_SPEC_SECONDARY or "Secondary"
	end
end

local function ActiveSpecGroup()
	return C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup
		and C_SpecializationInfo.GetActiveSpecGroup() or 1
end

-- Retail: the spec index (1-4) of a spec ID for the player's class.
local function SpecIndex(specID)
	for i = 1, (GetNumSpecializations and GetNumSpecializations() or 0) do
		if GetSpecializationInfo(i) == specID then
			return i
		end
	end
end

local function SpecName(specID)
	local index = SpecIndex(specID)
	return index and select(2, GetSpecializationInfo(index))
end

function SpecSwap:IsAvailable()
	if not C_SpecializationInfo then
		return false
	end
	if ns.IsForever then
		return GetNumSpecGroups ~= nil and C_SpecializationInfo.SetActiveSpecGroup ~= nil
	end
	return C_SpecializationInfo.SetSpecialization ~= nil and GetNumSpecializations ~= nil
end

-- Offered when there is something to swap between.
function SpecSwap:CanOffer()
	if not self:IsAvailable() then
		return false
	end
	if ns.IsForever then
		return DualSpecUnlocked()
	end
	return (GetNumSpecializations() or 0) > 1
end

-- The choices for the dropdown: { value, label, icon }.
function SpecSwap:GetOptions()
	if ns.IsForever then
		return {
			{ value = 1, label = SpecGroupLabel(1) },
			{ value = 2, label = SpecGroupLabel(2) },
		}
	end
	local list = {}
	for i = 1, (GetNumSpecializations() or 0) do
		local id, name, _, icon = GetSpecializationInfo(i)
		if id then
			table.insert(list, { value = id, label = name, icon = icon and ("|T" .. icon .. ":16:16|t") })
		end
	end
	return list
end

-- The action's choice: its stored value (specID or specGroup).
function SpecSwap:Choice(action)
	if ns.IsForever then
		return action.specGroup
	end
	return action.specID
end

function SpecSwap:SetChoice(action, value)
	if ns.IsForever then
		action.specGroup = value
	else
		action.specID = value
	end
end

-- Name of a choice, and of the active one.
function SpecSwap:Label(value)
	if ns.IsForever then
		return SpecGroupLabel(value)
	end
	return SpecName(value)
end

function SpecSwap:Active()
	if ns.IsForever then
		return ActiveSpecGroup()
	end
	local index = GetSpecialization and GetSpecialization()
	return index and GetSpecializationInfo(index)
end

function SpecSwap:GetProblem(action)
	if not self:IsAvailable() then
		return "Specializations can't be changed in this version of the game."
	end
	if ns.IsForever and not DualSpecUnlocked() then
		return "Dual specialization isn't unlocked on this character."
	end
	local value = self:Choice(action)
	if not value then
		return "No specialization selected."
	end
	if not ns.IsForever and not SpecIndex(value) then
		return "That specialization isn't available to this character."
	end
end

function SpecSwap:Apply(action)
	local value = self:Choice(action)
	if not value or self:GetProblem(action) then
		return false
	end
	if ns.IsForever then
		C_SpecializationInfo.SetActiveSpecGroup(value)
		return true
	end
	return C_SpecializationInfo.SetSpecialization(SpecIndex(value)) ~= false
end

-- Switched specialization (by hand or by this addon).
for _, event in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED" }) do
	ns:OnOptional(event, function(_, unit)
		if event == "PLAYER_SPECIALIZATION_CHANGED" and unit and unit ~= "player" then
			return
		end
		ns:Fire("ProvidersChanged")
		ns:Fire("SettingsChanged")
	end)
end

-- Builds were added, removed or renamed; talents changed.
ns:OnOptional("TRAIT_CONFIG_LIST_UPDATED", function()
	ns:Fire("ProvidersChanged")
end)
ns:OnOptional("TRAIT_CONFIG_UPDATED", function()
	ns:Fire("SettingsChanged")
end)
ns:OnOptional("ACTIVE_PLAYER_SPECIALIZATION_CHANGED", function()
	ns:Fire("ProvidersChanged")
end)

-- Furied Loadout Manager's notifications: a build was applied (or failed).
ns:On("PLAYER_LOGIN", function()
	local api = FLM()
	if api and api.RegisterCallback then
		-- Is this about the change this addon started?
		local function Ours(configID, variationID)
			local p = Talents.pending
			return p ~= nil and p.configID == configID and p.variationID == variationID
				and GetTime() - p.time < 60
		end
		api.RegisterCallback("BuildApplied", function(_, configID, variationID)
			if Ours(configID, variationID) then
				Talents.pending = nil
			end
			ns:Fire("ProvidersChanged")
			ns:Fire("SettingsChanged")
		end, Talents)
		-- Only report failures of changes this addon started; changes made in
		-- Furied Loadout Manager's own panel report their own problems.
		api.RegisterCallback("BuildApplyFailed", function(_, configID, variationID, reason)
			if not Ours(configID, variationID) then
				return
			end
			Talents.pending = nil
			ns:Print("Talent change failed" .. (reason and (": " .. tostring(reason)) or "."))
		end, Talents)
	end
end)

-- ---------------------------------------------------------------------------
-- Encounters (Encounter Talents tab)
--
-- Mythic+ dungeons in rotation come from C_ChallengeMode (the same list and
-- icons as the Mythic+ tab of the Group Finder). Raid bosses come from the
-- Encounter Journal's last tier, which is "Current Season" while a season
-- is running.
-- ---------------------------------------------------------------------------
local Encounters = {}
ns.Encounters = Encounters

local dungeonCache, raidCache

-- Boss names are compared without case or punctuation, so "Lord X" and
-- "Lord X," match.
local function NameKey(name)
	if type(name) ~= "string" then
		return nil
	end
	return (name:lower():gsub("[%p%s]", ""))
end

function Encounters:GetDungeons()
	if dungeonCache and #dungeonCache > 0 then
		return dungeonCache
	end
	local list = {}
	if C_ChallengeMode and C_ChallengeMode.GetMapTable then
		for _, id in ipairs(C_ChallengeMode.GetMapTable() or {}) do
			local name, _, _, texture, _, mapID = C_ChallengeMode.GetMapUIInfo(id)
			if name then
				table.insert(list, { id = id, name = name, icon = texture, mapID = mapID })
			end
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	dungeonCache = list
	return list
end

-- Reads the Encounter Journal without leaving it changed: the selected tier
-- is put back afterwards, so the journal still shows what the player chose.
function Encounters:GetRaids()
	-- An empty list isn't kept: the journal's data may not be ready yet.
	if raidCache and #raidCache > 0 then
		return raidCache
	end
	local list = {}
	if not (EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex and EJ_GetEncounterInfoByIndex) then
		return list
	end
	local previous = EJ_GetCurrentTier and EJ_GetCurrentTier()
	EJ_SelectTier(EJ_GetNumTiers())
	local index = 1
	while true do
		local journalID, name, _, _, _, _, _, _, _, _, mapID = EJ_GetInstanceByIndex(index, true)
		if not journalID then
			break
		end
		local raid = { id = journalID, name = name, mapID = mapID, bosses = {} }
		local b = 1
		while true do
			local bossName, _, encounterID = EJ_GetEncounterInfoByIndex(b, journalID)
			if not encounterID then
				break
			end
			-- Names the boss can be targeted by: the encounter's name and
			-- each of its creatures (councils have several).
			local names = {}
			local function AddName(n)
				local key = NameKey(n)
				if key and key ~= "" then
					names[key] = true
				end
			end
			AddName(bossName)
			-- "Name, the Title" is targeted as just "Name".
			AddName(bossName and bossName:match("^([^,]+),"))
			local icon
			local c = 1
			while EJ_GetCreatureInfo do
				local creatureID, creatureName, _, _, iconImage = EJ_GetCreatureInfo(c, encounterID)
				if not creatureID then
					break
				end
				AddName(creatureName)
				AddName(creatureName and creatureName:match("^([^,]+),"))
				icon = icon or iconImage
				c = c + 1
			end
			-- The ID ENCOUNTER_START reports for this boss.
			local dungeonEncounterID = select(7, EJ_GetEncounterInfo(encounterID))
			table.insert(raid.bosses, {
				id = encounterID, name = bossName, names = names, encounterID = dungeonEncounterID,
				icon = icon or "Interface\\EncounterJournal\\UI-EJ-BOSS-Default",
			})
			b = b + 1
		end
		table.insert(list, raid)
		index = index + 1
	end
	if previous then
		EJ_SelectTier(previous)
	end
	raidCache = list
	return list
end

-- The area shown above the minimap: the subzone, else the zone.
local function AreaText()
	local text = GetMinimapZoneText and GetMinimapZoneText()
	if not text or text == "" then
		text = GetSubZoneText and GetSubZoneText()
	end
	if text == "" then
		return nil
	end
	return text
end

-- Raid bosses are recognised by the area the player is in (the minimap's
-- subzone text). Which area belongs to which boss is learned when a boss is
-- pulled (ENCOUNTER_START) and kept for the account:
--   db.bossAreas[instanceID][areaText] = journalEncounterID
-- Until then, an area named like a boss counts as that boss's area.
local function LearnedAreas(instanceID, create)
	local db = ns.db
	if not db then
		return nil
	end
	db.bossAreas = db.bossAreas or {}
	if create and not db.bossAreas[instanceID] then
		db.bossAreas[instanceID] = {}
	end
	return db.bossAreas[instanceID]
end

local function RaidHere()
	local _, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
	if instanceType ~= "raid" then
		return nil, instanceID
	end
	for _, raid in ipairs(Encounters:GetRaids()) do
		if raid.mapID == instanceID then
			return raid, instanceID
		end
	end
	return nil, instanceID
end

-- The boss whose area the player is in: journalEncounterID and how it was
-- found ("learned" or "name"), or nil.
function Encounters:BossForArea(raid, instanceID, area)
	if not raid or not area then
		return nil
	end
	local learned = LearnedAreas(instanceID)
	local id = learned and learned[area]
	if id then
		return id, "learned"
	end
	local key = NameKey(area)
	if not key then
		return nil
	end
	-- The areas listed for this season (Data.lua).
	local listed = ns.BossAreas and ns.BossAreas[instanceID]
	if listed then
		for _, boss in ipairs(raid.bosses) do
			for listedName, areas in pairs(listed) do
				if boss.names[NameKey(listedName)] then
					for _, a in ipairs(areas) do
						if NameKey(a) == key then
							return boss.id, "listed"
						end
					end
				end
			end
		end
	end
	-- An area named after the boss, exactly ("Kith'ix") or containing its
	-- name ("Kith'ix's Prison").
	for _, boss in ipairs(raid.bosses) do
		if boss.names[key] then
			return boss.id, "name"
		end
	end
	for _, boss in ipairs(raid.bosses) do
		for name in pairs(boss.names) do
			if #name >= 4 and key:find(name, 1, true) then
				return boss.id, "name"
			end
		end
	end
	-- A raid with a single boss: anywhere inside it.
	if #raid.bosses == 1 then
		return raid.bosses[1].id, "only boss"
	end
	return nil
end

-- The area learned for a boss (for the settings page), or nil.
function Encounters:AreaForBoss(raidMapID, journalEncounterID)
	local learned = LearnedAreas(raidMapID)
	for area, id in pairs(learned or {}) do
		if id == journalEncounterID then
			return area
		end
	end
	local listed = ns.BossAreas and ns.BossAreas[raidMapID]
	for _, raid in ipairs(self:GetRaids()) do
		if raid.mapID == raidMapID then
			for _, boss in ipairs(raid.bosses) do
				if boss.id == journalEncounterID then
					for listedName, areas in pairs(listed or {}) do
						if boss.names[NameKey(listedName)] then
							return table.concat(areas, " / ")
						end
					end
					if #raid.bosses == 1 then
						return "anywhere in the raid"
					end
				end
			end
		end
	end
end

-- What the player is at right now, for the Encounter Talents tab:
--   "dungeon", challengeMapID   inside one of the Mythic+ dungeons
--   "boss", journalEncounterID  out of combat, in a raid boss's area
--   nil                         neither
function Encounters:Current()
	local _, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
	if instanceType == "party" then
		-- Talents can't be changed once a key has started, so only zoning in
		-- (matching the dungeon's instance) matters.
		for _, d in ipairs(self:GetDungeons()) do
			if d.mapID and d.mapID == instanceID then
				return "dungeon", d.id
			end
		end
	elseif instanceType == "raid" then
		if InCombatLockdown() then
			return nil
		end
		local raid = RaidHere()
		local id, how = self:BossForArea(raid, instanceID, AreaText())
		if id then
			return "boss", id, how
		end
	end
	return nil
end

-- Learn the boss's area when it's pulled.
ns:OnOptional("ENCOUNTER_START", function(_, encounterID)
	local raid, instanceID = RaidHere()
	local area = AreaText()
	if not raid or not area then
		return
	end
	for _, boss in ipairs(raid.bosses) do
		local ok, same = pcall(function() return boss.encounterID == encounterID end)
		if ok and same == true then
			LearnedAreas(instanceID, true)[area] = boss.id
			ns:Fire("ProvidersChanged")
			return
		end
	end
end)

-- The saved talent build (a Set Talent Build action) for where the player
-- is now, in the current spec, or nil.
function Encounters:CurrentBuild()
	local kind, id = self:Current()
	local data = ns.GetEncounterTalents and ns:GetEncounterTalents()
	if not kind or not data then
		return nil
	end
	local specID = Talents.CurrentSpecID()
	local spec = specID and data.bySpec and data.bySpec[specID]
	local list = spec and (kind == "dungeon" and spec.dungeons or spec.bosses)
	return list and list[id], kind .. ":" .. id
end

-- /asm debug: what the boss and dungeon checks see right now.
function Encounters:Debug()
	local name, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
	ns:Print(("Instance: %s (%s, id %s)"):format(tostring(name), tostring(instanceType), tostring(instanceID)))
	ns:Print("Area: " .. tostring(AreaText()) .. (InCombatLockdown() and " (in combat)" or ""))
	local raids = self:GetRaids()
	ns:Print(("Raids this season: %d"):format(#raids))
	for _, raid in ipairs(raids) do
		local here = raid.mapID == instanceID and " |cff1eff00<- here|r" or ""
		ns:Print(("  %s (id %s, %d bosses)%s"):format(tostring(raid.name), tostring(raid.mapID), #raid.bosses, here))
		if raid.mapID == instanceID then
			for _, boss in ipairs(raid.bosses) do
				ns:Print(("    %s: %s"):format(boss.name, self:AreaForBoss(raid.mapID, boss.id) or "area not learned yet"))
			end
		end
	end
	local kind, id, how = self:Current()
	ns:Print("Match: " .. (kind and (kind .. " " .. id .. (how and (" (by " .. how .. ")") or "")) or "none"))
	local build = self:CurrentBuild()
	ns:Print("Build for this spec: " .. (build and (build.name or "?") or "none"))
end

-- Season data can arrive after login.
ns:OnOptional("CHALLENGE_MODE_MAPS_UPDATE", function()
	dungeonCache = nil
	ns:Fire("ProvidersChanged")
end)
ns:On("PLAYER_ENTERING_WORLD", function()
	if C_MythicPlus and C_MythicPlus.RequestMapInfo then
		C_MythicPlus.RequestMapInfo()
	end
end)
