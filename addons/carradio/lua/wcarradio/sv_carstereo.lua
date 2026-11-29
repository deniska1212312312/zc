--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Автомагнитола, радиоприёмники и бумбоксы (Wyozi Car Radio) - сервер
	(клиент: cl_carstereo.lua, sh_ext.lua, sh_wcr_stations.lua,
	интерфейс управления: addons/simp_phys_lmao/lua/simfphys/client/hud.lua)

	Сетевой протокол wyozicr_cradio:
	  - Из салона simfphys (RadioUIOpen(veh)):
	      Int(8) значение, Bool isVolume  (9 бит)
	  - От стационарного радио / бумбокса (RadioUIOpen(ent, true)):
	      Entity ent, Int(8) значение, Bool isVolume  (>16 бит)

	  Когда isVolume == true:
	    значение 0..100 -> NW2Float "radio_vol" = math.Clamp(val / 100, 0, 1)
	  Когда isVolume == false:
	    0  -> Play / Stop (переключение между 0 и последней выбранной станцией)
	    1  -> следующая радиостанция по кругу
	   -1  -> предыдущая радиостанция по кругу

	Стационарные предметы (spawned_junk):
	  - eclass == "radio"   -> радиус звучания 512 юнитов, [E] шлёт UIEffect "radio_open"
	  - eclass == "boombox" -> радиус звучания 1024 юнита, [E] шлёт UIEffect "radio_open"
---------------------------------------------------------------------------]]

util.AddNetworkString("wyozicr_cradio")

local RADIO_USE_RANGE = 100
local RADIO_DIST_SMALL = 512
local RADIO_DIST_BOOMBOX = 1024
local DEFAULT_VOLUME = 0.3

local STATIONARY_CLASSES = {
	radio = RADIO_DIST_SMALL,
	boombox = RADIO_DIST_BOOMBOX,
}

local function getStationCount()
	if istable(wyozicr.AllStations) and #wyozicr.AllStations > 0 then
		return #wyozicr.AllStations
	end
	if istable(wyozicr.Stations) then
		return #wyozicr.Stations
	end
	return 0
end

local function isStationaryRadio(ent)
	if not IsValid(ent) or ent:GetClass() ~= "spawned_junk" or not ent.Geteclass then
		return false
	end
	return STATIONARY_CLASSES[ent:Geteclass()] ~= nil
end

local function setupStationaryRadio(ent)
	if not isStationaryRadio(ent) then return end

	local dist = STATIONARY_CLASSES[ent:Geteclass()] or RADIO_DIST_SMALL
	ent:SetNWBool("MccD.Radio", true)
	ent:SetNW2Int("radio_dist", dist)
	if ent:GetNW2Float("radio_vol", -1) < 0 then
		ent:SetNW2Float("radio_vol", DEFAULT_VOLUME)
	end
end

hook.Add("OnEntityCreated", "WCR.InitStationaryRadios", function(ent)
	timer.Simple(0, function()
		if IsValid(ent) then
			setupStationaryRadio(ent)
		end
	end)
end)

--[[---------------------------------------------------------------------------
	Открытие пульта стационарного радио / бумбокса по [E]
---------------------------------------------------------------------------]]
function wyozicr.UseRadioItem(ply, ent)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
	if isfunction(ply.IsFreeman) and not ply:IsFreeman() then return false end
	if not isStationaryRadio(ent) then return false end
	if not DarkRP.InRange(ent, ply, RADIO_USE_RANGE) then return false end
	if DarkRP.NetDelay(ply, 0.3) then return true end

	setupStationaryRadio(ent)
	DarkRP.UIEffect(ply, "radio_open", {idx = ent:EntIndex()})
	return true
end

