local _, ns = ...

local Rules = ns.Rules

-- ---------------------------------------------------------------------------
-- Layout constants
-- ---------------------------------------------------------------------------
local PAD = 12             -- inner padding of a rule card
local LABEL_W = 40         -- width of the "If" / "Then" column
local INDENT = 24          -- indent per nesting level
local ROW_H = 30
local JOIN_H = 18
local CARD_GAP = 12

local RAIL_COLORS = {
	{ 1.00, 0.82, 0.00 },  -- gold
	{ 0.24, 0.61, 1.00 },  -- blue
	{ 0.70, 0.34, 0.94 },  -- purple
	{ 0.12, 1.00, 0.00 },  -- green
}

local STATUS_TEXT = {
	match = { "Match", "ff1eff00" },
	skip = { "Skipped", "ffc77dff" },
	nomatch = { "No match", "ff9d9d9d" },
	incomplete = { "Incomplete", "ffff8000" },
}

local function TemplateExists(name)
	if C_XMLUtil and C_XMLUtil.GetTemplateInfo then
		return C_XMLUtil.GetTemplateInfo(name) ~= nil
	end
	return false
end

local DROPDOWN_TEMPLATE = TemplateExists("WowStyle1DropdownTemplate") and "WowStyle1DropdownTemplate" or "WowStyle2DropdownTemplate"
local SCROLL_TEMPLATE = "UIPanelScrollFrameTemplate"
local CLOSE_TEMPLATE = TemplateExists("UIPanelCloseButtonNoScripts") and "UIPanelCloseButtonNoScripts" or "UIPanelCloseButton"

-- ---------------------------------------------------------------------------
-- Tiny frame pool: everything on the page is rebuilt from the rules table, so
-- widgets are recycled instead of created on every change.
-- ---------------------------------------------------------------------------
local function NewPool(create)
	return { create = create, free = {}, used = {} }
end

local function Acquire(pool)
	local obj = table.remove(pool.free) or pool.create()
	table.insert(pool.used, obj)
	obj:ClearAllPoints()
	obj:Show()
	return obj
end

local function ReleaseAll(pool)
	for _, obj in ipairs(pool.used) do
		obj:Hide()
		obj:ClearAllPoints()
		table.insert(pool.free, obj)
	end
	wipe(pool.used)
end

-- ---------------------------------------------------------------------------
-- Panel
-- ---------------------------------------------------------------------------
local panel = CreateFrame("Frame")
panel:Hide()
ns.panel = panel

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
title:SetPoint("TOPLEFT", 7, -22)
title:SetText(ns.TITLE)

-- Fixed header: the title, plus Save (which saves both tabs) and its status.
local saveButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
saveButton:SetSize(96, 22)
saveButton:SetPoint("TOPRIGHT", -36, -16)
saveButton:SetText(SAVE or "Save")

local saveStatus = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
saveStatus:SetPoint("RIGHT", saveButton, "LEFT", -10, 0)
saveStatus:SetJustifyH("RIGHT")

local divider = panel:CreateTexture(nil, "ARTWORK")
if not divider:SetAtlas("Options_HorizontalDivider", true) then
	divider:SetColorTexture(1, 1, 1, 0.2)
	divider:SetHeight(1)
end
divider:SetPoint("TOP", 0, -50)
divider:SetPoint("LEFT", 0, 0)
divider:SetPoint("RIGHT", -20, 0)

-- ---------------------------------------------------------------------------
-- Tabs: the same MinimalTabTemplate and radio button group the Settings
-- window uses for its own Game / AddOns tabs.
-- ---------------------------------------------------------------------------
-- Account Rules and Character Rules are the same page drawn from different
-- lists; Encounter Talents and Actions are pages of their own.
local TAB_ACCOUNT, TAB_CHARACTER, TAB_ENCOUNTER, TAB_ACTIONS = 1, 2, 3, 4
local currentTab = TAB_ACCOUNT

local function IsRulesTab(tab)
	return tab == TAB_ACCOUNT or tab == TAB_CHARACTER
end

local function MakeTab(text)
	local tab = CreateFrame("Button", nil, panel, "MinimalTabTemplate")
	tab:SetHeight(37)
	tab.baseText = text
	tab.Text:SetText(text)
	tab:SetWidth(tab.Text:GetStringWidth() + 40)
	return tab
end

local accountTab = MakeTab("Account Rules")
accountTab:SetPoint("TOPLEFT", 6, -54)
local characterTab = MakeTab("Character Rules")
characterTab:SetPoint("TOPLEFT", accountTab, "TOPRIGHT", 5, 0)
local encounterTab = MakeTab("Encounter Talents")
encounterTab:SetPoint("TOPLEFT", characterTab, "TOPRIGHT", 5, 0)
local actionsTab = MakeTab("Actions")
actionsTab:SetPoint("TOPLEFT", encounterTab, "TOPRIGHT", 5, 0)
local tabs = { accountTab, characterTab, encounterTab, actionsTab }
-- Forever has no Mythic+ or current-season raids: no Encounter Talents tab.
-- (The tab stays in the list, hidden, so the tab numbers don't change.)
if ns.IsForever then
	encounterTab:Hide()
	actionsTab:ClearAllPoints()
	actionsTab:SetPoint("TOPLEFT", characterTab, "TOPRIGHT", 5, 0)
end

-- The tab body: a bordered inset the tabs sit on, the same way the Settings
-- window's Game / AddOns tabs sit on its inner frame.
local body
do
	local ok, frame = pcall(CreateFrame, "Frame", nil, panel, "InsetFrameTemplate")
	if ok and frame then
		body = frame
	else
		body = CreateFrame("Frame", nil, panel, BackdropTemplateMixin and "BackdropTemplate" or nil)
		if body.SetBackdrop then
			body:SetBackdrop({
				bgFile = "Interface\\FrameGeneral\\UI-Background-Marble",
				edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
				tile = true, tileSize = 256, edgeSize = 12,
				insets = { left = 3, right = 3, top = 3, bottom = 3 },
			})
			body:SetBackdropBorderColor(0.6, 0.6, 0.6)
		end
	end
end
body:SetPoint("TOPLEFT", accountTab, "BOTTOMLEFT", -6, 0)
body:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
body:SetPoint("BOTTOM", panel, "BOTTOM", 0, 2)

-- Each tab has its own description and "New" button above the shared list.
local tabInfo = body:CreateFontString(nil, "ARTWORK", "GameFontNormal")
tabInfo:SetPoint("TOPLEFT", body, "TOPLEFT", 12, -16)
tabInfo:SetPoint("RIGHT", body, "RIGHT", -150, 0)
tabInfo:SetJustifyH("LEFT")

local newRuleButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
newRuleButton:SetSize(110, 22)
newRuleButton:SetPoint("TOPRIGHT", body, "TOPRIGHT", -12, -11)
newRuleButton:SetText("New Rule")

local newActionButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
newActionButton:SetSize(110, 22)
newActionButton:SetPoint("TOPRIGHT", body, "TOPRIGHT", -12, -11)
newActionButton:SetText("New Action")

-- Encounter Talents: the specialization picker sits here, above the list,
-- so it stays in view while scrolling (set up in Refresh).
local encounterSpecDropdown = CreateFrame("DropdownButton", nil, panel, DROPDOWN_TEMPLATE)
encounterSpecDropdown:SetWidth(190)
encounterSpecDropdown:SetPoint("TOPRIGHT", body, "TOPRIGHT", -12, -9)
encounterSpecDropdown:Hide()
local encounterSpecLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
encounterSpecLabel:SetPoint("RIGHT", encounterSpecDropdown, "LEFT", -8, 0)
encounterSpecLabel:SetText("Specialization")
encounterSpecLabel:Hide()

local RULES_ORDER = "Account rules run first, then character rules, so a character rule wins when both change the same setting."
local TAB_TEXT = {
	[TAB_ACCOUNT] = {
		info = "These rules apply to every character on this account.",
		tooltip = RULES_ORDER,
		empty = "You haven't created any account rules yet.\n\nClick |cffffd100New Rule|r to add one.",
	},
	[TAB_CHARACTER] = {
		-- info is filled in with the character's name (see Refresh).
		tooltip = RULES_ORDER,
		empty = "You haven't created any rules for this character yet.\n\nClick |cffffd100New Rule|r to add one.",
	},
	[TAB_ENCOUNTER] = {
		info = "Talent builds for each dungeon and raid boss.",
		tooltip = "Mythic+: the build is loaded when you zone into the dungeon.\nRaid: the build is loaded when you walk into the boss's area (the name above the minimap) while out of combat. Each boss's area is learned the first time you pull it.\n\nThese run after your rules, so they win for talents.",
		empty = "",
	},
	[TAB_ACTIONS] = {
		info = "Name a set of changes once, then use it in any rule with Run Action.",
		empty = "You haven't created any actions yet.\n\nClick |cffffd100New Action|r to add one.",
	},
}

-- Keep the tabs above the body's top border so the selected tab joins it.
for index, tab in ipairs(tabs) do
	tab:SetFrameLevel(body:GetFrameLevel() + 3)
	-- The rules tabs explain the order the two lists run in.
	tab:HookScript("OnEnter", function(self)
		local tooltip = TAB_TEXT[index].tooltip
		if tooltip then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(self.baseText)
			GameTooltip:AddLine(tooltip, 1, 1, 1, true)
			GameTooltip:Show()
		end
	end)
	tab:HookScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

-- ---------------------------------------------------------------------------
-- Draft: the page edits a copy of the saved rules and actions. Nothing is
-- stored or evaluated until Save is pressed; Save saves every tab.
-- ---------------------------------------------------------------------------
local draft = nil
local dirtyTabs = { [TAB_ACCOUNT] = false, [TAB_CHARACTER] = false, [TAB_ENCOUNTER] = false, [TAB_ACTIONS] = false }
local simplified = {}   -- rule id -> groups merged by the last Save
local lastSaveMessage

local function EnsureDraft()
	if not draft then
		draft = {
			[TAB_ACCOUNT] = ns.DeepCopy(ns:GetRules()),
			[TAB_CHARACTER] = ns.DeepCopy(ns:GetCharacterRules()),
			encounter = ns.DeepCopy(ns:GetEncounterTalents()),
			actions = ns.DeepCopy(ns:GetActions()),
		}
	end
	return draft
end

-- The rule list being edited on a rules tab (the visible one by default).
local function Draft(tab)
	return EnsureDraft()[tab or currentTab]
end

local function DraftActions()
	return EnsureDraft().actions
end

local function DraftEncounter()
	return EnsureDraft().encounter
end

local function IsDirty()
	for _, dirty in pairs(dirtyTabs) do
		if dirty then
			return true
		end
	end
	return false
end

local function UpdateSaveState()
	local dirty = IsDirty()
	saveButton:SetEnabled(dirty)
	if dirty then
		saveStatus:SetText("|cffff8000Unsaved changes|r")
	else
		saveStatus:SetText(lastSaveMessage or "")
	end
	-- A tab with unsaved edits gets an orange marker.
	for index, tab in ipairs(tabs) do
		local text = tab.baseText
		if dirtyTabs[index] then
			text = text .. " |cffff8000*|r"
		end
		tab.Text:SetText(text)
		tab:SetWidth(tab.Text:GetStringWidth() + 40)
	end
end

local scroll = CreateFrame("ScrollFrame", nil, panel, SCROLL_TEMPLATE)
scroll:SetPoint("TOPLEFT", body, "TOPLEFT", 6, -42)
scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -30, 6)

