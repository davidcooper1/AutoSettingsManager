local _, ns = ...

-- ---------------------------------------------------------------------------
-- API shims: Retail and Forever share most of the client, but some calls moved
-- into C_ namespaces over time. Resolve whatever this client offers.
-- ---------------------------------------------------------------------------
local SpecAPI = C_SpecializationInfo or {}
local GetSpecializationIndex = SpecAPI.GetSpecialization or GetSpecialization
local GetSpecializationInfoByIndex = SpecAPI.GetSpecializationInfo or GetSpecializationInfo
local GetSpecializationRoleByIndex = SpecAPI.GetSpecializationRole or GetSpecializationRole
local GetSpecInfoForClass = SpecAPI.GetSpecializationInfoForClassID or GetSpecializationInfoForClassID
local GetNumSpecsForClass = SpecAPI.GetNumSpecializationsForClassID or GetNumSpecializationsForClassID
local GetSpecInfoByID = SpecAPI.GetSpecializationInfoByID or GetSpecializationInfoByID

-- Spec info for the i-th spec of a class. Forever has no
-- GetSpecializationInfoForClassID, but its C_SpecializationInfo.GetSpecializationInfo
-- accepts a class ID as its seventh argument.
local function SpecInfoForClass(classID, index)
	if GetSpecInfoForClass then
		local specID, name = GetSpecInfoForClass(classID, index)
		if specID and name then
			return specID, name
		end
	end
	if SpecAPI.GetSpecializationInfo then
		local ok, specID, name = pcall(SpecAPI.GetSpecializationInfo, index, false, false, nil, nil, nil, classID)
		if ok and specID and specID ~= 0 and name then
			return specID, name
		end
	end
end

ns.HasSpecs = (GetSpecializationIndex ~= nil and GetNumSpecsForClass ~= nil
	and (GetSpecInfoForClass ~= nil or SpecAPI.GetSpecializationInfo ~= nil))

local WHITE = "ffffffff"

function ns.ClassColorMarkup(classFile)
	if C_ClassColor and C_ClassColor.GetClassColor then
		local color = C_ClassColor.GetClassColor(classFile)
		if color then
			return color:GenerateHexColor()
		end
	end
	local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
	return color and color.colorStr or WHITE
end

local function Colorize(text, hex)
	return "|c" .. (hex or WHITE) .. text .. "|r"
end
ns.Colorize = Colorize

-- ---------------------------------------------------------------------------
-- Option lists
-- ---------------------------------------------------------------------------
ns.KnownClassIDs = {
	WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7,
	MAGE = 8, WARLOCK = 9, MONK = 10, DRUID = 11, DEMONHUNTER = 12, EVOKER = 13,
}

local classCache
function ns.GetClasses()
	if classCache then
		return classCache
	end
	classCache = {}
	-- Look classes up by class ID. Forever's global GetClassInfo indexes its own
	-- shorter class list, so Druid (ID 11) can't be found through it there;
	-- C_CreatureInfo.GetClassInfo takes the real class ID in both flavors.
	local function Lookup(id)
		if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
			local info = C_CreatureInfo.GetClassInfo(id)
			if info and info.classFile then
				return info.className, info.classFile, info.classID or id
			end
		end
		local name, file, classID = GetClassInfo(id)
		if name and file and (classID == nil or classID == id) then
			return name, file, id
		end
	end

	local ids = {}
	if SpecAPI.GetAllClassIDs then
		ids = SpecAPI.GetAllClassIDs() or {}
	end
	if #ids == 0 then
		for id = 1, 32 do
			table.insert(ids, id)
		end
	end

	local byFile = {}
	for _, id in ipairs(ids) do
		local name, file, classID = Lookup(id)
		if name and file and not byFile[file] then
			byFile[file] = { value = file, label = name, classID = classID, color = ns.ClassColorMarkup(file) }
		end
	end

	-- CLASS_SORT_ORDER lists the playable classes for this game flavor (Forever
	-- has nine); use it to leave out classes that exist in data but not in play.
	if type(CLASS_SORT_ORDER) == "table" and #CLASS_SORT_ORDER > 0 then
		for _, file in ipairs(CLASS_SORT_ORDER) do
			if not byFile[file] and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file] then
				-- Last resort so a playable class is never missing from the list.
				local id = ns.KnownClassIDs[file]
				byFile[file] = { value = file, label = LOCALIZED_CLASS_NAMES_MALE[file], classID = id, color = ns.ClassColorMarkup(file) }
			end
			if byFile[file] then
				table.insert(classCache, byFile[file])
			end
		end
	else
		for _, class in pairs(byFile) do
			table.insert(classCache, class)
		end
	end
	table.sort(classCache, function(a, b) return a.label < b.label end)
	return classCache
end

function ns.GetClassByFile(file)
	for _, c in ipairs(ns.GetClasses()) do
		if c.value == file then
			return c
		end
	end
end

