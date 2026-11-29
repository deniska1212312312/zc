--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Позывные (подразделения) полиции и пожарных - сервер

	Позывной назначает профессия в PlayerChangeTeam (jobs.lua автора):
	  DarkRP.Police.AddUnit(служба, ply[, тип, режим, префикс])
	  DarkRP.Police.AssignUnit(ply, номер)
	Позывные видят все: DarkRP.Police.Units[UserID] = позывной (sh_config.lua),
	таблица уходит клиентам через DarkRP.SendDataShared. Где они видны:
	панель рации - кто говорит (client/hud.lua), вызовы 911 (services),
	компьютер участка - "Сотрудники" (slawer_mayor/modules/policemen/cl.lua).

	Как строится позывной:
	  AddUnit("NYPD", ply) - патрульный экипаж: 29-Adam, 29-Boy ... - первое
	    свободное слово из DarkRP.Police.PhoneticNum;
	  тип и true - тип и номер с префиксом: "ESU 6-1", "EMS 96-1",
	    "RESCUE 96-2". Номер - наименьший свободный среди позывных с этим
	    префиксом (у пожарных, парамедиков и инспекторов он общий - 96-);
	  тип и строка - строка в конце: "AUX на смене", с префиксом - ещё и
	    номер: "TRAFFIC BN-1 на смене";
	  AssignUnit(ply, n) - общий позывной: 29-6 (в штатском), 29-19
	    (супервайзер).

	Экипажи - кнопки компьютера участка, вкладка "Сотрудники":
	  police_join <userid> <userid2> - первый переходит в экипаж второго и
	    получает его позывной с номером: 29-Adam-2, 29-Adam-3;
	  police_join <userid> - вернуть ему собственный позывной.
	Распределяет руководство (Slawer.Mayor:HasAccess "kick": районный
	администратор, полиция ранга 6+, пожарные ранга 7+) за компьютером
	участка; суперадмин и консоль сервера - откуда угодно.
	Позывной снимается при смене профессии, смене персонажа и выходе.
---------------------------------------------------------------------------]]

local PRECINCT = "92-"
local FD_PRECINCT = "96-"
local COMPUTER_RANGE = 250 * 250 -- как у компьютеров участка (sv_computers.lua)

-- [ply] = {name, base, suffix, key, group, team, joined, member, args}
-- key - кто занимает слово или номер: "P:Adam", "N:6-:1", "T:AUX", "A:6";
-- у переведённых в чужой экипаж key того экипажа
local records = {}
local pending = false

local function broadcast()
	if pending then return end
	pending = true

	-- несколько смен за один кадр уходят одним сообщением
	timer.Simple(0, function()
		pending = false
		DarkRP.SendDataShared(nil, "Police", "Units", DarkRP.Police.Units)
	end)
end

local function setRecord(ply, rec)
	records[ply] = rec
	DarkRP.Police.Units[ply:UserID()] = rec and rec.name or nil
	broadcast()
end

local function usedKeys(except)
	local used = {}

	for p, rec in pairs(records) do
		if not IsValid(p) then
			records[p] = nil
		elseif p ~= except then
			used[rec.key] = true
		end
	end

	return used
end

local function freeNumber(keyScope, used, from)
	local n = from or 1

	while used["N:" .. keyScope .. ":" .. n] do
		n = n + 1
	end

	return n
end

-- позывной без номера для первого сотрудника ("92-REC", "92-Squad") и с -2, -3... для следующих
local function singleOrNumbered(base, used)
	if not used["T:" .. base] then
		return base, "T:" .. base
	end

	local n = 2
	while used["N:" .. base .. ":" .. n] do
		n = n + 1
	end

	return base .. "-" .. n, "N:" .. base .. ":" .. n
end

-- позывной с обязательным номером ("92-AUX-1", "92-Sergeant-1", "96-EMS-1", "96-RESCUE-1")
local function numberedCallsign(prefix, label, used)
	local tag = prefix .. label
	local n = freeNumber(tag, used, 1)
	return tag .. "-" .. n, "N:" .. tag .. ":" .. n
end

local function getPlyRank(ply, grp)
	if MRS and isfunction(MRS.GetPlyRank) then
		-- MRS.GetPlyRank возвращает (ранг, время): без скобок время станет основанием tonumber
		local r = tonumber((MRS.GetPlyRank(ply, grp)))
		if r and r > 0 then return r end
	end
	if MRS and isfunction(MRS.GetNWdata) and MRS.GetNWdata(ply, "Group") == grp then
		local r = tonumber(MRS.GetNWdata(ply, "Rank"))
		if r and r > 0 then return r end
	end
	return 1
