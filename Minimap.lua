local _, ns = ...

-- ---------------------------------------------------------------------------
-- Minimap button: a shortcut to the addon's settings page.
--
-- When another addon has loaded LibDataBroker and LibDBIcon, the button is
-- registered through them so minimap button bars and bins pick it up.
-- Otherwise the addon draws a standard minimap button itself. Both use the
-- same saved position (db.minimap.minimapPos, in degrees) and hide flag.
-- ---------------------------------------------------------------------------

local ICON = "Interface\\Icons\\INV_Misc_Gear_01"
local DEFAULT_ANGLE = 225

local function MinimapDB()
	ns.db.minimap = ns.db.minimap or {}
	local m = ns.db.minimap
	if m.minimapPos == nil then
		m.minimapPos = DEFAULT_ANGLE
	end
	return m
end

local function OnClick()
	if SettingsPanel and SettingsPanel:IsShown() and ns.panel:IsVisible() then
		-- Second click closes Settings again, like the game's own buttons.
		if SettingsPanel.Close then
			SettingsPanel:Close(true)
		else
			HideUIPanel(SettingsPanel)
		end
	else
		ns:OpenSettings()
	end
end

local function FillTooltip(tooltip)
	tooltip:AddLine(ns.TITLE)
	tooltip:AddLine("Click to open the settings.", 1, 1, 1)
	tooltip:AddLine("Drag to move this button.", 0.7, 0.7, 0.7)
end

-- ---------------------------------------------------------------------------
-- Built-in button (used when LibDBIcon isn't available)
-- ---------------------------------------------------------------------------
local button

-- Minimap shapes: which quadrants are round (true) or square (false),
-- in the order bottom-right, bottom-left, top-right, top-left.
local SHAPES = {
	ROUND = { true, true, true, true },
	SQUARE = { false, false, false, false },
	["CORNER-TOPLEFT"] = { false, false, false, true },
	["CORNER-TOPRIGHT"] = { false, false, true, false },
	["CORNER-BOTTOMLEFT"] = { false, true, false, false },
	["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
	["SIDE-LEFT"] = { false, true, false, true },
	["SIDE-RIGHT"] = { true, false, true, false },
	["SIDE-TOP"] = { false, false, true, true },
	["SIDE-BOTTOM"] = { true, true, false, false },
	["TRICORNER-TOPLEFT"] = { false, true, true, true },
	["TRICORNER-TOPRIGHT"] = { true, false, true, true },
	["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
	["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function UpdatePosition()
	local angle = math.rad(MinimapDB().minimapPos)
	local x, y = math.cos(angle), math.sin(angle)
	local quadrant = 1
	if x < 0 then quadrant = quadrant + 1 end
	if y > 0 then quadrant = quadrant + 2 end
	local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
	local round = (SHAPES[shape] or SHAPES.ROUND)[quadrant]
	local w = Minimap:GetWidth() / 2 + 5
	local h = Minimap:GetHeight() / 2 + 5
	if round then
		x, y = x * w, y * h
	else
		local dw = math.sqrt(2 * w * w) - 10
		local dh = math.sqrt(2 * h * h) - 10
		x = math.max(-w, math.min(x * dw, w))
		y = math.max(-h, math.min(y * dh, h))
	end
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function OnDragUpdate()
	local mx, my = Minimap:GetCenter()
	local px, py = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	px, py = px / scale, py / scale
	MinimapDB().minimapPos = math.deg(math.atan2(py - my, px - mx)) % 360
	UpdatePosition()
end

local function CreateButton()
	button = CreateFrame("Button", "AutoSettingsManagerMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("AnyUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetPoint("TOPLEFT", 7, -5)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
	icon:SetPoint("TOPLEFT", 7, -6)
	button.icon = icon

	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")

	button:SetScript("OnClick", OnClick)
	button:SetScript("OnMouseDown", function() icon:SetTexCoord(0, 1, 0, 1) end)
	button:SetScript("OnMouseUp", function() icon:SetTexCoord(0.05, 0.95, 0.05, 0.95) end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		FillTooltip(GameTooltip)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	button:SetScript("OnDragStart", function(self)
		self:LockHighlight()
		GameTooltip:Hide()
		self:SetScript("OnUpdate", OnDragUpdate)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnlockHighlight()
	end)

	UpdatePosition()
end

-- ---------------------------------------------------------------------------
-- Setup and the /asm minimap toggle
-- ---------------------------------------------------------------------------
local dbIcon

local function GetLib(name)
	return LibStub and LibStub(name, true)
end

local function Setup()
	local ldb, icon = GetLib("LibDataBroker-1.1"), GetLib("LibDBIcon-1.0")
	if ldb and icon then
		local object = ldb:NewDataObject(ns.TITLE, {
			type = "launcher",
			text = ns.TITLE,
			icon = ICON,
			OnClick = OnClick,
			OnTooltipShow = FillTooltip,
		})
		if object then
			icon:Register(ns.TITLE, object, MinimapDB())
			dbIcon = icon
			return
		end
	end
	CreateButton()
	button:SetShown(not MinimapDB().hide)
end

ns:On("PLAYER_LOGIN", function()
	if ns.db then
		Setup()
	end
end)

function ns:SetMinimapButtonShown(shown)
	MinimapDB().hide = not shown
	if dbIcon then
		if shown then dbIcon:Show(ns.TITLE) else dbIcon:Hide(ns.TITLE) end
	elseif button then
		button:SetShown(shown)
	end
end

function ns:ToggleMinimapButton()
	local shown = MinimapDB().hide
	ns:SetMinimapButtonShown(shown)
	if shown then
		ns:Print("Minimap button shown.")
	else
		ns:Print("Minimap button hidden. Type /asm minimap to show it again.")
	end
end
