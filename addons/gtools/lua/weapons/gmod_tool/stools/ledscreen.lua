--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
TOOL.Category = "Construction"
TOOL.Name = "Таблички и вывески"
TOOL.Command = nil
TOOL.ConfigName = ""

TOOL.ClientConVar["text"] = ""
TOOL.ClientConVar["type"] = 1
TOOL.ClientConVar["font"] = 1
TOOL.ClientConVar["model"] = 1
TOOL.ClientConVar["size"] = 1
TOOL.ClientConVar["bskin"] = 1

for i = 1, 4 do
	if i > 1 then
		TOOL.ClientConVar["text" .. i] = ""
	end
	TOOL.ClientConVar["bfont" .. i] = 1
	TOOL.ClientConVar["bsize" .. i] = (i == 1) and 6 or 4
end

local nyn_DefaultConVars = TOOL:BuildConVarList()
local SIGN_COOLDOWN = 0.35
local MAX_EDIT_DIST_SQR = 300 * 300

local function nyn_textKey(idx)
	return idx == 1 and "text" or ("text" .. idx)
end

local function nyn_escapeNewlines(str)
	str = tostring(str or "")
	return (str:gsub("\r", ""):gsub("\\", "\\\\"):gsub("\n", "\\n"))
end

local function nyn_unescapeNewlines(str)
	str = tostring(str or "")
	return (str:gsub("\\(.)", function(ch)
		return ch == "n" and "\n" or ch
	end))
end

if SERVER then
	CreateConVar("sbox_maxledscreens", 7)
end

cleanup.Register("ledscreens")

TOOL.Information = {
	{name = "left"},
	{name = "right"},
	{name = "reload"},
}

if CLIENT then
	language.Add("Tool.ledscreen.name", "Таблички и доски меню")
	language.Add("Tool.ledscreen.desc", "Создаёт настенные таблички и 4-блочные доски меню")
	language.Add("Tool.ledscreen.left", "Создать вывеску")
	language.Add("Tool.ledscreen.right", "Обновить текст/стиль существующей вывески")
	language.Add("Tool.ledscreen.reload", "Скопировать настройки с вывески")
	language.Add("Undone.ledscreens", "Удалена вывеска")
	language.Add("Undone_ledscreens", "Удалена вывеска")
	language.Add("Cleanup.ledscreens", "Вывески")
	language.Add("Cleanup_ledscreens", "Вывески")
	language.Add("Cleaned.ledscreens", "Все вывески удалены")
	language.Add("Cleaned_ledscreens", "Все вывески удалены")
	language.Add("SBoxLimit.ledscreens", "Достигнут лимит вывесок")
	language.Add("SBoxLimit_ledscreens", "Достигнут лимит вывесок")
end

local function nyn_canBuildAt(ply, vec)
	if not IsValid(ply) then return false end
	if checkRights and checkRights(ply) then return true end
	if not Territories or not istable(Territories.list) then return false end

	for _, territory in pairs(Territories.list) do
		if territory:IsInsideV(vec) then
			return territory:AllowedPropSpawn(ply) and true or false
		end
	end

	return false
end

local function nyn_ownsSign(ply, ent)
	if not IsValid(ply) or not IsValid(ent) then return false end
	if checkRights and checkRights(ply) then return true end
	if ent.Owner == ply then return true end
	if ent.CPPIGetOwner and ent:CPPIGetOwner() == ply then return true end
	return false
end

local function nyn_validSurface(tr)
	return tr and tr.Hit and not (IsValid(tr.Entity) and tr.Entity:IsPlayer())
end

