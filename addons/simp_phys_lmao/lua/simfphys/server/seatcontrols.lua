--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Блокировка управления и смена мест в машине - сервер
	(клиент: client/seatcontrols.lua, client/hud.lua)

	1. simfphys_blockcontrols (C->S, Bool): клиент шлёт при открытии/закрытии
	   меню Q, меню C и чата. Пока ply.blockcontrols истинно, клавиши не
	   управляют машиной и не переключают места.
	2. Смена мест по клавишам 1..0 (simfphys.pSwitchKeys):
	   - водитель по клавише [1] закрывает или открывает замки дверей;
	   - пассажиры и водитель переключаются на свободные места;
	   - перегородка SitChangeBlock (полиция, скорая, такси, БТР) не даёт
	     пересаживаться между передней кабиной ([0], [1]) и задним отсеком;
	   - задержка ply.seatsw общая с полицейским тараном (weapon_ram.lua);
	   - в наручниках, под арестом и без сознания пересадка и замки закрыты.
---------------------------------------------------------------------------]]

util.AddNetworkString("simfphys_blockcontrols")

local SWITCH_COOLDOWN = 0.5

net.Receive("simfphys_blockcontrols", function(_, ply)
	if not IsValid(ply) then return end

	ply.blockcontrols = net.ReadBool() or nil
end)

local function canUseSeatControls(ply)
	if ply.blockcontrols then return false end
	if ply.HandCuffed or ply.Restrained then return false end
	if ply.getDarkRPVar and (ply:getDarkRPVar("unconscious") or ply:getDarkRPVar("HandCuffed")) then return false end
	if isfunction(ply.IsFreeman) and not ply:IsFreeman() then return false end

	return true
end

hook.Add("PlayerButtonDown", "simfphys_seatswitching", function(ply, button)
	local reqSeat = simfphys and simfphys.pSwitchKeys and simfphys.pSwitchKeys[button]
	if not reqSeat then return end
	if not IsValid(ply) or not ply:InVehicle() then return end
	if not canUseSeatControls(ply) then return end

	local veh = ply:GetSimfphys()
	if not IsValid(veh) then return end

	local ct = CurTime()
	if (ply.seatsw or 0) > ct then return end

	local curPod = ply:GetVehicle()
	if not IsValid(curPod) then return end

	local driverSeat = veh:GetDriverSeat()
	local curIdx0 = (curPod == driverSeat) and 0 or math.max((curPod:GetNW2Int("pPodIndex", 1) or 1) - 1, 0)
	local targetIdx0 = reqSeat - 1

	-- Водитель нажал [1] - переключение центрального замка изнутри
	if curIdx0 == 0 and targetIdx0 == 0 then
		ply.seatsw = ct + SWITCH_COOLDOWN

		if veh:GetIsVehicleLocked() then
			veh:UnLock()
		else
			veh:Lock()
		end

		return
	end

	if curIdx0 == targetIdx0 then return end

	-- Перегородка между кабиной и салоном (полицейские машины, скорая, такси)
	if istable(veh.SitChangeBlock) and tobool(veh.SitChangeBlock[curIdx0]) ~= tobool(veh.SitChangeBlock[targetIdx0]) then
		return
	end

	local targetPod = (targetIdx0 == 0) and driverSeat or (istable(veh.pSeat) and veh.pSeat[targetIdx0] or nil)
	if not IsValid(targetPod) or IsValid(targetPod:GetDriver()) then return end

	-- Место занято визуальным NPC-пассажиром (такси/автобус)
	if targetIdx0 > 0 and istable(veh.npcinfo) and veh.npcinfo[targetIdx0] then return end

	ply.seatsw = ct + SWITCH_COOLDOWN
	ply._simSwitchingSeat = true
	ply:ExitVehicle()

	timer.Simple(0, function()
		if not IsValid(ply) then return end
		ply._simSwitchingSeat = nil

		if not ply:Alive() or ply:InVehicle() or not canUseSeatControls(ply) then return end
		if not IsValid(veh) or not IsValid(targetPod) or IsValid(targetPod:GetDriver()) then return end

		ply:EnterVehicle(targetPod)
	end)
end)

hook.Add("PlayerDisconnected", "simfphys_blockcontrols_clear", function(ply)
	ply.blockcontrols = nil
	ply._simSwitchingSeat = nil
end)