--[[---------------------------------------------------------------------------
	Проверка прав игрока на управление конкретным приёмником
---------------------------------------------------------------------------]]
local function canControlTarget(ply, target, fromStationaryPacket)
	if not IsValid(ply) or not ply:Alive() or not IsValid(target) then return false end
	if isfunction(ply.IsFreeman) and not ply:IsFreeman() then return false end
	if not target:WCR_HasRadioCapability() then return false end

	if fromStationaryPacket then
		if not isStationaryRadio(target) then return false end
		return DarkRP.InRange(target, ply, RADIO_USE_RANGE + 15)
	end

	-- В автомобиле магнитолой управляет водитель (или передний пассажир)
	if target.IsSimfphyscar then
		if ply:GetSimfphys() ~= target then return false end
		if isfunction(target.GetBattery) and target:GetBattery() <= 15 then
			target:WCR_SetChannel(0)
			return false
		end

		local pod = ply:GetVehicle()
		local podIdx = IsValid(pod) and pod:GetNW2Int("pPodIndex", -1) or -1
		return ply == target:GetDriver() or podIdx == 1
	end

	local veh = ply:GetVehicle()
	return IsValid(veh) and veh:WCR_GetCarEntity() == target
end

--[[---------------------------------------------------------------------------
	Приём команд управления wyozicr_cradio
---------------------------------------------------------------------------]]
net.Receive("wyozicr_cradio", function(bitLen, ply)
	if DarkRP.NetDelay(ply, 0.1) then return end

	-- В пакете стационарного радио перед Int(8)+Bool идёт Entity (>16 бит вместо 9)
	local hasEntity = (tonumber(bitLen) or 0) > 16
	local target
	if hasEntity then
		target = net.ReadEntity()
	else
		target = isfunction(ply.GetSimfphys) and ply:GetSimfphys() or nil
		if not IsValid(target) then
			local veh = ply:GetVehicle()
			target = IsValid(veh) and isfunction(veh.WCR_GetCarEntity) and veh:WCR_GetCarEntity() or nil
		end
	end

	local val = net.ReadInt(8)
	local isVolume = net.ReadBool()

	if not canControlTarget(ply, target, hasEntity) then return end

	if isVolume then
		local vol = math.Clamp((tonumber(val) or 0) / 100, 0, 1)
		target:SetNW2Float("radio_vol", vol)
		return
	end

	local stationCount = getStationCount()
	if stationCount < 1 then return end

	local cur = target:WCR_GetChannel()

	if val == 0 then
		if cur > 0 then
			target._wcrLastChan = cur
			target:WCR_SetChannel(0)
		else
			local resume = math.Clamp(tonumber(target._wcrLastChan) or 1, 1, stationCount)
			target:WCR_SetChannel(resume)
		end
	elseif val > 0 then
		local nxt = cur + 1
		if nxt > stationCount or nxt < 1 then
			nxt = 1
		end
		target._wcrLastChan = nxt
		target:WCR_SetChannel(nxt)
	else
		local prv = cur - 1
		if prv < 1 or prv > stationCount then
			prv = stationCount
		end
		target._wcrLastChan = prv
		target:WCR_SetChannel(prv)
	end
end)

--[[---------------------------------------------------------------------------
	Автовыключение радио при разряде аккумулятора, утоплении или взрыве авто
---------------------------------------------------------------------------]]
timer.Create("WCR.CheckVehiclePower", 2, 0, function()
	for _, veh in ipairs(ents.FindByClass("gmod_sent_vehicle_fphysics_base")) do
		if IsValid(veh) and veh:WCR_GetChannel() > 0 then
			local deadBat = isfunction(veh.GetBattery) and veh:GetBattery() <= 15
			local drowned = veh:WaterLevel() >= 3
			if deadBat or drowned or veh._destroyed then
				veh:WCR_SetChannel(0)
			end
		end
	end
end)

hook.Add("simfphys_OnDestroyed", "WCR.StopDestroyedCarRadio", function(veh)
	if IsValid(veh) and isfunction(veh.WCR_SetChannel) then
		veh:WCR_SetChannel(0)
	end
end)
