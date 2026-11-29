--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

MSD.AdminReasons = {
	[1] = "Вопрос по механикам сервера",
	[2] = "Застрял или потерял предмет",
	[3] = "Сообщение о \"Баге\"",
	[4] = "Нарушение правил другим игроком",
	[5] = "Серьёзное нарушение правил игры",
}

local NYN_CFG_FILE = "msd_data/nyn_ui_config.txt"

local function nyn_applyDefaultTheme(cfg)
	cfg.Language = "ru"
	cfg.Rounded = 0
	cfg.Blur = true
	cfg.Vignette = true
	cfg.BgrColor = Color(18, 19, 24)
	cfg.MainColor = {
		["p"] = Color(228, 162, 34),
		["r"] = Color(210, 48, 42),
		["rd"] = Color(170, 34, 30),
	}
	cfg.HUD = {
		ShowIcon = false,
		Icon = "",
		Text = "RPOCULUS",
		X = 0.5,
		Y = 0.5,
		AlignX = 0,
		IconRight = false,
		IconSize = 48,
		FontSize = 28,
		ShowGroup = true,
		TeamColor = false,
		Follow = true,
		Dist = 200,
	}
end

nyn_applyDefaultTheme(MSD.Config)

function MSD.AddAdminModule(name, menu, icon)
	local mod = {
		name = name,
		icon = icon,
		menu = menu
	}

	local id = MSD.ModuleIds[name]

	if id then
		MSD.AdminModules[id] = mod
	else
		id = table.insert(MSD.AdminModules, mod)
		MSD.ModuleIds[name] = id
	end

	return id
end

function MSD.AddModule(name, menu, icon)
	local mod = {
		name = name,
		icon = icon,
		menu = menu
	}

	local id = MSD.ModuleIds[name]

	if id then
		MSD.Modules[id] = mod
	else
		id = table.insert(MSD.Modules, mod)
		MSD.ModuleIds[name] = id
	end

	return id
end

MSD.Avatars = {}

function MSD.GetAvatar(crc)
	crc = tostring(crc or "")
	return MSD.Avatars[crc] or ""
end

local nomat = Material("gui/npc.png", "smooth")

function MSD:Icon(icon)
	if not MSD.Icons48 then return nomat end

	return MSD.Icons48[icon] or nomat
end

local function nyn_sanitizeConfig(cfg)
	if not istable(cfg) then return end
	if cfg.Language == "en" or not isstring(cfg.Language) then
		cfg.Language = "ru"
	end
	if istable(cfg.MainColor) and istable(cfg.MainColor["p"]) then
		local p = cfg.MainColor["p"]
		if p.r == 0 and p.g == 155 and p.b == 255 then
			cfg.MainColor["p"] = Color(228, 162, 34)
			cfg.Rounded = 0
			cfg.Blur = true
			cfg.BgrColor = Color(18, 19, 24)
		end
	end
	if istable(cfg.HUD) then
		cfg.HUD.Icon = ""
		if cfg.HUD.Text ~= "RPOCULUS" and cfg.HUD.Text ~= "" then
			cfg.HUD.Text = "RPOCULUS"
		end
	end
end

net.Receive("MSD.GetConfigData", function(l, ply)
	if CLIENT then
		local config = net.ReadTable()
		if istable(config) then
			nyn_sanitizeConfig(config)
			MSD.Config = config
			if MSD.UpdateColors then MSD.UpdateColors() end
		end
	else
		if not IsValid(ply) or (ply.MSDCfgRequest or 0) > CurTime() then return end
		ply.MSDCfgRequest = CurTime() + 1

		net.Start("MSD.GetConfigData")
		net.WriteTable(MSD.Config)
		net.Send(ply)
	end
end)

MSD.SaveConfig = function()
	if CLIENT then
		local json_data = util.TableToJSON(MSD.Config, false)
		local cd = util.Compress(json_data)
		local bn = string.len(cd)
		net.Start("MSD.SaveConfig")
			net.WriteInt(bn, 32)
			net.WriteData(cd, bn)
		net.SendToServer()
	else
		nyn_sanitizeConfig(MSD.Config)
		net.Start("MSD.GetConfigData")
		net.WriteTable(MSD.Config)
		net.Broadcast()
		local json_table = util.TableToJSON(MSD.Config, true)
		file.Write(NYN_CFG_FILE, json_table)
	end
end

function MSD.LoadConfig()
	if CLIENT then
		net.Start("MSD.GetConfigData")
		net.SendToServer()
	end

	if SERVER then
		net.Receive("MSD.SaveConfig", function(l, ply)
			if not IsValid(ply) or not ply:IsSuperAdmin() then return end
			if MSD.cfgLastChange and MSD.cfgLastChange > CurTime() then return end
			MSD.cfgLastChange = CurTime() + 1
			local bytes_number = net.ReadInt(32)
			if bytes_number <= 0 or bytes_number > 65536 or bytes_number * 8 > l then return end
			local compressed_data = net.ReadData(bytes_number)
			local json_data = util.Decompress(compressed_data, 1048576)
			if not json_data then return end
			local config = util.JSONToTable(json_data)
			if not istable(config) then return end

			nyn_sanitizeConfig(config)
			MSD.Config = config
			MSD.SaveConfig()
		end)

		if not file.Exists(NYN_CFG_FILE, "DATA") then
			local json_table = util.TableToJSON(MSD.Config, true)
			file.Write(NYN_CFG_FILE, json_table)
		else
			local config = util.JSONToTable(file.Read(NYN_CFG_FILE, "DATA") or "") or {}

			for k, v in pairs(config) do
				if MSD.Config[k] != nil then
					MSD.Config[k] = v
				end
			end
			nyn_sanitizeConfig(MSD.Config)
			if #player.GetAll() > 0 then
				net.Start("MSD.GetConfigData")
				net.WriteTable(MSD.Config)
				net.Broadcast()
			end
		end
	end
end

if SERVER then
	hook.Add("PostGamemodeLoaded", "nyn_MSD.Load.SV", function()
		MSD.LoadConfig()
	end)
else
	hook.Add("InitPostEntity", "nyn_MSD.Load.CL", function()
		MSD.LoadConfig()
	end)
end

if GAMEMODE then
	MSD.LoadConfig()
end