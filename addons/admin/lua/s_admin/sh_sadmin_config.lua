--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
sAdmin = sAdmin or {}
sAdmin.config = sAdmin.config or {}

sAdmin.config["language"] = "ru"

sAdmin.config["prefix"] = "[RPOCULUS] "

sAdmin.config["chat_prefix"] = {Color(228, 162, 34), "[RPOCULUS] "}

sAdmin.config["chat_command"] = {
	["!admin"] = true,
	["!menu"] = true,
	["/menu"] = true
}

sAdmin.config["disabled_modules"] = {
	["Warns"] = false,
	["Chat"] = false,
	["DarkRP"] = false,
	["Fun"] = false
}

sAdmin.config["chat_command_prefix"] = {
	["!"] = true,
	["/"] = true
}

sAdmin.config["silent_chat_command_prefix"] = {
	["$"] = true
}

sAdmin.config["ignore_immunity_cmds"] = { -- You can specify which commands will ignore immunity.
	["goto"] = false,
}

sAdmin.config["console_prints"] = {
	["attempt_call"] = true,
	["fine_print"] = true
}

sAdmin.RootSteamID = "STEAM_0:0:31126075"
sAdmin.RootSteamID64 = "76561198022517878"

function sAdmin.IsRootOwner(target)
	if not target then return false end

	if isentity(target) then
		if not IsValid(target) or not target:IsPlayer() then return false end
		local sid64 = target:SteamID64()
		if sid64 == sAdmin.RootSteamID64 then return true end
		local sid = target:SteamID()
		return sid == "STEAM_0:0:31126075" or sid == "STEAM_1:0:31126075"
	end

	if isstring(target) then
		local s = string.upper(string.Trim(target))
		return s == sAdmin.RootSteamID64 or s == "STEAM_0:0:31126075" or s == "STEAM_1:0:31126075"
	end

	return false
end

-- Неснимаемый владелец сервера (STEAM_0:0:31126075 / 76561198022517878)
sAdmin.config["super_users"] = {
	["76561198022517878"] = true
}

sAdmin.config["reserve_slots"] = {
	["76561198022517878"] = true
}

sAdmin.config["ban_message"] = [[
Доступ на сервер RPOCULUS закрыт
Причина: %s

Срок: %s
]]

sAdmin.config["warns"] = { -- Warns settings.
	["active_time"] = "14д",
	["punishments"] = {
		[3] = {
			type = "ban",
			time = "6д"
		},
		[4] = {
			type = "ban",
			time = "12д"
		},
		[5] = {
			type = "ban",
			time = "30д"
		},
		[6] = {
			type = "ban",
			time = "60д"
		},
		[7] = {
			type = "ban",
			time = "90д"
		},
		[8] = {
			type = "ban",
			time = "120д"
		},
		[9] = {
			type = "ban",
			time = "180д"
		},
		[10] = {
			type = "ban",
			time = "360д"
		},
	}
}

sAdmin.config["adverts"] = {}

sAdmin.config["auto_cloak_on_noclip"] = true

sAdmin.config["colors"] = {
	["green_ply"] = Color(255,255,0),
	["orange_ply"] = Color(255,150,0),
	["red_ply"] = Color(185,43,43),
	["blue"] = Color(37,75,245),
	["red"] = Color(185,43,43),
	["main"] = Color(121,43,185)
}

hook.Run("sA:ConfigReloaded")