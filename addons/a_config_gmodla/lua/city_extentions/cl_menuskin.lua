--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

local surface = surface
local draw = draw
local Color = Color
local IsValid = IsValid
local clamp = math.Clamp
local ceil = math.ceil

local nyn_gwenCandidates = {
	"vgui/nyn_noir/gwen.png",
	"vgui/gmodla_noir/gwen.png",
	"vgui/gmodlaskin.png",
	"gwenskin/gmoddefault.png",
}

local function nyn_loadMat(path)
	if not isstring(path) or path == "" then return nil end
	local mat = Material(path)
	if not mat or mat:IsError() then return nil end
	return mat
end

local function nyn_resolveGwen()
	for _, path in ipairs(nyn_gwenCandidates) do
		local mat = nyn_loadMat(path)
		if mat then return mat end
	end
	return Material("gwenskin/gmoddefault.png")
end

local nyn_C = {
	bg          = Color(24, 25, 30),
	bg_header   = Color(30, 32, 38),
	bg_inside   = Color(15, 16, 20),
	bg_hover    = Color(38, 40, 48),
	edge_light  = Color(64, 67, 78),
	edge_dark   = Color(7, 8, 10),
	scrollbar   = Color(19, 20, 24),
	slider_well = Color(9, 10, 13),

	accent      = Color(228, 162, 34),
	accent_dim  = Color(132, 86, 22),
	accent_text = Color(242, 184, 68),

	text        = Color(216, 218, 224),
	text_bright = Color(246, 247, 250),
	text_muted  = Color(138, 141, 150),
	text_dead   = Color(78, 80, 88),
	text_shadow = Color(8, 9, 11),

	glyph       = Color(176, 179, 188),
	glyph_dead  = Color(176, 179, 188, 55),
	icon_dim    = Color(255, 255, 255, 105),
}

local SKIN = {}
SKIN.PrintName = "RPOCULUS"
SKIN.Author = "RPOCULUS"
SKIN.DermaVersion = 1
local nyn_gwenMat = nyn_resolveGwen()
SKIN.GwenTexture = nyn_gwenMat

SKIN.bg_color = nyn_C.bg
SKIN.bg_color_sleep = nyn_C.bg_inside
SKIN.bg_color_dark = nyn_C.bg_inside
SKIN.bg_color_bright = nyn_C.text
SKIN.frame_border = nyn_C.edge_dark
SKIN.fontFrame = "DermaDefaultBold"
SKIN.control_color = nyn_C.bg
SKIN.control_color_highlight = nyn_C.bg_hover
SKIN.control_color_active = nyn_C.accent_dim
SKIN.control_color_bright = nyn_C.accent
SKIN.control_color_dark = nyn_C.bg_inside
SKIN.bg_alt1 = nyn_C.bg_inside
SKIN.bg_alt2 = Color(20, 21, 26)
SKIN.listview_hover = nyn_C.bg_hover
SKIN.listview_selected = nyn_C.accent_dim
SKIN.text_bright = nyn_C.text_bright
SKIN.text_normal = nyn_C.text
SKIN.text_dark = nyn_C.text_shadow
SKIN.text_highlight = nyn_C.accent_text
SKIN.texGradientUp = Material("gui/gradient_up")
SKIN.texGradientDown = Material("gui/gradient_down")
SKIN.combobox_selected = nyn_C.accent_dim
SKIN.panel_transback = Color(255, 255, 255, 18)
SKIN.tooltip = nyn_C.bg
SKIN.colPropertySheet = nyn_C.bg
SKIN.colTab = nyn_C.bg
SKIN.colTabInactive = nyn_C.bg_inside
SKIN.colTabShadow = Color(0, 0, 0, 175)
SKIN.colTabText = nyn_C.accent_text
SKIN.colTabTextInactive = nyn_C.text_muted
SKIN.fontTab = "DermaDefault"
SKIN.colCollapsibleCategory = Color(255, 255, 255, 10)
SKIN.colCategoryText = nyn_C.text_bright
SKIN.colCategoryTextInactive = nyn_C.text_muted
SKIN.fontCategoryHeader = "DermaDefaultBold"
SKIN.colNumberWangBG = nyn_C.bg_inside
SKIN.colTextEntryBG = nyn_C.bg_inside
SKIN.colTextEntryBorder = nyn_C.edge_dark
SKIN.colTextEntryText = nyn_C.text
SKIN.colTextEntryTextHighlight = nyn_C.accent_dim
SKIN.colTextEntryTextCursor = nyn_C.accent_text
SKIN.colTextEntryTextPlaceholder = nyn_C.text_muted
SKIN.colNumSliderNotch = Color(0, 0, 0, 120)
SKIN.colMenuBG = nyn_C.bg
SKIN.colMenuBorder = nyn_C.edge_dark
SKIN.colButtonText = nyn_C.text_bright
SKIN.colButtonTextDisabled = nyn_C.text_dead
SKIN.colButtonBorder = nyn_C.edge_dark
SKIN.colButtonBorderHighlight = Color(255, 255, 255, 26)
SKIN.colButtonBorderShadow = Color(0, 0, 0, 130)

