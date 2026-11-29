--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
ENT.Type = "anim"
ENT.Base = "base_gmodentity"
ENT.PrintName = "Вывеска"
ENT.Author = "RPOCULUS"
ENT.Spawnable = false
ENT.AdminSpawnable = true

nyn_SignCfg = nyn_SignCfg or {}
GB_SIGN = nyn_SignCfg

nyn_SignCfg.SmallModel = "models/uc/props_interior/sign_nosmoking.mdl"
nyn_SignCfg.SmallFallbackModel = "models/props_c17/frame002a.mdl"
nyn_SignCfg.BigModel = "models/noirpropper/sign_delimenu.mdl"
nyn_SignCfg.BigFallbackModel = "models/props_c17/frame002a.mdl"
nyn_SignCfg.BigBlocks = 4
nyn_SignCfg.MaxFontSize = 10
nyn_SignCfg.MaxChars = 220
nyn_SignCfg.MaxLines = 18

nyn_SignCfg.BigSkins = {
	{mat = "gbskins/butchermenu",  name = "Светлая доска", color = Color(15, 15, 18, 232)},
	{mat = "gbskins/butchermenu1", name = "Грифельная 1",  color = Color(245, 245, 245, 224), font = "LC Chalk"},
	{mat = "gbskins/butchermenu2", name = "Грифельная 2",  color = Color(245, 245, 245, 224), font = "LC Chalk"},
	{mat = "gbskins/butchermenu3", name = "Грифельная 3",  color = Color(245, 245, 245, 224), font = "LC Chalk"},
}

nyn_SignCfg.BigFonts = {
	"Lumios Marker",
	"Merriweather Black",
	"Merriweather Bold Italic",
	"No Continue [RUS by Daymarius]",
	"BERNIER Shade",
	"Brahms Gotisch Cyr",
	"Consuela",
}

function nyn_SignCfg.ResolveModel(isBig)
	local primary = isBig and nyn_SignCfg.BigModel or nyn_SignCfg.SmallModel
	if util and util.IsValidModel and not util.IsValidModel(primary) then
		return isBig and nyn_SignCfg.BigFallbackModel or nyn_SignCfg.SmallFallbackModel
	end
	return primary
end

function nyn_SignCfg.EncodeFont(family, size)
	local f = math.Clamp(math.floor(tonumber(family) or 1), 1, #nyn_SignCfg.BigFonts)
	local s = math.Clamp(math.floor(tonumber(size) or 5), 1, nyn_SignCfg.MaxFontSize)
	return f * 100 + s
end

function nyn_SignCfg.DecodeFont(value)
	value = math.floor(tonumber(value) or 0)
	local family = math.floor(value / 100)
	local size = value % 100

	if family < 1 or family > #nyn_SignCfg.BigFonts then family = 1 end
	if size < 1 or size > nyn_SignCfg.MaxFontSize then size = 5 end

	return family, size
end

function nyn_SignCfg.SanitizeText(raw)
	if not isstring(raw) or raw == "" then return "" end
	local clean = raw:gsub("\r", ""):gsub("[%z\1-\9\11-\31\127]", "")

	local lines = {}
	local count = 0
	for line in (clean .. "\n"):gmatch("(.-)\n") do
		count = count + 1
		if count > nyn_SignCfg.MaxLines then break end
		lines[#lines + 1] = line
	end

	local joined = table.concat(lines, "\n")
	if utf8 and utf8.sub and utf8.len then
		local ulen = utf8.len(joined)
		if ulen and ulen > nyn_SignCfg.MaxChars then
			joined = utf8.sub(joined, 1, nyn_SignCfg.MaxChars)
		elseif not ulen then
			joined = string.sub(joined, 1, nyn_SignCfg.MaxChars)
		end
	else
		joined = string.sub(joined, 1, nyn_SignCfg.MaxChars)
	end

	return joined
end

function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "Text")
	self:NetworkVar("Int", 0, "Type")
	self:NetworkVar("Int", 1, "Font")

	self:NetworkVar("String", 1, "Text2")
	self:NetworkVar("String", 2, "Text3")
	self:NetworkVar("String", 3, "Text4")
	self:NetworkVar("Int", 2, "Font2")
	self:NetworkVar("Int", 3, "Font3")
	self:NetworkVar("Int", 4, "Font4")
end

function ENT:GetBlockText(i)
	if i == 1 then return self:GetText() end
	local fn = self["GetText" .. tostring(i)]
	return fn and fn(self) or ""
end

function ENT:SetBlockText(i, text)
	local safe = nyn_SignCfg.SanitizeText(text)
	if i == 1 then
		self:SetText(safe)
	else
		local fn = self["SetText" .. tostring(i)]
		if fn then fn(self, safe) end
	end
end

function ENT:GetBlockFont(i)
	if i == 1 then return self:GetFont() end
	local fn = self["GetFont" .. tostring(i)]
	return fn and fn(self) or 105
end

function ENT:SetBlockFont(i, font)
	local val = math.floor(tonumber(font) or 1)
	if i == 1 then
		self:SetFont(val)
	else
		local fn = self["SetFont" .. tostring(i)]
		if fn then fn(self, val) end
	end
end