local content = CreateFrame("Frame", nil, scroll)
content:SetSize(1, 1)
scroll:SetScrollChild(content)

local emptyText = content:CreateFontString(nil, "ARTWORK", "GameFontDisableLarge")
emptyText:SetPoint("TOP", scroll, "TOP", 0, -40)
emptyText:SetWidth(420)

-- ---------------------------------------------------------------------------
-- Widget pools
-- ---------------------------------------------------------------------------
local WIDGET_LEVEL_OFFSET = 5
-- How dark a card is drawn over the panel background.
local CARD_ALPHA = 0.6

-- Card backgrounds are textures on the scroll child itself; a child frame
-- would draw over the labels and guide lines that live on the scroll child.
local bgPool = NewPool(function()
	return content:CreateTexture(nil, "BACKGROUND", nil, -2)
end)
local headerBgPool = NewPool(function()
	return content:CreateTexture(nil, "BACKGROUND", nil, 0)
end)

local textPool = NewPool(function()
	return content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
end)

local linePool = NewPool(function()
	return content:CreateTexture(nil, "ARTWORK")
end)

local iconPool = NewPool(function()
	return content:CreateTexture(nil, "ARTWORK")
end)

-- Pooled buttons are reused for different jobs, so tooltips are data on the
-- button rather than scripts that would stick to the next use.
local function AddTooltipHooks(b)
	b:HookScript("OnEnter", function(self)
		if self.asmTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.asmTooltip[1])
			if self.asmTooltip[2] then
				GameTooltip:AddLine(self.asmTooltip[2], 1, 1, 1, true)
			end
			GameTooltip:Show()
		end
	end)
	b:HookScript("OnLeave", function(self)
		if self.asmTooltip then
			GameTooltip:Hide()
		end
	end)
	return b
end

local buttonPool = NewPool(function()
	return AddTooltipHooks(CreateFrame("Button", nil, content, "UIPanelButtonTemplate"))
end)

local checkPool = NewPool(function()
	local b = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
	b:SetSize(26, 26)
	return AddTooltipHooks(b)
end)

local closePool = NewPool(function()
	local b = CreateFrame("Button", nil, content, CLOSE_TEMPLATE)
	b:SetSize(24, 24)
	return AddTooltipHooks(b)
end)

-- Red square arrow buttons from Interface\Buttons\128RedButton (the same
-- sheet as the red close button). Pixel rectangles of each state on the
-- 512x2048 texture.
local RED_BUTTON_FILE = "Interface\\Buttons\\128RedButton"
local ARROW_COORDS = {
	Up = {
		normal = { 130, 915, 258, 1035 },
		pushed = { 130, 1045, 258, 1165 },
		disabled = { 260, 915, 388, 1035 },
	},
	Down = {
		normal = { 294, 525, 422, 645 },
		pushed = { 0, 915, 128, 1035 },
		disabled = { 294, 655, 422, 775 },
	},
}

local function SetSheetTexture(texture, rect)
	texture:SetTexture(RED_BUTTON_FILE)
	texture:SetTexCoord(rect[1] / 512, rect[3] / 512, rect[2] / 2048, rect[4] / 2048)
end

local function MakeArrow(direction)
	local b = CreateFrame("Button", nil, content)
	b:SetSize(24, 23)
	local coords = ARROW_COORDS[direction]
	b:SetNormalTexture(RED_BUTTON_FILE)
	SetSheetTexture(b:GetNormalTexture(), coords.normal)
	b:SetPushedTexture(RED_BUTTON_FILE)
	SetSheetTexture(b:GetPushedTexture(), coords.pushed)
	b:SetDisabledTexture(RED_BUTTON_FILE)
	SetSheetTexture(b:GetDisabledTexture(), coords.disabled)
	b:SetHighlightAtlas("RedButton-Highlight", "ADD")
	return AddTooltipHooks(b)
end
local upPool = NewPool(function() return MakeArrow("Up") end)
local downPool = NewPool(function() return MakeArrow("Down") end)

local dropdownPool = NewPool(function()
	local dd = CreateFrame("DropdownButton", nil, content, DROPDOWN_TEMPLATE)
	-- Menus are only built when they are opened. Building every dropdown's
	-- menu on each page refresh (hundreds of rows for the addon lists) made
	-- every edit stutter. The shown text is set directly instead (ShowText).
	local open = dd.OpenMenu
	function dd:OpenMenu()
		self.asmOpening = true
		open(self)
		self.asmOpening = false
	end
	-- The searchable dropdown closes and reopens its menu on every keystroke.
	-- Skip the open/close sounds for those reopens only; the events still fire,
	-- and a normal open or close sounds as usual.
	function dd:OnMenuOpened(menu)
		if self.asmReopening then
			self:TriggerEvent(DropdownButtonMixin.Event.OnMenuOpen, self)
		else
			DropdownButtonMixin.OnMenuOpened(self, menu)
		end
	end
	function dd:OnMenuClosed(menu, closeReason)
		if self.asmReopening then
			self:TriggerEvent(DropdownButtonMixin.Event.OnMenuClose, self, menu, closeReason)
		else
			DropdownButtonMixin.OnMenuClosed(self, menu, closeReason)
		end
	end
	return dd
end)

