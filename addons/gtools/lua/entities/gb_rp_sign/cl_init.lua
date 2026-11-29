--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
include("shared.lua")

local CFG = nyn_SignCfg
local MAX_DRAW_DIST_SQR = 1800 * 1800
local LIGHT_INTERVAL = 0.25

local nyn_smallTextCol = Color(12, 12, 14, 228)
local nyn_litCol = Color(0, 0, 0, 255)

local nyn_smallFonts = {
	[1] = "MSDFont.16",
	[2] = "MSDFontB.16",
	[3] = "MSDFont.22",
	[4] = "MSDFontB.22",
	[5] = "SF1S1",
	[6] = "SF1S2",
	[7] = "SF2S1",
	[8] = "SF2S2",
	[9] = "SF5S2",
	[10] = "SF6S2",
}

-- Геометрия 4-блочной доски меню (Type 3) в локальных координатах модели
local BOARD_TL = Vector(1.03, -78.63, 33.21)
local BOARD_BR = Vector(1.03, 76.6, -33.74)
local BOARD_SCALE = 0.1
local BOARD_W = (BOARD_BR.y - BOARD_TL.y) / BOARD_SCALE
local BOARD_H = (BOARD_TL.z - BOARD_BR.z) / BOARD_SCALE
local BOARD_ORIGIN = BOARD_TL + Vector(0.1, 0, 0)
local BOARD_ANG = Angle(0, 90, 90)

local BOARD_ZONES
do
	local pad, gap = 30, 30
	local topH = math.floor(BOARD_H * 0.27)
	local bodyY = pad + topH + gap
	local bodyH = BOARD_H - bodyY - pad
	local colW = (BOARD_W - pad * 2 - gap * 2) / 3

	BOARD_ZONES = {
		{x = pad, y = pad, w = BOARD_W - pad * 2, h = topH},
		{x = pad, y = bodyY, w = colW, h = bodyH},
		{x = pad + colW + gap, y = bodyY, w = colW, h = bodyH},
		{x = pad + (colW + gap) * 2, y = bodyY, w = colW, h = bodyH},
	}
end

local nyn_boardFontReg = {}

local function nyn_getBoardFont(encoded, skinFont)
	local family, sz = CFG.DecodeFont(encoded)
	local face = skinFont or CFG.BigFonts[family] or CFG.BigFonts[1]
	local id = "nyn_SignBoard_" .. face:gsub("%W", "") .. "_" .. sz

	if not nyn_boardFontReg[id] then
		surface.CreateFont(id, {
			font = face,
			extended = true,
			size = 10 + sz * 12,
			weight = 500,
			antialias = true,
		})
		nyn_boardFontReg[id] = true
	end

	return id
end

local nyn_skinColorByMat = {}
local nyn_skinFontByMat = {}
for _, sk in ipairs(CFG.BigSkins) do
	nyn_skinColorByMat[sk.mat] = sk.color
	nyn_skinFontByMat[sk.mat] = sk.font
end

local function nyn_sampleLight(self)
	if (self.nyn_nextLight or 0) > CurTime() then return end
	self.nyn_nextLight = CurTime() + LIGHT_INTERVAL

	local nrm = self:GetForward()
	local lum = render.ComputeLighting(self:WorldSpaceCenter() + nrm * 2, nrm)
	self.nyn_lum = {
		math.Clamp(lum.x, 0.08, 1),
		math.Clamp(lum.y, 0.08, 1),
		math.Clamp(lum.z, 0.08, 1),
	}
end

local function nyn_tintByLight(self, baseCol)
	local l = self.nyn_lum or {1, 1, 1}
	nyn_litCol.r = baseCol.r * l[1]
	nyn_litCol.g = baseCol.g * l[2]
	nyn_litCol.b = baseCol.b * l[3]
	nyn_litCol.a = baseCol.a
	return nyn_litCol
end

