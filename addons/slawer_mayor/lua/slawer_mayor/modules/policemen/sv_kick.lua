--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Отстранение и увольнение сотрудников NYPD / FDNY (KickCP) - сервер
	Клиент: modules/policemen/cl.lua (ShowPolicemen, ShowFDNY)
	Права: Slawer.Mayor:HasAccess(ply, "kick") (shared/util.lua)

	Сроки отстранения (time = 1..7):
	  1 - 1 час, 2 - 1 день, 3 - 3 дня, 4 - 1 неделя,
	  5 - 2 недели, 6 - 1 месяц, 7 - Уволить (сброс ранга MRS до 1 + отстранение)
---------------------------------------------------------------------------]]

local BAN_DURATIONS = {
	[1] = 3600,
	[2] = 86400,
	[3] = 259200,
	[4] = 604800,
	[5] = 1209600,
	[6] = 2592000,
	[7] = 86400,
}

local function mrsGroupRank(ply)
	if not MRS or not MRS.GetNWdata then return nil, 0 end

	local grp = MRS.GetNWdata(ply, "Group")
	local rnk = tonumber(MRS.GetNWdata(ply, "Rank")) or 0

	return grp, rnk
end

local function offDutyTeam(ply)
	local char = ply:getDarkRPVar("character")
	local def = MCR and MCR.DefTeams and char and MCR.DefTeams[char]

	return def or TEAM_OFFDUTY or TEAM_CITIZEN or 1
end

Slawer.Mayor:NetReceive("KickCP", function(ply, data)
	if Slawer.Mayor.CFG.DisabledModules["policemen"] or not istable(data) then return end

	if not Slawer.Mayor:GovAtComputer(ply) or not Slawer.Mayor:HasAccess(ply, "kick") then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	if ply:isMayor() and not Slawer.Mayor.CFG.MayorCanKickCP then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
		return
	end

	local now = CurTime()
	local delay = math.max(tonumber(Slawer.Mayor.CFG.KickDelay) or 10, 1)

	if ply.NextMayorKickCP and ply.NextMayorKickCP > now then
		DarkRP.notify(ply, 1, 4, string.format(Slawer.Mayor:L("WaitUntilNextKick"), math.ceil(ply.NextMayorKickCP - now)))
		return
	end

	local uid = math.floor(tonumber(data.cp) or 0)
	local idx = math.floor(tonumber(data.time) or 0)
	local banTime = BAN_DURATIONS[idx]
	if uid <= 0 or not banTime then return end

	local target = Player(uid)
	if not IsValid(target) or target == ply or not (target:isCP() or target:isEMS()) then return end

	local tGroup, tRank = mrsGroupRank(target)

	if ply:isMayor() then
		-- районный администратор может лишь временно отстранить от смены (до 1 недели), но не уволить из ведомства
		if idx > 4 then
			DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
			return
		end
	else
		local aGroup, aRank = mrsGroupRank(ply)

		if not aGroup or not tGroup or aGroup ~= tGroup or aRank <= tRank then
			DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
			return
		end

		if tGroup == "NYPD" and idx > 4 and aRank < 16 then
			DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
			return
		end
	end

	ply.NextMayorKickCP = now + delay

	local oldTeam = target:Team()

	if idx == 7 and tGroup and MRS and MRS.SetPlayerRank then
		MRS.SetPlayerRank(target, tGroup, 1, true)
	end

	if isfunction(target.TeamBan) then
		target:TeamBan(oldTeam, banTime, false)
	end

	target:ChangeTeam(offDutyTeam(target), true)

	DarkRP.notify(ply, 0, 4, Slawer.Mayor:L("CPSuccessfullyFired"))
	DarkRP.notify(target, 1, 5, Slawer.Mayor:L("YouveBeenFired"))

	Slawer.Mayor:NetStart("SyncPolicemen")

	DarkRP.log("police", ply, target, idx == 7 and "уволил со службы" or ("отстранил от службы (код срока " .. idx .. ")"))
end)