local editPool = NewPool(function()
	local box = CreateFrame("EditBox", nil, content, "InputBoxTemplate")
	box:SetAutoFocus(false)
	box:SetFontObject("ChatFontNormal")
	box:SetMaxLetters(60)
	box:SetScript("OnEnterPressed", EditBox_ClearFocus)
	box:SetScript("OnEscapePressed", EditBox_ClearFocus)
	return box
end)

local allPools = { bgPool, headerBgPool, textPool, linePool, iconPool, buttonPool, checkPool, closePool, upPool, downPool, dropdownPool, editPool }

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
local Refresh
local TalentBuildPicker

-- Several events often arrive in the same frame (a spec change fires four,
-- and addons loading on demand fire one each). Each asks for a rebuild, but
-- only one is done, on the next frame. A rebuild done directly in the
-- meantime (Refresh) makes the queued one unnecessary.
local refreshQueued = false
local function QueueRefresh()
	if refreshQueued then
		return
	end
	refreshQueued = true
	C_Timer.After(0, function()
		if refreshQueued then
			Refresh()
		end
	end)
end

-- Marks the visible tab as changed. Without rebuild, only the save state is
-- updated (used while typing in a name field so it keeps focus).
-- A tab counts as changed only while its draft differs from what is saved,
-- so undoing an edit by hand clears the unsaved state again.
local function RecheckDirty()
	local d = EnsureDraft()
	dirtyTabs[TAB_ACCOUNT] = not ns.DeepEqual(d[TAB_ACCOUNT], ns:GetRules())
	dirtyTabs[TAB_CHARACTER] = not ns.DeepEqual(d[TAB_CHARACTER], ns:GetCharacterRules())
	dirtyTabs[TAB_ENCOUNTER] = not ns.DeepEqual(d.encounter, ns:GetEncounterTalents())
	dirtyTabs[TAB_ACTIONS] = not ns.DeepEqual(d.actions, ns:GetActions())
end

local function MarkDirty()
	RecheckDirty()
	lastSaveMessage = nil
	wipe(simplified)
	UpdateSaveState()
end

local function Changed()
	RecheckDirty()
	lastSaveMessage = nil
	wipe(simplified)
	UpdateSaveState()
	-- Rebuild after the click that triggered it has finished (a menu may be
	-- closing on one of the widgets about to be recycled).
	QueueRefresh()
end

local function Place(widget, x, y)
	widget:SetPoint("TOPLEFT", content, "TOPLEFT", x, y)
	widget:SetFrameLevel(content:GetFrameLevel() + WIDGET_LEVEL_OFFSET)
end

local function Text(x, y, text, font, width)
	local fs = Acquire(textPool)
	font = font or "GameFontNormal"
	fs:SetFontObject(font)
	-- Font strings are reused: clear what an earlier use may have changed
	-- (e.g. the coloured AND / OR labels), so the font's own colour shows.
	local fontObject = type(font) == "string" and _G[font] or font
	if fontObject and fontObject.GetTextColor then
		fs:SetTextColor(fontObject:GetTextColor())
	end
	fs:SetWordWrap(true)   -- the default for a new font string
	fs:SetText(text)
	fs:SetJustifyH("LEFT")
	fs:SetWidth(width or 0)
	fs:SetPoint("TOPLEFT", content, "TOPLEFT", x, y)
	return fs
end

local function Button(x, y, text, width, onClick, height)
	local b = Acquire(buttonPool)
	b:SetSize(width, height or 22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	b:Enable()
	b.asmTooltip = nil
	Place(b, x, y)
	return b
end

-- A checkbox with a label to its right. onClick(checked).
local function Checkbox(x, y, label, checked, onClick, tooltip)
	local b = Acquire(checkPool)
	b:SetChecked(checked and true or false)
	b:SetScript("OnClick", function(self)
		onClick(self:GetChecked())
	end)
	b.asmTooltip = tooltip
	Place(b, x, y)
	Text(x + 28, y - 6, label, "GameFontHighlight")
	return b
end

local function Close(x, y, onClick, tooltip)
	local b = Acquire(closePool)
	b:SetScript("OnClick", onClick)
	b.asmTooltip = { tooltip }
	Place(b, x, y)
	return b
end

local function Arrow(pool, x, y, enabled, onClick)
	local b = Acquire(pool)
	b:SetEnabled(enabled)
	b:SetScript("OnClick", onClick)
	b.asmTooltip = { pool == upPool and "Move rule up" or "Move rule down" }
	Place(b, x, y)
	return b
end

local function Rail(x, top, bottom, color)
	local t = Acquire(linePool)
	t:SetColorTexture(color[1], color[2], color[3], 0.85)
	t:SetPoint("TOPLEFT", content, "TOPLEFT", x, top)
	t:SetSize(2, top - bottom)
	return t
end

local function HLine(x, y, width)
	local t = Acquire(linePool)
	t:SetColorTexture(1, 1, 1, 0.12)
	t:SetPoint("TOPLEFT", content, "TOPLEFT", x, y)
	t:SetSize(width, 1)
	return t
end

-- options: list of { value, label, color }; selected: current value.
-- True while the dropdown's menu is being opened (or is open). At other times
-- the generator adds nothing, so refreshing the page stays cheap.
local function Building(dd)
	return dd.asmOpening or dd:IsMenuOpen()
end

-- The dropdown's text: the selected option's label, else the default text.
local function ShowText(dd, options, selected, defaultText)
	local text = defaultText or "Select..."
	if selected ~= nil then
		for _, opt in ipairs(options) do
			if opt.value == selected then
				text = opt.color and ns.Colorize(opt.label, opt.color) or opt.label
				if opt.icon then
					text = opt.icon .. " " .. text
				end
				break
			end
		end
	end
	dd:SetDefaultText(defaultText or "Select...")
	dd:OverrideText(text)
end

local function Dropdown(x, y, width, options, selected, onSelect, defaultText)
	local dd = Acquire(dropdownPool)
	dd:SetWidth(width)
	ShowText(dd, options, selected, defaultText)
	dd:SetupMenu(function(owner, root)
		if not Building(owner) then
			return
		end
		if #options > 20 and root.SetScrollMode then
			root:SetScrollMode(20 * 20)
		end
		for _, opt in ipairs(options) do
			local label = opt.color and ns.Colorize(opt.label, opt.color) or opt.label
			if opt.icon then
				label = opt.icon .. " " .. label
			end
			root:CreateRadio(label, function(value) return value == selected end, function(value)
				onSelect(value)
				Changed()
			end, opt.value)
		end
	end)
	Place(dd, x, y)
	return dd
end

-- A dropdown whose menu starts with the game's search box (SearchBoxTemplate,
-- the same box used by the Settings and AddOn list searches). Typing filters
-- the list. The menu is closed and reopened on each change rather than
-- regenerated in place: rebuilding an open scrolling menu left the old rows
-- drawn on top of the new ones.
local MIN_SEARCH_WIDTH = 220