local function nyn_flatRect(x, y, w, h, col)
	surface.SetDrawColor(col or nyn_C.bg)
	surface.DrawRect(x, y, w, h)
end

local function nyn_drawArrowGlyph(x, y, w, h, dir, col)
	surface.SetDrawColor(col or nyn_C.glyph)
	local cx = math.floor(x + w * 0.5)
	local cy = math.floor(y + h * 0.5)

	if dir == "Up" then
		for i = 0, 3 do
			surface.DrawRect(cx - i, cy - 2 + i, i * 2 + 1, 1)
		end
	elseif dir == "Down" then
		for i = 0, 3 do
			surface.DrawRect(cx - i, cy + 2 - i, i * 2 + 1, 1)
		end
	elseif dir == "Left" then
		for i = 0, 3 do
			surface.DrawRect(cx - 2 + i, cy - i, 1, i * 2 + 1)
		end
	elseif dir == "Right" then
		for i = 0, 3 do
			surface.DrawRect(cx + 2 - i, cy - i, 1, i * 2 + 1)
		end
	end
end

local function nyn_drawPlusMinusGlyph(x, y, w, h, isPlus, col)
	surface.SetDrawColor(col or nyn_C.glyph)
	local cx = math.floor(x + w * 0.5)
	local cy = math.floor(y + h * 0.5)
	surface.DrawRect(cx - 3, cy, 7, 1)
	if isPlus then
		surface.DrawRect(cx, cy - 3, 1, 7)
	end
end

local function nyn_safeGwenNormal(gx, gy, gw, gh, fallbackFn)
	if nyn_gwenMat and not nyn_gwenMat:IsError() and GWEN and GWEN.CreateTextureNormal then
		return GWEN.CreateTextureNormal(gx, gy, gw, gh, nyn_gwenMat)
	end
	return fallbackFn or nyn_flatRect
end

local function nyn_safeGwenBorder(gx, gy, gw, gh, l, t, r, b, fallbackFn)
	if nyn_gwenMat and not nyn_gwenMat:IsError() and GWEN and GWEN.CreateTextureBorder then
		return GWEN.CreateTextureBorder(gx, gy, gw, gh, l, t, r, b, nyn_gwenMat)
	end
	return fallbackFn or nyn_flatRect
end

local function nyn_safeGwenCentered(gx, gy, gw, gh, fallbackFn)
	if nyn_gwenMat and not nyn_gwenMat:IsError() and GWEN and GWEN.CreateTextureCentered then
		return GWEN.CreateTextureCentered(gx, gy, gw, gh, nyn_gwenMat)
	end
	return fallbackFn or nyn_flatRect
end

SKIN.tex = {}
SKIN.tex.Checkbox_Checked = nyn_safeGwenNormal(448, 32, 15, 15)
SKIN.tex.TreePlus = function(x, y, w, h, col) nyn_drawPlusMinusGlyph(x, y, w, h, true, col) end
SKIN.tex.TreeMinus = function(x, y, w, h, col) nyn_drawPlusMinusGlyph(x, y, w, h, false, col) end
SKIN.tex.Menu_Check = nyn_safeGwenNormal(448, 112, 15, 15)