local specCache
function ns.GetSpecs()
	if specCache then
		return specCache
	end
	specCache = {}
	if not ns.HasSpecs then
		return specCache
	end
	for _, class in ipairs(ns.GetClasses()) do
		local count = class.classID and GetNumSpecsForClass(class.classID) or 0
		for i = 1, count do
			local specID, specName = SpecInfoForClass(class.classID, i)
			if specID and specName then
				table.insert(specCache, {
					value = specID,
					label = class.label .. " - " .. specName,
					classFile = class.value,
					color = class.color,
				})
			end
		end
	end
	return specCache
end

function ns.GetSpecClassFile(specID)
	for _, s in ipairs(ns.GetSpecs()) do
		if s.value == specID then
			return s.classFile
		end
	end
	if GetSpecInfoByID then
		local file = select(6, GetSpecInfoByID(specID))
		if file then
			return file
		end
	end
	if SpecAPI.GetClassIDFromSpecID then
		local classID = SpecAPI.GetClassIDFromSpecID(specID)
		for _, c in ipairs(ns.GetClasses()) do
			if c.classID == classID then
				return c.value
			end
		end
	end
end

ns.Roles = {
	{ value = "TANK", label = TANK or "Tank" },
	{ value = "HEALER", label = HEALER or "Healer" },
	{ value = "DAMAGER", label = DAMAGER or "Damage" },
}

local baseResolutions = {
	"1280x720", "1366x768", "1600x900", "1920x1080", "1920x1200", "2560x1080",
	"2560x1440", "2560x1600", "3440x1440", "3840x1600", "3840x2160", "5120x1440", "5120x2160",
}

local function ParseResolution(text)
	local w, h = tostring(text or ""):match("^(%d+)x(%d+)$")
	return tonumber(w), tonumber(h)
end
ns.ParseResolution = ParseResolution

function ns.GetResolutions()
	local list, seen = {}, {}
	local function add(res)
		if res and not seen[res] then
			seen[res] = true
			local w, h = ParseResolution(res)
			table.insert(list, { value = res, label = w .. " x " .. h, w = w, h = h })
		end
	end
	for _, res in ipairs(baseResolutions) do
		add(res)
	end
	add(ns.GetCurrentResolution())
	table.sort(list, function(a, b)
		if a.w ~= b.w then return a.w < b.w end
		return a.h < b.h
	end)
	return list
end

ns.AspectRatios = {
	{ value = "4:3", label = "4:3", ratio = 4 / 3 },
	{ value = "16:10", label = "16:10", ratio = 16 / 10 },
	{ value = "16:9", label = "16:9", ratio = 16 / 9 },
	{ value = "21:9", label = "21:9 (Ultrawide)", ratio = 64 / 27 },
	{ value = "32:9", label = "32:9 (Super ultrawide)", ratio = 32 / 9 },
}

-- WoW Forever is the "Camelot" project. Its Blizzard_ProjectConstants sets
-- WOW_PROJECT_ID to WOW_PROJECT_CAMELOT (18); Forever's interface number is 16xxx.
ns.IsForever = (WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)
	or (math.floor((select(4, GetBuildInfo()) or 0) / 1000) == 16)

-- notInForever: content that doesn't exist in WoW Forever.
local allInstanceTypes = {
	{ value = "none", label = "Open World" },
	{ value = "party", label = "Dungeon" },
	{ value = "raid", label = "Raid" },
	{ value = "delve", label = "Delve", notInForever = true },
	{ value = "scenario", label = "Scenario", notInForever = true },
	{ value = "pvp", label = "Battleground" },
	{ value = "arena", label = "Arena", notInForever = true },
}

ns.InstanceTypes = {}
for _, t in ipairs(allInstanceTypes) do
	if not (ns.IsForever and t.notInForever) then
		table.insert(ns.InstanceTypes, t)
	end
end

ns.GroupTypes = {
	{ value = "solo", label = "Solo" },
	{ value = "party", label = "Party" },
	{ value = "raid", label = "Raid Group" },
}

-- ---------------------------------------------------------------------------
-- Condition types
-- ---------------------------------------------------------------------------
local EQ = { "is", "is not" }

ns.ConditionTypes = {
	-- Always: the whole rule's condition (offered only at the top level). The
	-- rule always matches, and its actions are re-applied whenever one of
	-- those settings is changed by hand (see Engine.lua).
	{ key = "always", label = "Always", ops = { "is" }, options = function() return {} end,
		noValue = true, topLevelOnly = true },
	{ key = "class", label = "Class", ops = EQ, options = ns.GetClasses },
	{ key = "spec", label = "Specialization", ops = EQ, options = ns.GetSpecs, requiresSpecs = true },
	{ key = "role", label = "Role", ops = EQ, options = function() return ns.Roles end },
	{ key = "resolution", label = "Display Resolution", ops = { "is", "is at least", "is at most" }, options = ns.GetResolutions },
	{ key = "aspect", label = "Aspect Ratio", ops = EQ, options = function() return ns.AspectRatios end },
	{ key = "instance", label = "Instance Type", ops = EQ, options = function() return ns.InstanceTypes end },
	{ key = "group", label = "Group Type", ops = EQ, options = function() return ns.GroupTypes end },
}

ns.ConditionTypeByKey = {}
for _, t in ipairs(ns.ConditionTypes) do
	ns.ConditionTypeByKey[t.key] = t