local function Matches(opt, filter)
	if filter == "" then
		return true
	end
	local text = (opt.label or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
	return text:find(filter, 1, true) ~= nil
		or (opt.search and opt.search:lower():find(filter, 1, true) ~= nil)
end

local function SearchDropdown(x, y, width, options, selected, onSelect, defaultText)
	local dd = Acquire(dropdownPool)
	dd:SetWidth(width)
	ShowText(dd, options, selected, defaultText)
	dd:SetupMenu(function(owner, root)
		if not Building(owner) then
			return
		end
		-- A fresh open starts with an empty search; reopening to filter keeps it.
		if not owner.asmReopening then
			owner.asmFilter = ""
		end
		local filter = owner.asmFilter or ""
		local lowered = filter:lower()
		local menuWidth = math.max(width, MIN_SEARCH_WIDTH)
		root:SetMinimumWidth(menuWidth)

		local matches = {}
		for _, opt in ipairs(options) do
			if Matches(opt, lowered) then
				table.insert(matches, opt)
			end
		end

		-- The search box sits inside its own row, inset on both sides: its border
		-- art reaches a few pixels past the box, and the menu clips anything
		-- outside a row. After the menu lays out, the row is widened to end at
		-- the visible edge of the list (left of the scroll bar when there is
		-- one, see MenuProxyMixin:InitScrollLayout).
		local SEARCH_INSET = 8
		local searchRow = root:CreateFrame()
		searchRow:AddInitializer(function(row)
			row:SetSize(menuWidth - 24, 26)
			local box = row.asmSearch
			if not box then
				box = CreateFrame("EditBox", nil, row, "SearchBoxTemplate")
				box:SetHeight(20)
				box:SetAutoFocus(false)
				box:SetTextInsets(16, 20, 0, 0)   -- clear the magnifier and clear button
				row.asmSearch = box
			end
			box:ClearAllPoints()
			box:SetPoint("LEFT", row, "LEFT", SEARCH_INSET, 0)
			box:SetPoint("RIGHT", row, "RIGHT", -SEARCH_INSET, 0)
			box:Show()
			box:SetText(filter)
			box:SetScript("OnTextChanged", function(self)
				SearchBoxTemplate_OnTextChanged(self)
				local text = self:GetText()
				if text ~= (owner.asmFilter or "") then
					owner.asmFilter = text
					owner.asmReopening = true
					owner:CloseMenu()
					owner:OpenMenu()
					owner.asmReopening = false
				end
			end)
			box:SetScript("OnEscapePressed", function()
				owner:CloseMenu()
			end)
			box:SetScript("OnEnterPressed", function()
				-- Enter picks the first match.
				local first = matches[1]
				if first then
					onSelect(first.value)
					owner:CloseMenu()
					Changed()
				end
			end)
			C_Timer.After(0, function()
				if not box:IsVisible() then
					return
				end
				-- Find the menu that owns this row, then the right edge of the
				-- area its rows are visible in.
				local menu = row:GetParent()
				while menu and not (menu.ScrollBox and menu.ScrollBar) do
					menu = menu:GetParent()
				end
				local right
				if menu and menu.ScrollBox:IsShown() then
					right = menu.ScrollBox:GetRight()
				elseif menu then
					right = menu:GetRight() and (menu:GetRight() - SEARCH_INSET)
				end
				local left = row:GetLeft()
				if right and left and right - left > 60 then
					row:SetWidth(right - left)
				end
				-- Keep typing in the box after the menu is reopened.
				box:SetFocus()
				box:SetCursorPosition(#box:GetText())
			end)
		end)
		searchRow:AddResetter(function(row)
			-- Rows are pooled by the menu; leave nothing behind for other menus.
			local box = row.asmSearch
			if box then
				box:SetScript("OnTextChanged", SearchBoxTemplate_OnTextChanged)
				box:SetScript("OnEscapePressed", nil)
				box:SetScript("OnEnterPressed", nil)
				box:ClearFocus()
				box:Hide()
			end
		end)
		root:CreateDivider()

		if #matches == 0 then
			root:CreateTitle("|cff9d9d9dNo matches|r")
		end
		for _, opt in ipairs(matches) do
			local label = opt.color and ns.Colorize(opt.label, opt.color) or opt.label
			if opt.icon then
				label = opt.icon .. " " .. label
			end
			root:CreateRadio(label, function(value) return value == selected end, function(value)
				onSelect(value)
				Changed()
			end, opt.value)
		end
		root:SetScrollMode(20 * 20)
	end)
	Place(dd, x, y)
	return dd
end

local function ColorFor(depth)
	return RAIL_COLORS[(depth % #RAIL_COLORS) + 1]
end

-- ---------------------------------------------------------------------------
-- Conditions
-- ---------------------------------------------------------------------------
-- Condition types that make no sense on a character rule: a character's
-- class never changes.
local NOT_FOR_CHARACTER = { class = true }

-- current: the condition's type, kept in the list even when it would be left
-- out, so an existing condition still shows what it is.
-- topLevel: the condition is the rule's whole If (not inside a group); only
-- then is Always offered.
local function TypeOptions(current, topLevel)
	local list = {}
	for _, t in ipairs(ns.GetAvailableConditionTypes()) do
		local allowed = not (currentTab == TAB_CHARACTER and NOT_FOR_CHARACTER[t.key])
			and (topLevel or not t.topLevelOnly)
		if t.key == current or allowed then
			table.insert(list, { value = t.key, label = t.label, color = "ffffd100" })
		end
	end
	return list
end

local function OpOptions(t)
	local list = {}
	for _, op in ipairs(t.ops) do
		table.insert(list, { value = op, label = op })
	end
	return list
end

-- Draws one rule's condition tree; returns the new y.
local function DrawConditions(rule, x0, y, width)
	local function visit(node, parent, depth, rails)
		local x = x0 + depth * INDENT
		local rowTop = y
		local function drawRails(height)
			for i, color in ipairs(rails) do
				Rail(x0 + (i - 1) * INDENT + 8, rowTop, rowTop - height, color)
			end
		end

		if node.kind == "empty" then
			drawRails(ROW_H)
			local opts = TypeOptions(nil, parent == nil)
			Dropdown(x, y - 2, 220, opts, nil, function(key)
				Rules.Replace(rule, node, Rules.Condition(key))
			end, "Choose a condition...")
			if parent then
				Close(x + 226, y - 3, function()
					Rules.Replace(rule, node, nil)
					Changed()
				end, "Remove")
			end
			y = y - ROW_H

		elseif node.kind == "cond" then
			drawRails(ROW_H)
			local t = ns.ConditionTypeByKey[node.type]
			local cx = x
			Dropdown(cx, y - 2, 150, TypeOptions(node.type, parent == nil), node.type, function(key)
				Rules.Replace(rule, node, Rules.Condition(key))
			end)
			cx = cx + 156
			if t and t.noValue then
				-- Always: nothing to compare and nothing to combine it with.
				Close(cx + 2, y - 3, function()
					Rules.Replace(rule, node, nil)
					Changed()
				end, "Remove condition")
				-- The explanation goes on its own line under the dropdown.
				local note = Text(x + 4, y - ROW_H + 2,
					"Keeps these settings in place. If one is changed, you're asked to change it back.",
					"GameFontDisableSmall")
				y = y - ROW_H - note:GetStringHeight() - 2
				return
			end
			Dropdown(cx, y - 2, 96, OpOptions(t), node.op, function(op)
				node.op = op
			end)
			cx = cx + 102
			local valueText
			if node.value ~= nil and not ns.GetOption(node.type, node.value) then
				valueText = "|cffff4040" .. tostring(node.value) .. "|r"
			end
			Dropdown(cx, y - 2, 170, t.options(), node.value, function(value)
				node.value = value
			end, valueText)
			cx = cx + 176

			-- Groups nest two levels deep at most: the top group may hold groups,
			-- but its child groups may not. Inside a group the + AND / + OR button
			-- always starts a new subgroup, so child groups get none.
			local canNest = Rules.CanNestAt(depth)
			local showAnd = canNest and (not parent or parent.logic == "OR")
			local showOr = canNest and (not parent or parent.logic == "AND")
			if showAnd then
				Button(cx, y - 4, "+ AND", 58, function()
					Rules.Extend(rule, node, "AND")
					Changed()
				end, 20)
				cx = cx + 60
			end
			if showOr then
				Button(cx, y - 4, "+ OR", 52, function()
					Rules.Extend(rule, node, "OR")
					Changed()
				end, 20)
				cx = cx + 54
			end
			Close(cx + 2, y - 3, function()
				Rules.Replace(rule, node, nil)
				Changed()
			end, "Remove condition")
			y = y - ROW_H

		else -- group
			drawRails(ROW_H)
			local color = ColorFor(depth)
			Rail(x + 2, y - 2, y - ROW_H + 2, color):SetWidth(3)
			Dropdown(x + 10, y - 2, 210, {
				{ value = "AND", label = "All of the following (AND)" },
				{ value = "OR", label = "Any of the following (OR)" },
			}, node.logic, function(logic)
				node.logic = logic
			end)
			Close(x + 226, y - 3, function()
				Rules.Replace(rule, node, nil)
				Changed()
			end, "Remove group")
			y = y - ROW_H

			local childRails = {}
			for i, c in ipairs(rails) do childRails[i] = c end
			table.insert(childRails, color)

			for i, child in ipairs(node.children) do
				if i > 1 then
					rowTop = y
					for k, c in ipairs(childRails) do
						Rail(x0 + (k - 1) * INDENT + 8, rowTop, rowTop - JOIN_H, c)
					end
					local join = Text(x + INDENT + 2, y - 3, node.logic, "GameFontNormalSmall")
					join:SetTextColor(color[1], color[2], color[3])
					y = y - JOIN_H
				end
				visit(child, node, depth + 1, childRails)
			end

			rowTop = y
			for k, c in ipairs(childRails) do
				Rail(x0 + (k - 1) * INDENT + 8, rowTop, rowTop - ROW_H, c)
			end
			local add = Button(x + INDENT, y - 4, "+ " .. node.logic, 64, function()
				table.insert(node.children, Rules.Empty())
				Changed()
			end, 20)
			add.asmTooltip = { "Add a condition to this group" }
			y = y - ROW_H
		end
	end
	visit(rule.root, nil, 0, {})
	return y
end

-- ---------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------
-- Steps of a pre-built action can't run other actions; rules can.
local STEP_KINDS = {
	{ value = "editmode", label = "Switch Edit Mode Layout", color = "ffffd100" },
	{ value = "addon", label = "Switch Addon Profile", color = "ffffd100" },
	{ value = "enableaddon", label = "Enable Addon", color = "ffffd100" },
	{ value = "disableaddon", label = "Disable Addon", color = "ffffd100" },
}
local RULE_KINDS = {}
for _, k in ipairs(STEP_KINDS) do
	table.insert(RULE_KINDS, k)
end
table.insert(RULE_KINDS, { value = "runaction", label = "Run Action", color = "ffffd100" })

-- Character rules can also equip one of the character's Equipment Manager
-- sets (account rules and actions are shared, and sets belong to one
-- character).
local function CharacterRuleKinds()
	local kinds = {}
	for _, k in ipairs(RULE_KINDS) do
		table.insert(kinds, k)
	end
	if ns.EquipSets:IsAvailable() then
		table.insert(kinds, { value = "equipset", label = "Equip Set", color = "ffffd100" })
	end
	-- Worked out each time: in Forever Swap Specialization depends on dual
	-- specialization being unlocked, which can change while playing.
	if ns.SpecSwap:CanOffer() then
		table.insert(kinds, { value = "swapspec", label = "Swap Specialization", color = "ffffd100" })
	end
	if ns.Talents:CanOffer() then
		table.insert(kinds, { value = "talentbuild", label = "Set Talent Build", color = "ffffd100" })
	end
	return kinds
end

-- A dropdown of every talent build of every spec, as "Spec: Build", from
-- Furied Loadout Manager when it's installed (loadouts and their variations),
-- else Blizzard's loadouts.
-- current: a Set Talent Build action (or nil); onPick(build) gets the chosen
-- { spec, build } or nil for "None" (only offered when allowNone).
-- onlySpec: list just that spec's builds (without the "Spec: " prefix).
TalentBuildPicker = function(x, y, width, current, onPick, allowNone, onlySpec)
	local options, found = {}, nil
	if allowNone then
		table.insert(options, { value = "none", label = "|cff808080None|r" })
	end
	local wanted = current and ns.Talents.KeyFor(current) and (tostring(current.specID) .. ":" .. ns.Talents.KeyFor(current))
	for _, spec in ipairs(ns.Talents:GetSpecs()) do
		if not onlySpec or spec.id == onlySpec then
			local icon = spec.icon and ("|T" .. spec.icon .. ":16:16|t") or nil
			for _, build in ipairs(ns.Talents:GetBuilds(spec.id)) do
				local key = tostring(spec.id) .. ":" .. tostring(build.id)
				table.insert(options, {
					value = key, label = onlySpec and build.displayName or (spec.name .. ": " .. build.displayName),
					icon = not onlySpec and icon or nil,
					spec = spec, build = build,
				})
				if key == wanted then
					found = key
				end
			end
		end
	end
	if allowNone and not wanted then
		found = "none"
	end
	local defaultText = #options > 0 and "Choose a build..." or "No talent builds"
	if wanted and not found then
		-- Gone: the warning or problem line says what happens.
		defaultText = "|cffff8000" .. (current.name or "Missing build") .. "|r"
	end
	return SearchDropdown(x, y, width, options, found, function(key)
		for _, opt in ipairs(options) do
			if opt.value == key then
				onPick(opt.build and opt or nil)
			end
		end
	end, defaultText)
end

local function NewAction(kind, old)
	-- Switching between Enable and Disable keeps the chosen addon.
	if Rules.IsAddOnStateAction({ kind = kind }) and old and Rules.IsAddOnStateAction(old) then
		return { kind = kind, addon = old.addon, addonTitle = old.addonTitle }
	end
	return { kind = kind }
end

-- Draws a list of actions: a rule's Then block, or a pre-built action's steps.
local function DrawActions(list, x, y, kinds, emptyMessage)
	for j, action in ipairs(list) do
		local num = Text(x, y - 7, j .. ".", "GameFontNormal")
		num:SetWidth(18)
		local cx = x + 20
		Dropdown(cx, y - 2, 180, kinds, action.kind, function(kind)
			if kind ~= action.kind then
				list[j] = NewAction(kind, action)
			end
		end)
		cx = cx + 186

		if action.kind == "addon" then
			local options, found = {}, false
			for _, e in ipairs(ns.AceDB:GetDatabases()) do
				table.insert(options, { value = e.key, label = e.title, entry = e })
				if (action.sv and e.sv == action.sv) or (not action.sv and e.addon == action.addon) then
					found = e.key
				end
			end
			local missingText
			if not found and (action.addon or action.sv) then
				missingText = "|cffff4040" .. (action.addonTitle or action.addon or action.sv) .. "|r"
			end
			Dropdown(cx, y - 2, 160, options, found, function(key)
				for _, opt in ipairs(options) do
					if opt.value == key then
						action.addon = opt.entry.addon
						action.sv = opt.entry.sv
						action.addonTitle = opt.entry.title
						action.profile = nil
					end
				end
			end, missingText or "Choose an addon...")
			cx = cx + 166
		end

		if action.kind == "runaction" then
			-- Run Action: pick one of the actions from the Actions tab.
			local options, found = {}, nil
			for _, p in ipairs(DraftActions()) do
				table.insert(options, { value = p.id, label = Rules.PrebuiltName(p) })
				if p.id == action.actionId then
					found = p.id
				end
			end
			local defaultText = #options > 0 and "Choose an action..." or "No actions yet (see Actions tab)"
			if action.actionId and not found then
				defaultText = "|cffff4040Deleted action|r"
			end
			Dropdown(cx, y - 2, 200, options, found, function(id)
				action.actionId = id
			end, defaultText)
			cx = cx + 206
		elseif action.kind == "swapspec" then
			-- Retail: one of the class's specs. Forever: Primary / Secondary.
			Dropdown(cx, y - 2, 200, ns.SpecSwap:GetOptions(), ns.SpecSwap:Choice(action), function(value)
				ns.SpecSwap:SetChoice(action, value)
			end, "Choose a specialization")
			cx = cx + 206
		elseif action.kind == "talentbuild" then
			TalentBuildPicker(cx, y - 2, 260, action, function(build)
				ns.Talents.Fill(action, build)
			end)
			cx = cx + 266
		elseif action.kind == "equipset" then
			-- Equip Set: one of this character's sets, shown with its icon.
			-- The set's ID is stored, so renaming the set doesn't break the rule.
			local options, found = {}, nil
			local current = ns.EquipSets:Find(action)
			for _, set in ipairs(ns.EquipSets:GetSets()) do
				table.insert(options, { value = set.id, label = set.name, icon = set.icon })
				if current and current.id == set.id then
					found = set.id
				end
			end
			local defaultText = #options > 0 and "Choose a set..." or "No equipment sets"
			if (action.setID or action.setName) and not found then
				defaultText = "|cffff4040" .. (action.setName or "Deleted set") .. "|r"
			end
			Dropdown(cx, y - 2, 200, options, found, function(id)
				for _, opt in ipairs(options) do
					if opt.value == id then
						action.setID = id
						action.setName = opt.label
					end
				end
			end, defaultText)
			cx = cx + 206
		elseif Rules.IsAddOnStateAction(action) then
			-- Enable / Disable: just the addon, no "to" value.
			local options, found = {}, nil
			for _, a in ipairs(ns.AddOnState:GetAddOns()) do
				table.insert(options, { value = a.name, label = a.title, search = a.name, icon = a.icon })
				if a.name == action.addon then
					found = a.name
				end
			end
			local missingText
			if action.addon and not found then
				missingText = "|cffff4040" .. (action.addonTitle or action.addon) .. "|r"
			end
			SearchDropdown(cx, y - 2, 200, options, found, function(name)
				action.addon = name
				action.addonTitle = ns.AddOnState:Title(name)
			end, missingText or "Choose an addon...")
			cx = cx + 206
		else
			Text(cx, y - 7, "to", "GameFontHighlightSmall")
			cx = cx + 20

			local valueOptions, selected, current = {}, nil, nil
			if action.kind == "editmode" then
				for _, l in ipairs(ns.EditMode:GetLayouts()) do
					table.insert(valueOptions, { value = l.name, label = l.name })
				end
				current = action.layout
			else
				local entry = ns.AceDB:FindDatabase(action)
				for _, p in ipairs(ns.AceDB:GetProfiles(entry)) do
					table.insert(valueOptions, { value = p, label = p })
				end
				current = action.profile
			end
			for _, opt in ipairs(valueOptions) do
				if opt.value == current then
					selected = current
				end
			end
			local valueDefault = current and not selected and ("|cffff4040" .. current .. "|r") or "Select..."
			Dropdown(cx, y - 2, 150, valueOptions, selected, function(value)
				if action.kind == "editmode" then
					action.layout = value
				else
					action.profile = value
				end
			end, valueDefault)
			cx = cx + 156
		end

		Close(cx, y - 3, function()
			table.remove(list, j)
			Changed()
		end, "Remove action")
		y = y - ROW_H

		local problem = Rules.ActionProblem(action, DraftActions())
		if problem and (action.addon or action.sv or action.layout or action.profile or action.actionId
			or action.setID or action.setName or action.loadoutID or action.kind == "swapspec") then
			local warn = Text(x + 20, y + 2, "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14|t " .. problem, "GameFontRedSmall", 520)
			warn:SetWordWrap(true)
			y = y - math.max(16, warn:GetStringHeight() + 4)
		elseif not problem then
			-- Still works, but not as picked (a missing build's fallback).
			local note = Rules.ActionWarning(action)
			if note then
				local warn = Text(x + 20, y + 2, "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14|t |cffff8000" .. note .. "|r", "GameFontNormalSmall", 520)
				warn:SetWordWrap(true)
				y = y - math.max(16, warn:GetStringHeight() + 4)
			end
		end
	end
	if #list == 0 then
		Text(x, y - 4, emptyMessage, "GameFontDisableSmall")
		y = y - 20
	end
	Button(x, y - 4, "Add Action", 110, function()
		table.insert(list, NewAction("editmode"))
		Changed()
	end)
	return y - 32
end

-- ---------------------------------------------------------------------------
-- Rules
-- ---------------------------------------------------------------------------
StaticPopupDialogs.AUTOSETTINGSMANAGER_DELETE_RULE = {
	text = "Delete %s?",
	button1 = DELETE or "Delete",
	button2 = CANCEL or "Cancel",
	OnAccept = function(_, data)
		local rules = data.list
		for i, r in ipairs(rules) do
			if r == data.rule then
				table.remove(rules, i)
				break
			end
		end
		Changed()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = true,
	preferredIndex = 3,
}

-- rules: the list the rule is in (account or character); status: its entry
-- from Rules.EvaluateAll over both lists; label: its full name for dialogs.
local function DrawRule(rules, index, status, label, y, width)
	local rule = rules[index]
	status = status or { state = "incomplete" }
	local cardTop = y
	local stateInfo = STATUS_TEXT[status.state]

	-- Header
	local ruleTitle = Text(PAD, y - 10, "Rule " .. index, "GameFontNormalLarge")
	local statusText = Text(PAD + ruleTitle:GetStringWidth() + 12, y - 12, "|c" .. stateInfo[2] .. stateInfo[1] .. "|r", "GameFontHighlight")
	local right = width - PAD
	Close(right - 24, y - 5, function()
		StaticPopup_Show("AUTOSETTINGSMANAGER_DELETE_RULE", label, nil, { list = rules, rule = rule })
	end, "Delete rule")
	Arrow(downPool, right - 50, y - 5, index < #rules, function()
		rules[index], rules[index + 1] = rules[index + 1], rules[index]
		Changed()
	end)
	Arrow(upPool, right - 74, y - 5, index > 1, function()
		rules[index], rules[index - 1] = rules[index - 1], rules[index]
		Changed()
	end)
	local run = Button(right - 180, y - 6, "Run Now", 100, function()
		ns:RunRule(rule, DraftActions())
		C_Timer.After(0.2, Refresh)
	end)
	run.asmTooltip = { "Run Now", "Apply this rule's actions now, without checking its conditions." }
	run:SetEnabled(#rule.actions > 0)
	y = y - 34

	-- Bypass Confirmation: apply this rule's changes without the dialog.
	-- (Stored only when ticked, so unticking counts as no change.)
	Checkbox(PAD - 4, y - 4, "Bypass Confirmation", rule.bypassConfirm, function(checked)
		rule.bypassConfirm = checked or nil
		Changed()   -- redraw, so the note below appears or goes away
	end, { "Bypass Confirmation", "Apply this rule's changes as soon as it matches, without asking first. "
		.. "Switching specialization still asks (the game needs a click for it), and a reload is always asked for." })
	y = y - 30
	-- Say so when one of this rule's actions will still ask anyway.
	if rule.bypassConfirm then
		for _, action in ipairs(rule.actions) do
			if not Rules.CanBypass(action) then
				local note = Text(PAD + 24, y + 2, "Switching specialization will still ask for confirmation.",
					"GameFontDisableSmall", width - PAD * 2 - 24)
				note:SetWordWrap(true)
				y = y - note:GetStringHeight() - 4
				break
			end
		end
	end

	if simplified[rule.id] then
		local note = Text(PAD, y - 4, "Simplified on save. The rule works exactly as before.", "GameFontNormalSmall", width - PAD * 2)
		note:SetWordWrap(true)
		y = y - note:GetStringHeight() - 6
	end

	if status.state == "skip" and status.reason then
		local reason = Text(PAD, y - 4, status.reason, "GameFontDisableSmall", width - PAD * 2)
		reason:SetWordWrap(true)
		y = y - reason:GetStringHeight() - 6
	end

	-- If
	y = y - 8
	Text(PAD, y - 6, "If", "GameFontNormalLarge")
	y = DrawConditions(rule, PAD + LABEL_W, y, width)

	-- Then
	y = y - 6
	HLine(PAD, y, width - PAD * 2)
	y = y - 8
	Text(PAD, y - 4, "Then", "GameFontNormalLarge")
	y = y - 28
	local kinds = currentTab == TAB_CHARACTER and CharacterRuleKinds() or RULE_KINDS
	y = DrawActions(rule.actions, PAD + LABEL_W, y, kinds, "No actions yet. This rule won't change anything when it matches.")

	local height = cardTop - y
	local bg = Acquire(bgPool)
	bg:SetColorTexture(0, 0, 0, CARD_ALPHA)
	bg:SetPoint("TOPLEFT", content, "TOPLEFT", 0, cardTop)
	bg:SetSize(width, height)
	local header = Acquire(headerBgPool)
	header:SetColorTexture(1, 1, 1, 0.06)
	header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, cardTop)
	header:SetSize(width, 34)
	local edgeColor = status.state == "match" and { 0.12, 1, 0 } or { 0.35, 0.35, 0.35 }
	if simplified[rule.id] then
		edgeColor = { 1, 0.82, 0 }
	end
	Rail(0, cardTop, y, edgeColor)
	return y - CARD_GAP
end

-- ---------------------------------------------------------------------------
-- Pre-built actions (Actions tab)
-- ---------------------------------------------------------------------------
StaticPopupDialogs.AUTOSETTINGSMANAGER_DELETE_ACTION = {
	text = "Delete the action \"%s\"?%s",
	button1 = DELETE or "Delete",
	button2 = CANCEL or "Cancel",
	OnAccept = function(_, prebuilt)
		local actions = DraftActions()
		for i, p in ipairs(actions) do
			if p == prebuilt then
				table.remove(actions, i)
				break
			end
		end
		Changed()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = true,
	preferredIndex = 3,
}

-- Rules that run this action: account rules and this character's rules.
-- (Other characters' rules aren't loaded, so they can't be counted.)
local function UsageCount(prebuilt)
	local count = 0
	for _, tab in ipairs({ TAB_ACCOUNT, TAB_CHARACTER }) do
		for _, rule in ipairs(Draft(tab)) do
			for _, action in ipairs(rule.actions) do
				if action.kind == "runaction" and action.actionId == prebuilt.id then
					count = count + 1
					break
				end
			end
		end
	end
	return count
end

local function DrawPrebuilt(prebuilt, y, width)
	local cardTop = y
	local right = width - PAD

	-- Header: name field, usage, delete.
	Text(PAD, y - 11, "Name", "GameFontNormalLarge")
	local box = Acquire(editPool)
	box:SetSize(260, 20)
	Place(box, PAD + 58, y - 7)
	box:SetText(prebuilt.name or "")
	box:SetCursorPosition(0)
	box:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			prebuilt.name = self:GetText()
			MarkDirty()
		end
	end)
	local used = UsageCount(prebuilt)
	Text(PAD + 58 + 272, y - 12, used == 0 and "Not used by any rule"
		or ("Used by " .. used .. (used == 1 and " rule" or " rules")), "GameFontDisableSmall")
	Close(right - 24, y - 5, function()
		StaticPopup_Show("AUTOSETTINGSMANAGER_DELETE_ACTION", Rules.PrebuiltName(prebuilt),
			used > 0 and "\nRules that run it will be flagged." or "", prebuilt)
	end, "Delete action")
	local run = Button(right - 130, y - 6, "Run Now", 100, function()
		-- Same as a rule's Run Now: uses the steps as shown, saved or not.
		ns:RunRule({ actions = prebuilt.steps }, DraftActions())
		C_Timer.After(0.2, Refresh)
	end)
	run.asmTooltip = { "Run Now", "Apply this action's steps now." }
	run:SetEnabled(#prebuilt.steps > 0)
	y = y - 34 - 10

	-- Steps: like a rule's Then block, without Run Action.
	y = DrawActions(prebuilt.steps, PAD, y, STEP_KINDS, "No actions yet. Running this won't change anything.")

	local height = cardTop - y
	local bg = Acquire(bgPool)
	bg:SetColorTexture(0, 0, 0, CARD_ALPHA)
	bg:SetPoint("TOPLEFT", content, "TOPLEFT", 0, cardTop)
	bg:SetSize(width, height)
	local header = Acquire(headerBgPool)
	header:SetColorTexture(1, 1, 1, 0.06)
	header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, cardTop)
	header:SetSize(width, 34)
	Rail(0, cardTop, y, { 0.35, 0.35, 0.35 })
	return y - CARD_GAP
end

-- ---------------------------------------------------------------------------
-- Encounter Talents tab
-- ---------------------------------------------------------------------------
local ENTRY_H = 58

-- A thin border around an entry.
local function Border(x, y, w, h)
	local color = { 0.55, 0.55, 0.6, 0.7 }
	for _, edge in ipairs({ { x, y, w, 1 }, { x, y - h + 1, w, 1 }, { x, y, 1, h }, { x + w - 1, y, 1, h } }) do
		local t = Acquire(linePool)
		t:SetColorTexture(color[1], color[2], color[3], color[4])
		t:SetPoint("TOPLEFT", content, "TOPLEFT", edge[1], edge[2])
		t:SetSize(edge[3], edge[4])
	end
end

local function SectionHeader(text, y, width)
	Text(6, y, text, "GameFontNormalLarge")
	HLine(6, y - 24, width - 12)
	return y - 34
end

-- The spec shown on the Encounter Talents tab (nil: the current spec).
local encounterSpec

-- The draft's picks for one spec and kind ("dungeons" / "bosses"). Tables
-- are only created when something is picked, and removed again when emptied,
-- so clearing every pick counts as no change.
local function EncounterList(specID, kind, create)
	local bySpec = DraftEncounter().bySpec
	local spec = bySpec[specID]
	if not spec and create then
		spec = { dungeons = {}, bosses = {} }
		bySpec[specID] = spec
	end
	return spec and spec[kind]
end

local function SetEncounterPick(specID, kind, id, pick)
	if pick then
		local list = EncounterList(specID, kind, true)
		list[id] = list[id] or {}
		ns.Talents.Fill(list[id], pick)
		return
	end
	local list = EncounterList(specID, kind)
	if list then
		list[id] = nil
		local spec = DraftEncounter().bySpec[specID]
		if not next(spec.dungeons) and not next(spec.bosses) then
			DraftEncounter().bySpec[specID] = nil
		end
	end
end

-- One dungeon or boss: icon on the left; name over a talent build dropdown.
-- kind: "dungeons" or "bosses"; id: its key there.
local function DrawEncounterEntry(specID, kind, id, name, icon, iconW, iconH, y, width, detail)
	local w = math.min(width - 12, 560)
	local list = EncounterList(specID, kind)
	local entry = list and list[id]
	local note
	if entry then
		note = Rules.ActionProblem(entry)
		note = note and ("|cffff4040" .. note .. "|r")
		local warning = not note and Rules.ActionWarning(entry)
		note = note or (warning and ("|cffff8000" .. warning .. "|r"))
	end
	local h = ENTRY_H
	local noteText
	if note then
		noteText = Text(14 + iconW + 10, y - ENTRY_H + 6, note, "GameFontNormalSmall", w - iconW - 34)
		noteText:SetWordWrap(true)
		h = h + noteText:GetStringHeight() + 4
	end

	local bg = Acquire(bgPool)
	bg:SetColorTexture(0, 0, 0, CARD_ALPHA)
	bg:SetPoint("TOPLEFT", content, "TOPLEFT", 6, y)
	bg:SetSize(w, h)
	Border(6, y, w, h)

	local tex = Acquire(iconPool)
	tex:SetTexture(icon or [[Interface\ICONS\INV_Misc_QuestionMark]])
	tex:SetTexCoord(0, 1, 0, 1)
	tex:SetSize(iconW, iconH)
	tex:SetPoint("TOPLEFT", content, "TOPLEFT", 14, y - (ENTRY_H - iconH) / 2)

	local left = 14 + iconW + 10
	local title = Text(left, y - 8, name, "GameFontHighlight")
	if detail then
		Text(left + title:GetStringWidth() + 10, y - 10, detail, "GameFontDisableSmall")
	end
	TalentBuildPicker(left - 4, y - 24, 300, entry, function(pick)
		SetEncounterPick(specID, kind, id, pick)
	end, true, specID)
	return y - h - 6
end

local function DrawEncounterTab(width)
	local y = -4

	-- Specialization: each spec has its own picks. Defaults to the current
	-- one. The picker itself is above the list (encounterSpecDropdown).
	local specs, options = ns.Talents:GetSpecs(), {}
	local valid = false
	for _, spec in ipairs(specs) do
		table.insert(options, { value = spec.id, label = spec.name, icon = spec.icon and ("|T" .. spec.icon .. ":16:16|t") })
		valid = valid or spec.id == encounterSpec
	end
	if not valid then
		encounterSpec = ns.Talents.CurrentSpecID() or (specs[1] and specs[1].id)
	end
	local specID = encounterSpec
	ShowText(encounterSpecDropdown, options, specID, "Choose a specialization")
	encounterSpecDropdown:SetupMenu(function(_, root)
		for _, opt in ipairs(options) do
			root:CreateRadio((opt.icon and (opt.icon .. " ") or "") .. opt.label, function(value) return value == encounterSpec end, function(value)
				encounterSpec = value
				QueueRefresh()
			end, opt.value)
		end
	end)

	y = SectionHeader("Mythic+", y, width)
	local dungeons = ns.Encounters:GetDungeons()
	if #dungeons == 0 then
		Text(10, y, "No Mythic+ dungeons are in rotation right now.", "GameFontDisable")
		y = y - 24
	end
	for _, d in ipairs(dungeons) do
		y = DrawEncounterEntry(specID, "dungeons", d.id, d.name, d.icon, 42, 42, y, width)
	end

	y = SectionHeader("Raid", y - 10, width)
	local raids = ns.Encounters:GetRaids()
	local any = false
	for _, raid in ipairs(raids) do
		if #raid.bosses > 0 then
			any = true
			if #raids > 1 then
				Text(8, y, raid.name, "GameFontNormal")
				y = y - 20
			end
			for _, boss in ipairs(raid.bosses) do
				-- Boss portraits are twice as wide as they are tall.
				-- Where the boss is recognised: its area, learned on the first pull.
				local area = ns.Encounters:AreaForBoss(raid.mapID, boss.id)
				local detail = area and ("Area: " .. area) or "Area learned when you first pull this boss"
				y = DrawEncounterEntry(specID, "bosses", boss.id, boss.name, boss.icon, 76, 38, y, width, detail)
			end
		end
	end
	if not any then
		Text(10, y, "No raid bosses found for the current season.", "GameFontDisable")
		y = y - 24
	end
	content:SetHeight(-y + 8)
end

function Refresh()
	refreshQueued = false
	if not panel:IsVisible() or not ns.db then
		return
	end
	for _, pool in ipairs(allPools) do
		ReleaseAll(pool)
	end
	local width = math.max(scroll:GetWidth(), 300)
	content:SetWidth(width)

	local onRules = IsRulesTab(currentTab)
	local info = TAB_TEXT[currentTab].info
	if currentTab == TAB_CHARACTER then
		info = "These rules apply only to " .. (UnitName("player") or "this character") .. "."
	end
	tabInfo:SetText(info)
	emptyText:SetText(TAB_TEXT[currentTab].empty)
	newRuleButton:SetShown(onRules)
	newActionButton:SetShown(currentTab == TAB_ACTIONS)
	encounterSpecDropdown:SetShown(currentTab == TAB_ENCOUNTER)
	encounterSpecLabel:SetShown(currentTab == TAB_ENCOUNTER)
	-- Leave room on the right for the Encounter Talents spec picker.
	tabInfo:SetPoint("RIGHT", body, "RIGHT", currentTab == TAB_ENCOUNTER and -310 or -150, 0)

	if currentTab == TAB_ENCOUNTER then
		emptyText:Hide()
		DrawEncounterTab(width)
		return
	end

	if not onRules then
		local actions = DraftActions()
		emptyText:SetShown(#actions == 0)
		local y = -4
		for _, prebuilt in ipairs(actions) do
			y = DrawPrebuilt(prebuilt, y, width)
		end
		content:SetHeight(#actions == 0 and scroll:GetHeight() or (-y + 8))
		return
	end

	local rules = Draft()
	emptyText:SetShown(#rules == 0)
	if #rules == 0 then
		content:SetHeight(scroll:GetHeight())
		return
	end

	-- Statuses show how the rules on screen (saved or not) would match the
	-- current character; that's display only and runs nothing. Both lists
	-- are checked together, in the order they run, so a character rule can be
	-- skipped because of an account rule.
	local all, labels = ns.CombineRules(Draft(TAB_ACCOUNT), Draft(TAB_CHARACTER))
	local statuses = Rules.EvaluateAll(all, ns.GetContext(), labels)
	local offset = currentTab == TAB_CHARACTER and #Draft(TAB_ACCOUNT) or 0
	local y = -4
	for i in ipairs(rules) do
		y = DrawRule(rules, i, statuses[offset + i], labels[offset + i], y, width)
	end
	content:SetHeight(-y + 8)
end
ns.RefreshUI = Refresh

local function Save()
	wipe(simplified)
	for _, tab in ipairs({ TAB_ACCOUNT, TAB_CHARACTER }) do
		for _, rule in ipairs(Draft(tab)) do
			local n = Rules.Simplify(rule)
			if n > 0 then
				simplified[rule.id] = n
			end
		end
	end
	ns:SaveAll(ns.DeepCopy(Draft(TAB_ACCOUNT)), ns.DeepCopy(Draft(TAB_CHARACTER)), ns.DeepCopy(DraftActions()),
		ns.DeepCopy(DraftEncounter()))
	for tab in pairs(dirtyTabs) do
		dirtyTabs[tab] = false
	end
	lastSaveMessage = "|cff1eff00Saved.|r"
	UpdateSaveState()
	Refresh()
end

local function Discard()
	draft = nil
	for tab in pairs(dirtyTabs) do
		dirtyTabs[tab] = false
	end
	lastSaveMessage = nil
	wipe(simplified)
	UpdateSaveState()
end

saveButton:SetScript("OnClick", Save)

-- Adds a card and shows it in the same frame: the page is rebuilt right away
-- (not on the next frame, as other edits are) and the list is moved to the
-- end before anything is drawn, so it doesn't flash the old position first.
-- The scroll range is worked out from the new content height because the
-- frame's own range only updates on the next layout pass.
local function AddAndScrollToEnd(list, item)
	table.insert(list, item)
	MarkDirty()
	Refresh()
	local range = math.max(0, content:GetHeight() - scroll:GetHeight())
	local bar = scroll.ScrollBar
	if bar and bar.SetMinMaxValues then
		bar:SetMinMaxValues(0, range)
		bar:SetValue(range)
	end
	scroll:SetVerticalScroll(range)
	C_Timer.After(0, function()
		scroll:SetVerticalScroll(scroll:GetVerticalScrollRange())
	end)
end

newRuleButton:SetScript("OnClick", function()
	AddAndScrollToEnd(Draft(), Rules.NewRule())
end)

newActionButton:SetScript("OnClick", function()
	AddAndScrollToEnd(DraftActions(), Rules.NewPrebuilt())
end)

local tabGroup = CreateRadioButtonGroup()
tabGroup:AddButtons(tabs)
tabGroup:SelectAtIndex(TAB_ACCOUNT)
tabGroup:RegisterCallback(ButtonGroupBaseMixin.Event.Selected, function(_, _, index)
	if index and index ~= currentTab then
		currentTab = index
		scroll:SetVerticalScroll(0)
		Refresh()
	end
end, panel)

panel:SetScript("OnShow", function()
	encounterSpec = nil   -- the Encounter Talents tab starts on the current spec
	if not IsDirty() then
		draft = nil   -- start from the saved rules and actions
		lastSaveMessage = nil
		wipe(simplified)
	end
	UpdateSaveState()
	Refresh()
end)

-- Shown when Settings closes with unsaved rule edits. Each button has its own
-- handler (selectCallbackByIndex). Escape closes the dialog and discards, the
-- same as the Discard button.
StaticPopupDialogs.AUTOSETTINGSMANAGER_UNSAVED = {
	text = "You have unsaved changes in " .. ns.TITLE .. ".",
	button1 = SAVE or "Save",
	button2 = "Discard",
	button3 = "Keep Editing",
	selectCallbackByIndex = true,
	OnButton1 = function()
		Save()
	end,
	OnButton2 = function()
		Discard()
	end,
	OnButton3 = function()
		-- Back to the rules page; the unsaved draft is still there.
		ns:OpenSettings()
	end,
	OnEscape = function()
		Discard()
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = true,
	preferredIndex = 3,
}
scroll:HookScript("OnSizeChanged", function()
	if panel:IsVisible() then
		QueueRefresh()
	end
end)

local function RefreshIfShown()
	if panel:IsVisible() then
		QueueRefresh()
	end
end
ns:RegisterCallback("ProvidersChanged", RefreshIfShown)
ns:RegisterCallback("StatusChanged", RefreshIfShown)
ns:RegisterCallback("StateChanged", RefreshIfShown)

-- ---------------------------------------------------------------------------
-- Registration in the game's Settings window (Options > AddOns)
-- ---------------------------------------------------------------------------
ns:RegisterCallback("DatabaseReady", function()
	if not Settings or not Settings.RegisterCanvasLayoutCategory then
		return
	end
	local category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
	Settings.RegisterAddOnCategory(category)
	ns.category = category
	if SettingsPanel then
		-- Closing Settings hides the panel and then reopens the game menu,
		-- which first dismisses any open popup as if Escape were pressed
		-- (our Escape means Discard). Show the prompt on the next frame,
		-- after that has happened.
		SettingsPanel:HookScript("OnHide", function()
			if not IsDirty() then
				return
			end
			C_Timer.After(0, function()
				if IsDirty() and not SettingsPanel:IsShown() then
					StaticPopup_Show("AUTOSETTINGSMANAGER_UNSAVED")
				end
			end)
		end)
	end
end)

function ns:OpenSettings()
	if ns.category then
		Settings.OpenToCategory(ns.category:GetID())
	end
end