SKIN.tex.Window = {
	Close = nyn_safeGwenNormal(32, 448, 31, 24),
	Maxi = nyn_safeGwenNormal(224, 448, 31, 24),
	Restore = nyn_safeGwenNormal(224, 480, 31, 24),
	Mini = nyn_safeGwenNormal(128, 448, 31, 24),
}

SKIN.tex.Scroller = {
	LeftButton_Normal = nyn_safeGwenBorder(464, 208, 15, 15, 2, 2, 2, 2, function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Left", col) end),
	UpButton_Normal = nyn_safeGwenBorder(464, 224, 15, 15, 2, 2, 2, 2, function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Up", col) end),
	RightButton_Normal = nyn_safeGwenBorder(464, 240, 15, 15, 2, 2, 2, 2, function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Right", col) end),
	DownButton_Normal = nyn_safeGwenBorder(464, 256, 15, 15, 2, 2, 2, 2, function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Down", col) end),
}

SKIN.tex.Menu = {
	RightArrow = function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Right", col) end,
}

SKIN.tex.Input = {
	ComboBox = {
		Button = {
			Normal = function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Down", col) end,
		},
	},
	UpDown = {
		Up = {Normal = nyn_safeGwenCentered(384, 112, 7, 7, function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Up", col) end)},
		Down = {Normal = nyn_safeGwenCentered(384, 120, 7, 7, function(x, y, w, h, col) nyn_drawArrowGlyph(x, y, w, h, "Down", col) end)},
	},
}

SKIN.tex.Tab_Control = nyn_flatRect
SKIN.tex.CategoryList = {Outer = nyn_flatRect, Inner = nyn_flatRect, Header = nyn_flatRect}
SKIN.tex.Menu_Strip = nyn_flatRect
SKIN.tex.Shadow = function() end
SKIN.tex.Panels = {Normal = nyn_flatRect, Bright = nyn_flatRect, Dark = nyn_flatRect, Highlight = nyn_flatRect}
SKIN.tex.Selection = function(x, y, w, h) nyn_flatRect(x, y, w, h, nyn_C.accent_dim) end

SKIN.Colours = {
	Window = {
		TitleActive = nyn_C.text_bright,
		TitleInactive = nyn_C.text_muted,
	},
	Button = {
		Normal = nyn_C.text,
		Hover = nyn_C.text_bright,
		Down = nyn_C.accent_text,
		Disabled = nyn_C.text_dead,
	},
	Tab = {
		Active = {
			Normal = nyn_C.accent_text,
			Hover = nyn_C.accent_text,
			Down = nyn_C.accent_text,
			Disabled = nyn_C.text_muted,
		},
		Inactive = {
			Normal = nyn_C.text_muted,
			Hover = nyn_C.text_bright,
			Down = nyn_C.text_bright,
			Disabled = nyn_C.text_dead,
		},
	},
	Label = {
		Default = nyn_C.text_muted,
		Bright = nyn_C.text_bright,
		Dark = nyn_C.text,
		Highlight = nyn_C.accent_text,
	},
	Tree = {
		Lines = nyn_C.text_dead,
		Normal = nyn_C.text,
		Hover = nyn_C.text_muted,
		Selected = nyn_C.text_bright,
	},
	Properties = {
		Line_Normal = nyn_C.bg_inside,
		Line_Selected = nyn_C.accent_dim,
		Line_Hover = nyn_C.bg_hover,
		Title = nyn_C.accent_text,
		Column_Normal = Color(0, 0, 0, 0),
		Column_Selected = nyn_C.accent_dim,
		Column_Hover = nyn_C.bg_hover,
		Column_Disabled = Color(0, 0, 0, 0),
		Border = nyn_C.edge_dark,
		Label_Normal = nyn_C.text,
		Label_Selected = nyn_C.text_bright,
		Label_Hover = nyn_C.text_bright,
		Label_Disabled = nyn_C.text_dead,
	},
	Category = {
		Header = nyn_C.text_bright,
		Header_Closed = nyn_C.text_muted,
		Line = {
			Text = nyn_C.text,
			Text_Hover = nyn_C.text_bright,
			Text_Selected = nyn_C.text_bright,
			Button = Color(0, 0, 0, 0),
			Button_Hover = nyn_C.bg_hover,
			Button_Selected = nyn_C.accent_dim,
		},
		LineAlt = {
			Text = nyn_C.text,
			Text_Hover = nyn_C.text_bright,
			Text_Selected = nyn_C.text_bright,
			Button = Color(0, 0, 0, 45),
			Button_Hover = nyn_C.bg_hover,
			Button_Selected = nyn_C.accent_dim,
		},
	},
	TooltipText = nyn_C.text,
	ListBox = {
		EvenHovered = nyn_C.bg_hover,
		OddHovered = nyn_C.bg_hover,
		EvenLine = Color(255, 255, 255, 5),
		OddLine = Color(0, 0, 0, 0),
		Selected = nyn_C.accent_dim,
	},
}

local NYN_EDGE = 1

local function nyn_findParent(panel, className)
	local p = panel:GetParent()
	while IsValid(p) do
		if p:GetName() == className then return p end
		p = p:GetParent()
	end
end

local function nyn_isDark(color)
	local _, s, v = ColorToHSV(color)
	return s < 0.75 and v < 0.5
end

local function nyn_drawBox(x, y, w, h, sunken, bg)
	surface.SetDrawColor(bg or nyn_C.bg)
	surface.DrawRect(x + NYN_EDGE, y + NYN_EDGE, w - NYN_EDGE * 2, h - NYN_EDGE * 2)

	local topCol = sunken and nyn_C.edge_dark or nyn_C.edge_light
	local botCol = sunken and nyn_C.edge_light or nyn_C.edge_dark

	surface.SetDrawColor(topCol)
	surface.DrawRect(x, y, w, NYN_EDGE)
	surface.DrawRect(x, y + NYN_EDGE, NYN_EDGE, h - NYN_EDGE * 2)

	surface.SetDrawColor(botCol)
	surface.DrawRect(x + w - NYN_EDGE, y + NYN_EDGE, NYN_EDGE, h - NYN_EDGE * 2)
	surface.DrawRect(x, y + h - NYN_EDGE, w, NYN_EDGE)
end

function SKIN:PaintPanel(panel, w, h)
	if not panel.m_bBackground then return end

	if panel:GetName() == "NoticePanel" then
		nyn_drawBox(0, 0, w, h, false, nyn_C.bg)
	elseif panel.m_bgColor and nyn_isDark(panel.m_bgColor) then
		nyn_drawBox(0, 0, w, h, true, panel.m_bgColor)
	else
		nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
	end
end

function SKIN:PaintShadow()
end

function SKIN:PaintFrame(panel, w, h)
	local focus = panel:HasHierarchicalFocus()
	local title = panel.lblTitle
	if IsValid(title) then
		local want = focus and self.Colours.Window.TitleActive or self.Colours.Window.TitleInactive
		if title:GetTextColor() ~= want then title:SetTextColor(want) end
	end

	nyn_drawBox(0, 0, w, h, false, nyn_C.bg)
	surface.SetDrawColor(nyn_C.bg_header)
	surface.DrawRect(NYN_EDGE, NYN_EDGE, w - NYN_EDGE * 2, math.min(24, h - NYN_EDGE * 2))

	if focus then
		surface.SetDrawColor(nyn_C.accent)
		surface.DrawRect(NYN_EDGE, NYN_EDGE, w - NYN_EDGE * 2, 2)
	end
end

function SKIN:PaintButton(panel, w, h)
	if not panel.m_bBackground then return end

	if panel.Depressed or panel:IsSelected() or panel:GetToggle() then
		nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
	elseif panel:GetDisabled() then
		nyn_drawBox(0, 0, w, h, false, nyn_C.bg)
	elseif panel.Hovered then
		nyn_drawBox(0, 0, w, h, false, nyn_C.bg_hover)
		surface.SetDrawColor(nyn_C.accent)
		surface.DrawRect(NYN_EDGE, h - 2, w - NYN_EDGE * 2, 1)
	else
		nyn_drawBox(0, 0, w, h, false, nyn_C.bg)
	end
end

function SKIN:PaintTree(panel, w, h)
	if not panel.m_bBackground then return end
	local bg = (panel.m_bgColor and nyn_isDark(panel.m_bgColor)) and panel.m_bgColor or nyn_C.bg_inside
	nyn_drawBox(0, 0, w, h, true, bg)
end

function SKIN:PaintExpandButton(panel, w, h)
	local inProps = nyn_findParent(panel, "DProperties") or nyn_findParent(panel, "DEntityProperties")
	if not inProps then
		local tree = nyn_findParent(panel, "DTree")
		local bg = (tree and tree.m_bgColor and nyn_isDark(tree.m_bgColor)) and tree.m_bgColor or nyn_C.bg_inside
		surface.SetDrawColor(bg)
		surface.DrawRect(2, 2, w - 4, h - 4)
	end

	if panel:GetExpanded() then
		self.tex.TreeMinus(0, 0, w, h, self.Colours.Tree.Lines)
	else
		self.tex.TreePlus(0, 0, w, h, self.Colours.Tree.Lines)
	end
end

function SKIN:PaintTreeNode(panel, w, h)
	if not panel.m_bDrawLines then return end
	surface.SetDrawColor(self.Colours.Tree.Lines)
	surface.DrawRect(9, 0, 1, panel.m_bLastChild and 7 or h)
	surface.DrawRect(9, 7, 9, 1)
end

function SKIN:PaintTreeNodeButton(panel, w, h)
	if not panel.m_bSelected then return end
	local tw = panel:GetTextSize()
	surface.SetDrawColor(nyn_C.accent_dim)
	surface.DrawRect(38, 0, tw + 6, h)
end

function SKIN:PaintSelection(panel, w, h)
	surface.SetDrawColor(nyn_C.accent_dim)
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintCheckBox(panel, w, h)
	local disabled = panel:GetDisabled()
	nyn_drawBox(1, 1, w - 2, h - 2, true, disabled and nyn_C.bg or nyn_C.bg_inside)

	if panel:GetChecked() then
		surface.SetDrawColor(disabled and nyn_C.text_dead or nyn_C.accent)
		surface.DrawRect(4, 4, w - 8, h - 8)
	end
end

function SKIN:PaintRadioButton(panel, w, h)
	local disabled = panel:GetDisabled()
	nyn_drawBox(1, 1, w - 2, h - 2, true, disabled and nyn_C.bg or nyn_C.bg_inside)

	if panel:GetChecked() then
		surface.SetDrawColor(disabled and nyn_C.text_dead or nyn_C.accent)
		surface.DrawRect(4, 4, w - 8, h - 8)
	end
end

function SKIN:PaintTextEntry(panel, w, h)
	if panel.m_bBackground then
		if panel:GetDisabled() then
			nyn_drawBox(0, 0, w, h, true, nyn_C.bg)
		elseif panel:HasFocus() then
			nyn_drawBox(0, 0, w, h, true, nyn_C.slider_well)
			surface.SetDrawColor(nyn_C.accent_dim)
			surface.DrawRect(NYN_EDGE, h - 2, w - NYN_EDGE * 2, 1)
		else
			nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
		end
	end

	local placeholder = panel.GetPlaceholderText and panel:GetPlaceholderText()
	local placeholderCol = panel.GetPlaceholderColor and panel:GetPlaceholderColor()
	local text = panel:GetText()

	if placeholder and placeholderCol and placeholder:Trim() ~= "" and (not text or text == "") then
		if placeholder:StartWith("#") then placeholder = placeholder:sub(2) end
		panel:SetText(language.GetPhrase(placeholder))
		panel:DrawTextEntryText(placeholderCol, panel:GetHighlightColor(), panel:GetCursorColor())
		panel:SetText(text)
		return
	end

	panel:DrawTextEntryText(panel:GetTextColor(), panel:GetHighlightColor(), panel:GetCursorColor())
end

function SKIN:PaintMenu(panel, w, h)
	nyn_drawBox(0, 0, w, h, false, nyn_C.bg)
	if panel:GetDrawColumn() then
		surface.SetDrawColor(nyn_C.bg_inside)
		surface.DrawRect(NYN_EDGE, NYN_EDGE, 24 - NYN_EDGE, h - NYN_EDGE * 2)
	end
end

function SKIN:PaintMenuSpacer(panel, w, h)
	surface.SetDrawColor(nyn_C.edge_dark)
	surface.DrawRect(NYN_EDGE, 0, w - NYN_EDGE, h)
end

function SKIN:PaintMenuOption(panel, w, h)
	if panel.m_bBackground and (panel.Hovered or panel.Highlight) and panel:IsEnabled() then
		surface.SetDrawColor(nyn_C.accent_dim)
		surface.DrawRect(NYN_EDGE, NYN_EDGE, w - NYN_EDGE * 2, h - NYN_EDGE * 2)
	end

	if panel:GetChecked() then
		surface.SetDrawColor(nyn_C.accent_text)
		surface.DrawRect(7, h / 2 - 3, 6, 6)
	end
end

function SKIN:PaintMenuRightArrow(panel, w, h)
	self.tex.Menu.RightArrow(0, 0, w, h, nyn_C.glyph)
end

function SKIN:PaintMenuBar(panel, w, h)
	surface.SetDrawColor(nyn_C.bg)
	surface.DrawRect(0, 0, w, h)
	surface.SetDrawColor(nyn_C.edge_dark)
	surface.DrawRect(0, h - NYN_EDGE, w, NYN_EDGE)
end

function SKIN:PaintPropertySheet(panel, w, h)
	local active = panel:GetActiveTab()
	local offset = IsValid(active) and active:GetTall() - 8 or 0
	nyn_drawBox(0, offset, w, h - offset, false, nyn_C.bg)
end

local function nyn_drawTab(w, h, active, hovered)
	local inset = 4
	local tw = w - inset
	local x = inset / 2
	local y = active and 0 or 2
	local th = active and (h - 8) or (h - 2)

	surface.SetDrawColor(active and nyn_C.bg or (hovered and nyn_C.bg_hover or nyn_C.bg_inside))
	surface.DrawRect(x + NYN_EDGE, y + NYN_EDGE, tw - NYN_EDGE * 2, th)

	surface.SetDrawColor(active and nyn_C.accent or nyn_C.edge_light)
	surface.DrawRect(x, y, tw, active and 2 or NYN_EDGE)

	surface.SetDrawColor(nyn_C.edge_light)
	surface.DrawRect(x, y + NYN_EDGE, NYN_EDGE, th)

	surface.SetDrawColor(nyn_C.edge_dark)
	surface.DrawRect(x + tw - NYN_EDGE, y + NYN_EDGE, NYN_EDGE, th)
end

function SKIN:PaintTab(panel, w, h)
	if panel:IsActive() then return self:PaintActiveTab(panel, w, h) end
	nyn_drawTab(w, h, false, panel.Hovered)
end

function SKIN:PaintActiveTab(panel, w, h)
	nyn_drawTab(w, h, true, false)
end

local function nyn_drawWinButton(panel, w, h, symbol, hoverAccent)
	if not panel.m_bBackground or panel:GetDisabled() then return end

	local col = (hoverAccent and panel.Hovered) and nyn_C.accent_text or nyn_C.glyph
	local bh = 16
	local by = math.floor((h - bh) * 0.5)

	if panel.Depressed or panel:IsSelected() then
		nyn_drawBox(2, by, w - 4, bh, true, nyn_C.bg_inside)
	else
		nyn_drawBox(2, by, w - 4, bh, false, panel.Hovered and nyn_C.bg_hover or nyn_C.bg)
	end

	draw.SimpleText(symbol, "DermaDefaultBold", w * 0.5, h * 0.5, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end

function SKIN:PaintWindowCloseButton(panel, w, h)
	nyn_drawWinButton(panel, w, h, "×", true)
end

function SKIN:PaintWindowMinimizeButton(panel, w, h)
	nyn_drawWinButton(panel, w, h, "–", false)
end

function SKIN:PaintWindowMaximizeButton(panel, w, h)
	nyn_drawWinButton(panel, w, h, "□", false)
end

function SKIN:PaintVScrollBar(panel, w, h)
	surface.SetDrawColor(nyn_C.scrollbar)
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintHScrollBar(panel, w, h)
	surface.SetDrawColor(nyn_C.scrollbar)
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintScrollBarGrip(panel, w, h)
	if panel.Depressed then
		nyn_drawBox(0, 0, w, h, false, nyn_C.accent_dim)
	elseif panel.Hovered then
		nyn_drawBox(0, 0, w, h, false, nyn_C.bg_hover)
	else
		nyn_drawBox(0, 0, w, h, false, nyn_C.bg)
	end
end

local function nyn_drawScrollButton(skin, panel, w, h, dir)
	if not panel.m_bBackground then return end

	if panel.Depressed or panel:IsSelected() then
		nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
		nyn_drawArrowGlyph(0, 1, w, h, dir, nyn_C.accent_text)
	elseif panel:GetDisabled() then
		nyn_drawArrowGlyph(0, 0, w, h, dir, nyn_C.glyph_dead)
	else
		nyn_drawBox(0, 0, w, h, false, panel.Hovered and nyn_C.bg_hover or nyn_C.bg)
		nyn_drawArrowGlyph(0, 0, w, h, dir, nyn_C.glyph)
	end
end

function SKIN:PaintButtonDown(panel, w, h) nyn_drawScrollButton(self, panel, w, h, "Down") end
function SKIN:PaintButtonUp(panel, w, h) nyn_drawScrollButton(self, panel, w, h, "Up") end
function SKIN:PaintButtonLeft(panel, w, h) nyn_drawScrollButton(self, panel, w, h, "Left") end
function SKIN:PaintButtonRight(panel, w, h) nyn_drawScrollButton(self, panel, w, h, "Right") end

function SKIN:PaintComboDownArrow(panel, w, h)
	local combo = panel.ComboBox
	local col = nyn_C.glyph
	if IsValid(combo) then
		if combo:GetDisabled() then
			col = nyn_C.glyph_dead
		elseif combo.Depressed or combo:IsMenuOpen() or combo.Hovered then
			col = nyn_C.accent_text
		end
	end
	nyn_drawArrowGlyph(0, 0, w, h, "Down", col)
end

function SKIN:PaintComboBox(panel, w, h)
	if panel:GetDisabled() then
		nyn_drawBox(0, 0, w, h, true, nyn_C.bg)
	elseif panel.Hovered or panel:IsMenuOpen() then
		nyn_drawBox(0, 0, w, h, true, nyn_C.bg_hover)
	else
		nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
	end
end

function SKIN:PaintListBox(panel, w, h)
	nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
end

local function nyn_drawNumberWang(skin, panel, w, h, dir)
	if panel:GetDisabled() then
		nyn_drawArrowGlyph(0, 0, w, h, dir, nyn_C.glyph_dead)
	elseif panel.Depressed then
		nyn_drawArrowGlyph(0, 1, w, h, dir, nyn_C.accent_text)
	else
		nyn_drawArrowGlyph(0, 0, w, h, dir, panel.Hovered and nyn_C.text_bright or nyn_C.glyph)
	end
end

function SKIN:PaintNumberUp(panel, w, h) nyn_drawNumberWang(self, panel, w, h, "Up") end
function SKIN:PaintNumberDown(panel, w, h) nyn_drawNumberWang(self, panel, w, h, "Down") end

function SKIN:PaintSliderKnob(panel, w, h)
	local parent = panel:GetParent()
	if IsValid(parent) and parent:GetName() == "DColorCube" then
		surface.DrawCircle(w / 2, h / 2, 5, 0, 0, 0, 200)
		surface.DrawCircle(w / 2, h / 2, 6, color_white)
	elseif panel:GetDisabled() then
		nyn_drawBox(4, 1, 8, h + 1, true, nyn_C.bg)
	elseif panel.Depressed then
		nyn_drawBox(4, 1, 8, h + 1, false, nyn_C.accent_dim)
	elseif panel.Hovered then
		nyn_drawBox(4, 1, 8, h + 1, false, nyn_C.bg_hover)
	else
		nyn_drawBox(4, 1, 8, h + 1, false, nyn_C.bg)
	end
end

local function nyn_paintNotches(x, y, w, num)
	if not num or num <= 0 then return end
	local space = w / num
	if space < 2 then
		space = 2
		num = w / space
	end
	for i = 0, ceil(num) do
		surface.DrawRect(x + i * space, y + 4, 1, 5)
	end
end

function SKIN:PaintNumSlider(panel, w, h)
	nyn_drawBox(8, h / 2 - 1, w - 15, 4, true, nyn_C.slider_well)
	surface.SetDrawColor(nyn_C.text_dead)
	nyn_paintNotches(8, h / 2 + 3, w - 16, panel:GetNotches())
end

function SKIN:PaintProgress(panel, w, h)
	nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
	local frac = clamp(panel:GetFraction() or 0, 0, 1)
	if frac < 0.01 then return end

	local p = 3
	local fill = math.floor((w - p * 2) * frac)
	surface.SetDrawColor(nyn_C.accent)
	surface.DrawRect(p, p, fill, h - p * 2)
end

function SKIN:PaintCollapsibleCategory(panel, w, h)
	local headerH = panel:GetHeaderHeight()
	if h <= headerH then
		nyn_drawBox(0, 0, w, h, false, nyn_C.bg_header)
		if not panel:GetExpanded() then
			self.tex.Input.ComboBox.Button.Normal(w - 18, h / 2 - 7, 15, 15, self.Colours.Category.Header_Closed)
		end
	else
		nyn_drawBox(0, 0, w, headerH, false, nyn_C.bg_header)
	end
end

function SKIN:PaintCategoryList(panel, w, h)
	local bg = panel:GetBackgroundColor()
	if not bg or not nyn_isDark(bg) then bg = nyn_C.bg_inside end
	nyn_drawBox(0, 0, w, h, true, bg)
end

function SKIN:PaintCategoryButton(panel, w, h)
	local cols = panel.AltLine and self.Colours.Category.LineAlt or self.Colours.Category.Line
	if panel.Depressed or panel.m_bSelected then
		surface.SetDrawColor(cols.Button_Selected)
	elseif panel.Hovered then
		surface.SetDrawColor(cols.Button_Hover)
	else
		surface.SetDrawColor(cols.Button)
	end
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintListViewLine(panel, w, h)
	local lb = self.Colours.ListBox
	if panel:IsSelected() then
		surface.SetDrawColor(lb.Selected)
	elseif panel.Hovered then
		surface.SetDrawColor(panel.m_bAlt and lb.EvenHovered or lb.OddHovered)
	else
		surface.SetDrawColor(panel.m_bAlt and lb.EvenLine or lb.OddLine)
	end
	surface.DrawRect(0, 0, w, h)
end

function SKIN:PaintListView(panel, w, h)
	if not panel.m_bBackground then return end
	nyn_drawBox(0, 0, w, h, true, nyn_C.bg_inside)
end

function SKIN:PaintTooltip(panel, w, h)
	nyn_drawBox(0, 0, w, h, false, nyn_C.bg)
end

derma.DefineSkin("nyn_noir", "RPOCULUS Derma Skin", SKIN)
derma.DefineSkin("gmodla", "RPOCULUS Derma Skin", table.Copy(SKIN))

hook.Add("ForceDermaSkin", "nyn_SkinApply", function()
	return "nyn_noir"
end)

derma.RefreshSkins()

hook.Add("OnGamemodeLoaded", "nyn_SkinRefresh", function()
	if GAMEMODE and GAMEMODE.Config then
		GAMEMODE.Config.DermaSkin = "nyn_noir"
	end
	derma.RefreshSkins()
end)

hook.Add("InitPostEntity", "nyn_SkinRefresh", function()
	derma.RefreshSkins()
end)