local function nyn_fitBlock(slot, text, font, w, h, pad)
	local innerW = math.max(w - pad, 16)
	local innerH = math.max(h - pad, 16)
	local scale = 1

	for _ = 1, 8 do
		local wrapped, tw, th = MSD.TextWrap(text, font, innerW / scale)
		tw = math.max(tonumber(tw) or 1, 1)
		th = math.max(tonumber(th) or 1, 1)

		local nextScale = math.min(scale, innerH / th, innerW / tw)
		slot.wrapped = wrapped
		slot.th = th
		slot.scale = nextScale

		if nextScale >= scale - 0.001 then break end
		scale = nextScale
	end
end

local nyn_mat = Matrix()
local nyn_vecScale = Vector(1, 1, 1)

local function nyn_renderBlock(slot, text, font, x, y, w, h, pad, col)
	if not isstring(text) or text == "" then return end

	if slot.raw ~= text or slot.font ~= font or slot.w ~= w or slot.h ~= h then
		nyn_fitBlock(slot, text, font, w, h, pad)
		slot.raw, slot.font, slot.w, slot.h = text, font, w, h
	end

	if (slot.scale or 1) >= 0.999 then
		draw.DrawText(slot.wrapped, font, x + w * 0.5, y + (h - slot.th) * 0.5, col, TEXT_ALIGN_CENTER)
		return
	end

	nyn_mat:Identity()
	nyn_mat:Translate(Vector(x + w * 0.5, y + h * 0.5, 0))
	nyn_vecScale.x = slot.scale
	nyn_vecScale.y = slot.scale
	nyn_mat:Scale(nyn_vecScale)

	cam.PushModelMatrix(nyn_mat, true)
		draw.DrawText(slot.wrapped, font, 0, -slot.th * 0.5, col, TEXT_ALIGN_CENTER)
	cam.PopModelMatrix()
end

function ENT:Initialize()
	self.nyn_cache = {{}, {}, {}, {}}
end

local function nyn_drawCompact(self, w, h)
	local fnt = nyn_smallFonts[self:GetFont()] or nyn_smallFonts[1]
	nyn_renderBlock(self.nyn_cache[1], self:GetText(), fnt, 0, 0, w, h, 10, nyn_tintByLight(self, nyn_smallTextCol))
end

local nyn_renderModes = {
	[1] = function(self)
		local pos = self:GetPos()
		local ang = self:GetAngles()
		ang:RotateAroundAxis(ang:Right(), -90)
		ang:RotateAroundAxis(ang:Up(), 90)

		cam.Start3D2D(pos + ang:Up() * 0.45 - ang:Right() * 11.5 + ang:Forward() * -6.7, ang, 0.1)
			nyn_drawCompact(self, 135, 230)
		cam.End3D2D()
	end,
	[2] = function(self)
		local pos = self:GetPos()
		local ang = self:GetAngles()
		ang:RotateAroundAxis(ang:Right(), -90)

		cam.Start3D2D(pos + ang:Up() * 0.45 - ang:Right() * 6.7 + ang:Forward() * -11.5, ang, 0.1)
			nyn_drawCompact(self, 230, 135)
		cam.End3D2D()
	end,
	[3] = function(self)
		local subMat = self:GetSubMaterial(0)
		local baseCol = nyn_skinColorByMat[subMat] or CFG.BigSkins[1].color
		local col = nyn_tintByLight(self, baseCol)
		local forcedFace = nyn_skinFontByMat[subMat]

		cam.Start3D2D(self:LocalToWorld(BOARD_ORIGIN), self:LocalToWorldAngles(BOARD_ANG), BOARD_SCALE)
			for i, z in ipairs(BOARD_ZONES) do
				local fnt = nyn_getBoardFont(self:GetBlockFont(i), forcedFace)
				nyn_renderBlock(self.nyn_cache[i], self:GetBlockText(i), fnt, z.x, z.y, z.w, z.h, 30, col)
			end
		cam.End3D2D()
	end,
}

function ENT:Draw()
	self:DrawModel()

	local lp = LocalPlayer()
	if IsValid(lp) and lp:GetPos():DistToSqr(self:GetPos()) > MAX_DRAW_DIST_SQR then return end

	local fn = nyn_renderModes[self:GetType()]
	if not fn then return end

	self.nyn_cache = self.nyn_cache or {{}, {}, {}, {}}
	nyn_sampleLight(self)
	fn(self)
end