end

function ns.GetAvailableConditionTypes()
	local list = {}
	for _, t in ipairs(ns.ConditionTypes) do
		if not t.requiresSpecs or ns.HasSpecs then
			table.insert(list, t)
		end
	end
	return list
end

function ns.GetOption(typeKey, value)
	local t = ns.ConditionTypeByKey[typeKey]
	if not t then
		return
	end
	for _, opt in ipairs(t.options()) do
		if opt.value == value then
			return opt
		end
	end
end

function ns.FormatValue(typeKey, value)
	if value == nil then
		return "..."
	end
	local opt = ns.GetOption(typeKey, value)
	if opt then
		return opt.color and Colorize(opt.label, opt.color) or opt.label
	end
	return tostring(value)
end

-- ---------------------------------------------------------------------------
-- Current game state
-- ---------------------------------------------------------------------------
function ns.GetCurrentResolution()
	local w, h = GetPhysicalScreenSize()
	if w and h and w > 0 and h > 0 then
		return string.format("%dx%d", w, h)
	end
end

local function NearestAspect(w, h)
	if not w or not h or h == 0 then
		return
	end
	local ratio, best, bestDiff = w / h, nil, math.huge
	for _, a in ipairs(ns.AspectRatios) do
		local diff = math.abs(a.ratio - ratio)
		if diff < bestDiff then
			best, bestDiff = a.value, diff
		end
	end
	return best
end

local function CurrentInstanceType()
	local inInstance, instanceType = IsInInstance()
	if not inInstance then
		return "none"
	end
	-- Delves run as scenarios. Only look for one inside a scenario: in Forever
	-- the delve checks can report true inside dungeons, which made dungeons
	-- match "Delve".
	if instanceType == "scenario" then
		if C_PartyInfo and C_PartyInfo.IsDelveInProgress and C_PartyInfo.IsDelveInProgress() then
			return "delve"
		end
		local difficultyID = select(3, GetInstanceInfo())
		if difficultyID == 208 then
			return "delve"
		end
	end
	return instanceType or "none"
end

local function CurrentSpecAndRole()
	local specID, role
	if GetSpecializationIndex then
		local index = GetSpecializationIndex()
		if index and index > 0 then
			specID = GetSpecializationInfoByIndex and GetSpecializationInfoByIndex(index)
			role = GetSpecializationRoleByIndex and GetSpecializationRoleByIndex(index)
		end
	end
	if not role or role == "NONE" then
		local assigned = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
		if assigned and assigned ~= "NONE" then
			role = assigned
		end
	end
	return specID, role
end

function ns.GetContext()
	local _, classFile = UnitClass("player")
	local specID, role = CurrentSpecAndRole()
	local resolution = ns.GetCurrentResolution()
	local w, h = ParseResolution(resolution)
	local group = IsInRaid() and "raid" or (IsInGroup() and "party" or "solo")
	return {
		class = classFile,
		spec = specID,
		role = role,
		resolution = resolution,
		aspect = NearestAspect(w, h),
		instance = CurrentInstanceType(),
		group = group,
		-- "dungeon:<id>" / "boss:<id>" for the Encounter Talents tab.
		encounter = ns.Encounters and select(2, ns.Encounters:CurrentBuild()) or nil,
	}
end

-- Short text describing the context; used to avoid re-prompting the same situation.
function ns.ContextSignature(ctx)
	return table.concat({
		tostring(ctx.class), tostring(ctx.spec), tostring(ctx.role), tostring(ctx.resolution),
		tostring(ctx.aspect), tostring(ctx.instance), tostring(ctx.group), tostring(ctx.encounter),
	}, "|")
end

-- ---------------------------------------------------------------------------
-- Raid boss areas for the Encounter Talents tab (Midnight Season 2).
--
-- The subzone names (shown above the minimap) where each boss is fought,
-- by raid instance ID and boss name as the Encounter Journal shows it.
-- Update these each season. Bosses not listed here are still matched by an
-- area named after them, by the area learned when they're pulled, and a
-- raid with a single boss matches anywhere inside it.
-- Sources: warcraft.wiki.gg, Blizzard's raid announcement, Wowhead and
-- Method guides (December 2026).
-- ---------------------------------------------------------------------------
ns.BossAreas = {
	-- The Venomous Abyss
	[3004] = {
		["Nek'zali the Soulcoiler"] = { "The Soulcoil Well", "Crypt of the Soulcoilers" },
		["Entombed Sentinels"] = { "The Vile Crypt" },
		["Vashnik the Malignant"] = { "The Chamber of Virulence", "Halls of the Malignant" },
		["The Lost Explorers"] = { "Mor'zahi's Tomb" },
		["Sszorak"] = { "Altar of the Six Winds" },
		["The Twin Fangs"] = { "Pit of Fangs" },
		["The Coiled Altar"] = { "The Coiled Altar" },
		["Ula'tek"] = { "The Tomb of Ula'tek" },
	},
	-- The Unbinding of Kith'ix
	[3095] = {
		["Kith'ix"] = { "Kith'ix's Prison" },
	},
}
