--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
local NYN_WARN_MSG = "Вы получили предупреждение от администратора. Причина: %s"
local NYN_WARN_MSG_OFF = "Вы получили предупреждение от администратора во время вашего отсутствия на сервере. Причина: %s"

local NYN_PENDING_WARNS_FILE = "nyn_pending_warns.json"
local nyn_pendingWarns

local function nyn_loadPendingWarns()
	if not nyn_pendingWarns then
		local tbl = util.JSONToTable(file.Read(NYN_PENDING_WARNS_FILE, "DATA") or "")
		nyn_pendingWarns = istable(tbl) and tbl or {}
	end
	return nyn_pendingWarns
end

local function nyn_savePendingWarns()
	file.Write(NYN_PENDING_WARNS_FILE, util.TableToJSON(nyn_pendingWarns or {}))
end

local function nyn_queueOfflineWarn(sid64, reason)
	if not isstring(sid64) or sid64 == "" then return end
	if sAdmin.IsRootOwner and sAdmin.IsRootOwner(sid64) then return end
	local pending = nyn_loadPendingWarns()
	pending[sid64] = pending[sid64] or {}
	table.insert(pending[sid64], tostring(reason or ""))
	nyn_savePendingWarns()
end

if SERVER then
	hook.Add("MCR.OnSelect", "nyn_ShowOfflineWarns", function(id, ply)
		if not IsValid(ply) then return end
		local sid64 = ply:SteamID64()
		local pending = nyn_loadPendingWarns()
		local reasons = pending[sid64]
		if not istable(reasons) or #reasons == 0 then return end

		pending[sid64] = nil
		nyn_savePendingWarns()

		timer.Simple(2, function()
			if not IsValid(ply) then return end
			for _, reason in ipairs(reasons) do
				sAdmin.msg(ply, NYN_WARN_MSG_OFF, reason)
			end
		end)
	end)
end

local function warnPly(target, ply, reason)
	if sAdmin.IsRootOwner and sAdmin.IsRootOwner(target) then return end
	sAdmin.addWarn(target, ply, reason, function(amount)
		for k, v in SortedPairs(sAdmin.config["warns"]["punishments"], true) do
			if (tonumber(amount) or 0) >= k then
				if v.type == "kick" then
					sAdmin.addPunishmentLog(target, amount, 1)

					if IsValid(target) then
						target.autoban = true
						target:Kick(slib.getLang("sadmin", sAdmin.config["language"], "exceed_warn_limit", k, reason))
					end
				elseif v.type == "ban" then
					local sid64 = IsValid(target) and target:SteamID64() or target

					if IsValid(target) then
						target:EmitSound("noire/lowbat.wav")
						if target.unArrest then target:unArrest() end
						if target.Restrained and target.CuffHands then
							target:CuffHands()
						end
						for _, a in pairs(ents.FindInSphere(target:GetPos(), 600)) do
							if not a:IsPlayer() then continue end
							print(a)
							sAdmin.msg(a, "%s заблокирован за нарушение правил.", target)
						end
					end

					if sAdmin.bans[sid64] and (tonumber(sAdmin.bans[sid64].expiration) == 0 or tonumber(sAdmin.bans[sid64].expiration) > os.time() + sAdmin.getTime(v.time or 0)) then
						sAdmin.msg(sAdmin.logPerm(), "%s уже в бане на срок выше", target)
					else
						sAdmin.addPunishmentLog(target, amount, 2)
						RunConsoleCommand("sa", "banid", IsValid(target) and target:SteamID64() or target, v.time or 0, slib.getLang("sadmin", sAdmin.config["language"], "exceed_warn_limit", k, reason))
					end
				end

				break
			end
		end

		sAdmin.queueNetworking(nil, function(p)
			sAdmin.networkData(p, {"offlineWarns", "refresh"}, true)

			sAdmin.networkData(p, {"onlineWarns", "refresh"}, true)
		end)
	end)

	if IsValid(target) then
		sAdmin.msg(target, NYN_WARN_MSG, reason)
	else
		nyn_queueOfflineWarn(isstring(target) and target or nil, reason)
	end
end