end

local function isSupervisorUnit(ply, group)
	local t = ply:Team()
	if t == TEAM_POLICESV then return true end
	if group == "NYPD" and getPlyRank(ply, "NYPD") >= 6 then return true end
	if group == "FDNY" and getPlyRank(ply, "FDNY") >= 6 then return true end
	return false
end

local function notifyDutyShift(ply, group)
	timer.Simple(0, function()
		if not IsValid(ply) or not records[ply] or records[ply].team ~= ply:Team() then return end
		if ply:getDarkRPVar("hidename") then return end

		-- пересчитываем позывной, если ранг MRS догрузился на следующем тике
		if records[ply].autoDuty and not records[ply].joined then
			DarkRP.Police.SetupDutyUnit(ply, group, records[ply].dutyRole, true)
		end

		local unit = DarkRP.Police.GetUnit(ply)
		if not isstring(unit) or unit == "" then return end

		local msg
		if isSupervisorUnit(ply, group) then
			msg = ply:FullName() .. " " .. unit .. " активный супервайзер"
		else
			msg = ply:FullName() .. " " .. unit .. " вышел в патруль"
		end

		local recipients = {}
		for _, v in ipairs(player.GetAll()) do
			if v == ply then
				recipients[#recipients + 1] = v
			elseif v:getDarkRPVar("character") ~= nil and v:getDarkRPVar("rc_on") then
				if (group == "NYPD" and v:isCP()) or (group == "FDNY" and v:isEMS()) then
					recipients[#recipients + 1] = v
				end
			end
		end

		if #recipients > 0 then
			DarkRP.notify(recipients, 5, 6, msg)
			local snd = DarkRP.Police.DispatchSound or "radio/ground_short.wav"
			DarkRP.UIEffect(recipients, "PlaySound", {snd})
		end
	end)
end

-- патрульный экипаж: первое свободное слово, если заняты все 26 - номер с 30
local function patrolUnit(used)
	for _, word in ipairs(DarkRP.Police.PhoneticNum) do
		if not used["P:" .. word] then
			return PRECINCT .. word, "P:" .. word
		end
	end

	local n = freeNumber(PRECINCT, used, 30)

	return PRECINCT .. n, "N:" .. PRECINCT .. ":" .. n
end

-- Выдача маркировки по службе, должности и рангу MRS (92- / 96-)
function DarkRP.Police.SetupDutyUnit(ply, group, role, silent)
	if not IsValid(ply) then return end

	local used = usedKeys(ply)
	local base, key

	if group == "NYPD" then
		local rank = getPlyRank(ply, "NYPD")
		if role == "AUX" or ply:Team() == TEAM_WARDEN then
			base, key = numberedCallsign(PRECINCT, "AUX", used)
		elseif role == "DETECTIVE" or ply:Team() == TEAM_DETECTIVE then
			base, key = singleOrNumbered(PRECINCT .. "Squad", used)
		elseif role == "SUPERVISOR" or ply:Team() == TEAM_POLICESV or rank >= 6 then
			if rank >= 8 then
				base, key = numberedCallsign(PRECINCT, "Captain", used)
			elseif rank == 7 then
				base, key = numberedCallsign(PRECINCT, "Lieutenant", used)
			else
				base, key = numberedCallsign(PRECINCT, "Sergeant", used)
			end
		elseif rank <= 2 then
			base, key = singleOrNumbered(PRECINCT .. "REC", used)
		elseif rank == 5 then
			base, key = singleOrNumbered(PRECINCT .. "Squad", used)
		else
			base, key = patrolUnit(used)
		end
	elseif group == "FDNY" then
		local rank = getPlyRank(ply, "FDNY")
		if rank >= 6 then
			base, key = numberedCallsign(FD_PRECINCT, "Captain", used)
		elseif role == "RESCUE" or ply:Team() == TEAM_FIREFIGHTER then
			base, key = numberedCallsign(FD_PRECINCT, "RESCUE", used)
		elseif role == "COM" or ply:Team() == TEAM_INS then
			base, key = numberedCallsign(FD_PRECINCT, "COM", used)
		else
			base, key = numberedCallsign(FD_PRECINCT, "EMS", used)
		end
	end

	if not base then return end

	setRecord(ply, {
		group = group,
		team = ply:Team(),
		base = base,
		suffix = "",
		name = base,
		key = key,
		autoDuty = true,
		dutyRole = role,
		args = {"duty", group, role},
	})

	if not silent then
		notifyDutyShift(ply, group)
	end

	return base
end

function DarkRP.Police.AddUnit(group, ply, utype, mode, prefix)
	if not IsValid(ply) then return end

	if group == "NYPD" and utype == nil then
		return DarkRP.Police.SetupDutyUnit(ply, "NYPD", "PATROL")
	elseif group == "NYPD" and utype == "AUX" then
		return DarkRP.Police.SetupDutyUnit(ply, "NYPD", "AUX")
	elseif group == "FDNY" and (utype == "EMS" or utype == "RESCUE" or utype == "COM") then
		return DarkRP.Police.SetupDutyUnit(ply, "FDNY", utype)
	end

	local used = usedKeys(ply)
	local rec = {
		group = group,
		team = ply:Team(),
		suffix = isstring(mode) and mode or "",
		args = {"add", group, utype, mode, prefix},
	}

	if utype == nil then
		rec.base, rec.key = patrolUnit(used)
	elseif mode == true or (isstring(mode) and prefix) then
		prefix = tostring(prefix or "")

		if prefix == PRECINCT or prefix == FD_PRECINCT then
			rec.base, rec.key = numberedCallsign(prefix, tostring(utype), used)
		else
			local n = freeNumber(prefix, used)
			rec.base = tostring(utype) .. " " .. prefix .. n
			rec.key = "N:" .. prefix .. ":" .. n
		end
	else
		rec.base = tostring(utype)
		rec.key = "T:" .. rec.base
	end

	rec.name = rec.base .. rec.suffix
	setRecord(ply, rec)

	if group == "NYPD" or group == "FDNY" then
		notifyDutyShift(ply, group)
	end

	return rec.name
end

function DarkRP.Police.AssignUnit(ply, num)
	if not IsValid(ply) then return end

	if num == 6 or ply:Team() == TEAM_DETECTIVE then
		return DarkRP.Police.SetupDutyUnit(ply, "NYPD", "DETECTIVE")
	elseif num == 19 or ply:Team() == TEAM_POLICESV then
		return DarkRP.Police.SetupDutyUnit(ply, "NYPD", "SUPERVISOR")
	end

	local base = PRECINCT .. tostring(num)

	setRecord(ply, {
		group = "NYPD",
		team = ply:Team(),
		base = base,
		suffix = "",
		name = base,
		key = "A:" .. tostring(num),
		args = {"assign", num},
	})

	return base
end

function DarkRP.Police.RemoveUnit(ply)
	if not records[ply] then return end

	records[ply] = nil
	DarkRP.Police.Units[ply:UserID()] = nil
	broadcast()
end

function DarkRP.Police.GetUnit(ply)
	return records[ply] and records[ply].name or nil
end

-- перевести ply в экипаж target: позывной экипажа с номером 2, 3 ...
function DarkRP.Police.JoinUnit(ply, target)
	local rec, trec = records[ply], records[target]

	if not rec or not trec then return false, "У сотрудника нет позывного" end
	if ply == target then return false, "Выберите другого сотрудника" end
	if rec.group ~= trec.group then return false, "Это сотрудник другой службы" end
	if rec.key == trec.key then return false, "Они уже в одном экипаже" end

	local taken = {}

	for p, r in pairs(records) do
		if p ~= ply and r.joined and r.key == trec.key then
			taken[r.member] = true
		end
	end

	local k = 2

	while taken[k] do
		k = k + 1
	end

	local name = trec.base .. "-" .. k .. trec.suffix

	setRecord(ply, {
		group = rec.group,
		team = rec.team,
		args = rec.args,
		key = trec.key,
		base = trec.base,
		suffix = trec.suffix,
		joined = true,
		member = k,
		name = name,
	})

	return true, name
end

-- вернуть собственный позывной тому, кого переводили в чужой экипаж
function DarkRP.Police.RestoreUnit(ply)
	local rec = records[ply]
	if not rec then return false, "У сотрудника нет позывного" end
	if not rec.joined then return false, "У сотрудника и так свой позывной" end

	local a = rec.args

	if a[1] == "duty" then
		return true, DarkRP.Police.SetupDutyUnit(ply, a[2], a[3], true)
	end

	if a[1] == "assign" then
		return true, DarkRP.Police.AssignUnit(ply, a[2])
	end

	return true, DarkRP.Police.AddUnit(a[2], ply, a[3], a[4], a[5])
end

hook.Add("MRS.PlayerRankChanged", "DarkRP.Units.RankSync", function(ply, grp)
	local rec = records[ply]
	if not rec or rec.joined or not rec.autoDuty or rec.group ~= grp then return end
	DarkRP.Police.SetupDutyUnit(ply, grp, rec.dutyRole, true)
end)

--[[---------------------------------------------------------------------------
	police_join - кнопки "Сотрудники" в компьютере участка
---------------------------------------------------------------------------]]
local function nearComputer(ply)
	local pos = ply:GetPos()

	for _, ent in ipairs(ents.FindByClass("slawer_mayor_computer")) do
		if ent:GetPos():DistToSqr(pos) <= COMPUTER_RANGE then return true end
	end

	return false
end

local function canManage(ply)
	-- консоль сервера
	if not IsValid(ply) then return true end
	if ply:IsSuperAdmin() then return true end

	if not Slawer.Mayor:HasAccess(ply, "kick") then
		return false, "Распределять экипажи может только руководство"
	end

	if not ply:IsFreeman() or not nearComputer(ply) then
		return false, "Экипажи распределяют за компьютером участка"
	end

	return true
end

-- своя служба: полиция распределяет полицию, пожарные - пожарных
local function sameService(ply, p)
	if not IsValid(ply) or ply:IsSuperAdmin() or ply:isMayor() then return true end
	if ply:isCP() then return p:isCP() == true end
	if ply:isEMS() then return p:isEMS() == true end

	return false
end

-- ответ консоли сервера (игрокам уведомлений нет)
local function reply(ply, msg)
	if not IsValid(ply) and msg then print("[police_join] " .. msg) end
end

local function findPlayer(arg)
	local p = Player(tonumber(arg) or -1)

	return IsValid(p) and p or nil
end

concommand.Add("police_join", function(ply, _, args)
	if IsValid(ply) and DarkRP.NetDelay(ply, 0.5) then return end

	local ok, why = canManage(ply)

	if not ok then
		reply(ply, why)
		return
	end

	local p = findPlayer(args[1])

	if not p or not records[p] or not sameService(ply, p) then
		reply(ply, "У этого сотрудника нет позывного")
		return
	end

	-- один аргумент - вернуть свой позывной
	if args[2] == nil or args[2] == "" then
		local done, res = DarkRP.Police.RestoreUnit(p)

		if not done then
			reply(ply, res)
			return
		end

		if p ~= ply then reply(ply, p:FullName() .. " - снова " .. res) end
		DarkRP.log("police", IsValid(ply) and ply or nil, p, "вернул позывной " .. res)

		return
	end

	local v = findPlayer(args[2])

	if not v or not records[v] or not sameService(ply, v) then
		reply(ply, "У второго сотрудника нет позывного")
		return
	end

	-- как у компьютера автора: вспомогательную полицию в чужой экипаж не переводят
	if p:Team() == TEAM_WARDEN then
		reply(ply, "Вспомогательную полицию нельзя перевести в другой экипаж")
		return
	end

	local done, res = DarkRP.Police.JoinUnit(p, v)

	if not done then
		reply(ply, res)
		return
	end

	if p ~= ply then reply(ply, p:FullName() .. " - теперь " .. res) end
	DarkRP.log("police", IsValid(ply) and ply or nil, p, "перевёл в экипаж " .. records[v].name .. ": " .. res)
end)

--[[---------------------------------------------------------------------------
	Когда позывной снимается и кто получает таблицу
---------------------------------------------------------------------------]]
-- новая профессия ставит свой позывной до хука (ChangeTeam, sv_jobs.lua);
-- позывной старой профессии снимается
hook.Add("OnPlayerChangedTeam", "DarkRP.Police.Units", function(ply, _, new)
	local rec = records[ply]

	if rec and rec.team ~= new then
		DarkRP.Police.RemoveUnit(ply)
	end
end)

hook.Add("PlayerDisconnected", "DarkRP.Police.Units", DarkRP.Police.RemoveUnit)
hook.Add("MCR.CharacterReset", "DarkRP.Police.Units", DarkRP.Police.RemoveUnit)

hook.Add("DarkRP.PlayerLoaded", "DarkRP.Police.Units", function(ply)
	DarkRP.SendDataShared(ply, "Police", "Units", DarkRP.Police.Units)
end)