function TOOL:GetPlacement(tr)
	local cfg = nyn_SignCfg or GB_SIGN
	local isBig = math.Clamp(math.floor(self:GetClientNumber("size", 1)), 1, 2) == 2
	local out = {
		pos = tr.HitPos,
		ang = tr.HitNormal:Angle(),
		big = isBig,
	}

	if isBig then
		local skinIdx = math.Clamp(math.floor(self:GetClientNumber("bskin", 1)), 1, #cfg.BigSkins)
		out.type = 3
		out.model = cfg.ResolveModel(true)
		out.material = ""
		out.subMaterial = cfg.BigSkins[skinIdx].mat
	else
		local skinIdx = math.Clamp(math.floor(self:GetClientNumber("model", 1)), 1, 4)
		out.type = math.Clamp(math.floor(self:GetClientNumber("type", 1)), 1, 2)
		out.model = cfg.ResolveModel(false)
		out.material = "gbskins/sign/a" .. skinIdx
		out.subMaterial = ""

		if out.type == 2 then
			out.ang:RotateAroundAxis(tr.HitNormal:Angle():Forward(), 90)
		end
	end

	return out
end

local function nyn_applySignConfig(tool, signEnt, placement)
	local cfg = nyn_SignCfg or GB_SIGN
	if placement.big then
		signEnt:SetModel(placement.model)
		signEnt:PhysicsInit(SOLID_VPHYSICS)
		signEnt:SetMaterial("")
		signEnt:SetSubMaterial(0, placement.subMaterial)
		signEnt:SetType(3)

		for i = 1, cfg.BigBlocks do
			local rawTxt = nyn_unescapeNewlines(tool:GetClientInfo(nyn_textKey(i)))
			signEnt:SetBlockText(i, rawTxt)
			signEnt:SetBlockFont(i, cfg.EncodeFont(tool:GetClientNumber("bfont" .. i, 1), tool:GetClientNumber("bsize" .. i, 5)))
		end
	else
		signEnt:SetModel(placement.model)
		signEnt:PhysicsInit(SOLID_VPHYSICS)
		signEnt:SetSubMaterial(0, "")
		signEnt:SetMaterial(placement.material)
		signEnt:SetType(placement.type)
		signEnt:SetBlockText(1, nyn_unescapeNewlines(tool:GetClientInfo("text")))
		signEnt:SetFont(math.Clamp(math.floor(tool:GetClientNumber("font", 1)), 1, 10))
	end
end

function TOOL:LeftClick(tr)
	if not nyn_validSurface(tr) then return false end
	if CLIENT then return true end

	local ply = self:GetOwner()
	if not IsValid(ply) then return false end
	if (ply.nyn_nextSignAct or 0) > CurTime() then return false end
	ply.nyn_nextSignAct = CurTime() + SIGN_COOLDOWN

	if not nyn_canBuildAt(ply, tr.HitPos) then return false end
	if not self:GetWeapon():CheckLimit("ledscreens") then return false end

	local placement = self:GetPlacement(tr)
	local signEnt = ents.Create("gb_rp_sign")
	if not IsValid(signEnt) then return false end

	signEnt:SetPos(placement.pos)
	signEnt:SetAngles(placement.ang)
	signEnt:Spawn()

	nyn_applySignConfig(self, signEnt, placement)
	signEnt:SetAngles(placement.ang)
	signEnt:Activate()

	signEnt.Owner = ply
	if signEnt.CPPISetOwner then
		signEnt:CPPISetOwner(ply)
	end

	local phys = signEnt:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableMotion(false)
	end

	undo.Create("ledscreens")
		undo.AddEntity(signEnt)
		undo.SetPlayer(ply)
	undo.Finish()

	ply:AddCount("ledscreens", signEnt)
	ply:AddCleanup("ledscreens", signEnt)

	return true
end

function TOOL:RightClick(tr)
	local ent = tr and tr.Entity
	if not IsValid(ent) or ent:GetClass() ~= "gb_rp_sign" then return false end
	if CLIENT then return true end

	local ply = self:GetOwner()
	if not IsValid(ply) then return false end
	if (ply.nyn_nextSignAct or 0) > CurTime() then return false end
	ply.nyn_nextSignAct = CurTime() + SIGN_COOLDOWN

	if ply:EyePos():DistToSqr(ent:GetPos()) > MAX_EDIT_DIST_SQR then return false end
	if not nyn_ownsSign(ply, ent) or not nyn_canBuildAt(ply, ent:GetPos()) then return false end

	local curAng = ent:GetAngles()
	local placement = self:GetPlacement(tr)
	nyn_applySignConfig(self, ent, placement)
	ent:SetAngles(curAng)

	local phys = ent:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableMotion(false)
	end

	return true
end

local nyn_ActiveCPanel
local nyn_BuildSignPanel

function TOOL:UpdateSignGhost(ghost)
	if not IsValid(ghost) then return end
	local owner = self:GetOwner()
	if not IsValid(owner) then return end

	local tr = owner:GetEyeTrace()
	if not nyn_validSurface(tr) then
		ghost:SetNoDraw(true)
		return
	end

	local p = self:GetPlacement(tr)
	ghost:SetPos(p.pos)
	ghost:SetAngles(p.ang)

	if ghost:GetMaterial() ~= p.material then
		ghost:SetMaterial(p.material)
	end
	if (ghost:GetSubMaterial(0) or "") ~= (p.subMaterial or "") then
		ghost:SetSubMaterial(0, p.subMaterial or "")
	end

	ghost:SetNoDraw(false)
end

function TOOL:Think()
	local cfg = nyn_SignCfg or GB_SIGN
	local isBig = math.Clamp(math.floor(self:GetClientNumber("size", 1)), 1, 2) == 2
	local mdl = cfg.ResolveModel(isBig)

	if not IsValid(self.GhostEntity) or string.lower(self.GhostEntity:GetModel() or "") ~= string.lower(mdl) then
		self:MakeGhostEntity(mdl, vector_origin, angle_zero)
		local ghost = self.GhostEntity
		if IsValid(ghost) then
			ghost:SetRenderMode(RENDERMODE_NORMAL)
			ghost:SetColor(Color(228, 185, 80, 220))
			ghost:DrawShadow(false)
		end
	end

	self:UpdateSignGhost(self.GhostEntity)
end

function TOOL:Reload(tr)
	local ent = tr and tr.Entity
	if not IsValid(ent) or ent:GetClass() ~= "gb_rp_sign" then return false end

	if CLIENT then
		local cfg = nyn_SignCfg or GB_SIGN
		if ent:GetType() == 3 then
			RunConsoleCommand("ledscreen_size", 2)

			for idx, sk in ipairs(cfg.BigSkins) do
				if sk.mat == ent:GetSubMaterial(0) then
					RunConsoleCommand("ledscreen_bskin", idx)
					break
				end
			end

			for i = 1, cfg.BigBlocks do
				local fam, sz = cfg.DecodeFont(ent:GetBlockFont(i))
				RunConsoleCommand("ledscreen_" .. nyn_textKey(i), nyn_escapeNewlines(ent:GetBlockText(i)))
				RunConsoleCommand("ledscreen_bfont" .. i, fam)
				RunConsoleCommand("ledscreen_bsize" .. i, sz)
			end
		else
			RunConsoleCommand("ledscreen_size", 1)
			RunConsoleCommand("ledscreen_type", ent:GetType())
			RunConsoleCommand("ledscreen_font", ent:GetFont())
			RunConsoleCommand("ledscreen_text", nyn_escapeNewlines(ent:GetText()))
		end

		timer.Simple(0.1, function()
			if IsValid(nyn_ActiveCPanel) then
				nyn_BuildSignPanel(nyn_ActiveCPanel)
			end
		end)
	end

	return true
end

if SERVER then return end

local function nyn_addIntSlider(panel, label, minV, maxV, cvar)
	local sld = vgui.Create("DNumSlider")
	sld:SetText(label)
	sld:SetMinMax(minV, maxV)
	sld:SetDecimals(0)
	sld:SetConVar(cvar)
	panel:AddItem(sld)
	return sld
end

local function nyn_addBlockEditor(panel, idx, tall)
	local cvarName = "ledscreen_" .. nyn_textKey(idx)
	local cv = GetConVar(cvarName)
	local entry = vgui.Create("DTextEntry")
	entry:SetUpdateOnType(true)
	entry:SetMultiline(true)
	entry:SetHeight(tall)
	entry:SetValue(nyn_unescapeNewlines(cv and cv:GetString() or ""))
	entry.OnChange = function(s)
		RunConsoleCommand(cvarName, nyn_escapeNewlines(s:GetValue()))
	end
	panel:AddItem(entry)
	return entry
end

local SECTION_TITLES = {
	"Верхняя шапка (во всю ширину)",
	"Левая колонка",
	"Центральная колонка",
	"Правая колонка",
}

nyn_BuildSignPanel = function(CPanel)
	local cfg = nyn_SignCfg or GB_SIGN
	nyn_ActiveCPanel = CPanel
	CPanel:Clear()

	CPanel:AddControl("Header", {
		Text = "#Tool.ledscreen.name",
		Description = "ЛКМ — создать | ПКМ — обновить | R — скопировать",
	})

	local presets = vgui.Create("ControlPresets", CPanel)
	presets:SetPreset("ledscreen")
	presets:AddOption("#preset.default", nyn_DefaultConVars)
	for cvar in pairs(nyn_DefaultConVars) do
		presets:AddConVar(cvar)
	end
	local origSelect = presets.OnSelect
	presets.OnSelect = function(s, index, value, data)
		if origSelect then origSelect(s, index, value, data) end
		timer.Simple(0.1, function()
			if IsValid(CPanel) then nyn_BuildSignPanel(CPanel) end
		end)
	end
	CPanel:AddItem(presets)

	local sizeCV = GetConVar("ledscreen_size")
	local isBig = (sizeCV and sizeCV:GetInt() or 1) == 2

	local modeCombo = vgui.Create("DComboBox")
	modeCombo:SetSortItems(false)
	modeCombo:AddChoice("Компактная табличка (1 блок)", 1)
	modeCombo:AddChoice("Широкая доска меню (4 блока)", 2)
	modeCombo:ChooseOptionID(isBig and 2 or 1)
	modeCombo.OnSelect = function(_, _, _, val)
		RunConsoleCommand("ledscreen_size", val)
		timer.Simple(0.1, function()
			if IsValid(CPanel) then nyn_BuildSignPanel(CPanel) end
		end)
	end
	CPanel:AddItem(modeCombo)

	if not isBig then
		nyn_addIntSlider(CPanel, "Ориентация (1 — верт., 2 — гориз.)", 1, 2, "ledscreen_type")
		nyn_addIntSlider(CPanel, "Гарнитура шрифта", 1, 10, "ledscreen_font")
		nyn_addIntSlider(CPanel, "Оформление рамки", 1, 4, "ledscreen_model")
		nyn_addBlockEditor(CPanel, 1, 380)
		return
	end

	local bskinCV = GetConVar("ledscreen_bskin")
	local skinCombo = vgui.Create("DComboBox")
	skinCombo:SetSortItems(false)
	for i, sk in ipairs(cfg.BigSkins) do
		skinCombo:AddChoice("Покрытие: " .. sk.name, i)
	end
	skinCombo:ChooseOptionID(math.Clamp(bskinCV and bskinCV:GetInt() or 1, 1, #cfg.BigSkins))
	skinCombo.OnSelect = function(_, _, _, val)
		RunConsoleCommand("ledscreen_bskin", val)
	end
	CPanel:AddItem(skinCombo)

	for i = 1, cfg.BigBlocks do
		CPanel:Help(SECTION_TITLES[i])

		local bfCV = GetConVar("ledscreen_bfont" .. i)
		local fontCombo = vgui.Create("DComboBox")
		fontCombo:SetSortItems(false)
		for fIdx, fName in ipairs(cfg.BigFonts) do
			fontCombo:AddChoice(fName, fIdx)
		end
		fontCombo:ChooseOptionID(math.Clamp(bfCV and bfCV:GetInt() or 1, 1, #cfg.BigFonts))
		fontCombo.OnSelect = function(_, _, _, val)
			RunConsoleCommand("ledscreen_bfont" .. i, val)
		end
		CPanel:AddItem(fontCombo)

		nyn_addIntSlider(CPanel, "Кегль текста", 1, cfg.MaxFontSize, "ledscreen_bsize" .. i)
		nyn_addBlockEditor(CPanel, i, i == 1 and 80 or 150)
	end
end

function TOOL.BuildCPanel(CPanel)
	nyn_BuildSignPanel(CPanel)
end