sAdmin.addCommand({
	name = "notice",
	category = "Management",
	inputs = {
		{"player", "player_name"},
		{"text", "reason"}
	},
	func = function(ply, args, silent)
		local targets = sAdmin.getTargets("warn", ply, args[1], 1)
		local reason = args[2] or slib.getLang("sadmin", sAdmin.config["language"], "no_reason_provided")

		for k, target in ipairs(targets) do
			sAdmin.addInfoWarn(target, ply, "[NOTE] " .. reason)
		end

		sAdmin.msg(silent and ply or sAdmin.logPerm(), "%s добавил %s пометку: %s", ply, targets, reason)
	end
})

sAdmin.addCommand({
	name = "noticeid",
	category = "Management",
	inputs = {
		{"text", "sid64/sid"},
		{"text", "reason"}
	},
	func = function(ply, args, silent)
		local sid64 = sAdmin.convertSID64(args[1])
		if not sid64 then return end
		local reason = args[2] or slib.getLang("sadmin", sAdmin.config["language"], "no_reason_provided")
		local target = slib.sid64ToPly[sid64]
		sAdmin.addInfoWarn(IsValid(target) and target or sid64, ply, "[NOTE] " .. reason)
		sAdmin.msg(silent and ply or sAdmin.logPerm(), "%s добавил %s пометку: %s", ply, args[1], reason)
	end
})

sAdmin.addCommand({
	name = "warn",
	category = "Management",
	inputs = {
		{"player", "player_name"},
		{"text", "reason"}
	},
	func = function(ply, args, silent)
		local targets = sAdmin.getTargets("warn", ply, args[1], 1)
		local reason = args[2] or slib.getLang("sadmin", sAdmin.config["language"], "no_reason_provided")

		for k, target in ipairs(targets) do
			warnPly(target, ply, reason)
		end

		sAdmin.msg(silent and ply or sAdmin.logPerm(), "warn_response", ply, targets, reason)
	end
})

sAdmin.addCommand({
	name = "warnid",
	category = "Management",
	inputs = {
		{"text", "sid64/sid"},
		{"text", "reason"}
	},
	func = function(ply, args, silent)
		local sid64 = sAdmin.convertSID64(args[1])
		if not sid64 then return end
		local reason = args[2] or slib.getLang("sadmin", sAdmin.config["language"], "no_reason_provided")
		local target = slib.sid64ToPly[sid64]
		warnPly(IsValid(target) and target or sid64, ply, reason)
		sAdmin.msg(silent and ply or sAdmin.logPerm(), "warn_response", ply, args[1], reason)
	end
})

sAdmin.addCommand({
	name = "warn_remove",
	category = "Management",
	inputs = {
		{"text", "id"}
	},
	func = function(ply, args, silent)
		local id = args[1]

		if not id then
			sAdmin.msg(ply, "invalid_arguments")

			return
		end

		sAdmin.deleteWarn(id, function(result, warn)
			if result then
				sAdmin.msg(silent and ply or sAdmin.logPerm(), "warn_remove_response", ply, id)
			else
				sAdmin.msg(ply, "invalid_id")
			end

			if ply:IsPlayer() and not ply:IsSuperAdmin() then
				Discord.Log("request", {
					content = "<@&1180491439378010145> " .. ply:SteamID64() .. " снял варн " .. id .. " " .. warn.sid64 .. " ",
					username = "Результат",
				})
			end

			sAdmin.queueNetworking(nil, function(p)
				sAdmin.networkData(p, {"offlineWarns", "refresh"}, true)

				sAdmin.networkData(p, {"onlineWarns", "refresh"}, true)
			end)
		end, ply)
	end
})

sAdmin.addCommand({
	name = "warn_setinactive",
	category = "Management",
	inputs = {
		{"text", "id"}
	},
	func = function(ply, args, silent)
		local id = args[1]

		if not id then
			sAdmin.msg(ply, "invalid_arguments")

			return
		end

		sAdmin.setWarnInactive(id, function(result)
			if result then
				sAdmin.msg(silent and ply or sAdmin.logPerm(), "warn_setinactive_response", ply, id)
			else
				sAdmin.msg(ply, "invalid_id")
			end

			sAdmin.queueNetworking(nil, function(p)
				sAdmin.networkData(p, {"offlineWarns", "refresh"}, true)

				sAdmin.networkData(p, {"onlineWarns", "refresh"}, true)
			end)
		end)
	end
})