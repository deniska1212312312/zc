--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Служебный транспорт - сервер

	Станции выдачи - NPC police_station у стоянок: "NYPD", "FDNY" и
	"Городские службы" (GovCars.EntSpawns в police_station/shared.lua).
	Ставятся при загрузке карты rp_southside_noire (rp_southside) и после
	очистки, двигать и удалять их может только суперадмин.
	Машины - GovCars.Cars: тип станции (type), кому положена (teams), с
	какого ранга MRS (rank), экзамен (exam), личный допуск (exclus), сколько
	одновременно на сервере (max), аренда (price, иначе GovCars.Price).

	[E] по станции (police_station/init.lua) открывает меню
	(police_station/cl_init.lua): net GovCars, S->C, Entity станция,
	Entity своя служебная машина (или NULL). Меню отвечает C->S, String:
	  SpawnCar, String машина, Entity станция - арендовать;
	  Fill, Entity станция - заправить свою машину;
	  RemoveCar, Entity станция - убрать свою машину в гараж;
	  Tow - эвакуатор за GovCars.PriceTow, если машина далеко.
	Заправить и убрать можно машину, которая не дальше GovCars.DistToCar
	(квадрат расстояния) от станции - как проверяет меню.
	Одна служебная машина на игрока. Она убирается при смене профессии,
	если новой профессии не положена, при смене персонажа и выходе.

	Машины - simfphys (gmod_sent_vehicle_fphysics_base, серверная часть -
	шаг 15.4). Для пожарных машин FDNY (sim_fphys_l4d_fire_engine и
	sim_fphys_l4d_fire_truck) здесь же обрабатывается команда get_hose из
	радиального меню C (client/vgui.lua): развернуть/сложить пожарный рукав
	fire_hose с подачей давления Pressure от насоса машины и надеть/снять
	дыхательный аппарат СИЗОД (scba 4 <-> 1).
---------------------------------------------------------------------------]]

util.AddNetworkString("GovCars")

-- координаты GovCars - для этой карты (rp_southside - она же под другим именем)
local MAPS = {rp_southside_noire = true, rp_southside = true}
local USE_RANGE = 300 * 300
local HOSE_RANGE = 26000 -- квадрат расстояния, как в client/vgui.lua
local HOSE_INTAKE = Vector(0, -42, 32) -- патрубок насоса на борту пожарной машины
local SPAWN_CLEAR = 110 -- радиус проверки занятости парковочного места
local SPAWN_LIFT = Vector(0, 0, 25) -- как спавн simfphys: чуть выше точки
local CAR_CLASS = "gmod_sent_vehicle_fphysics_base"
local STATION = "police_station"

local NYN_GOV_SLOT_OFFSETS = {
	Vector(0, 0, 0),
	Vector(-210, 0, 0),
	Vector(210, 0, 0),
	Vector(0, -210, 0),
	Vector(0, 210, 0),
}

local PUMP_CARS = {
	["sim_fphys_l4d_fire_engine"] = true,
	["sim_fphys_l4d_fire_truck"] = true,
}

-- [машина] = {owner = игрок, id = машина из GovCars.Cars}
local govCars = {}
local warned = false

local function money(n)
	return (GAMEMODE.Config.currency or "$") .. string.Comma(n)
end

local function rankOf(ply, cfg)
	local grp = istable(cfg) and cfg.grop or "NYPD"
	if MRS and isfunction(MRS.GetPlyRank) then
		local r = tonumber((MRS.GetPlyRank(ply, grp)))
		if r and r > 0 then return r end
	end
	if MRS and isfunction(MRS.GetNWdata) then
		local nw = tonumber(MRS.GetNWdata(ply, "Rank"))
		if nw and nw > 0 then return nw end
	end
	return 1
end

local function isStation(ent)
	return IsValid(ent) and ent:GetClass() == STATION
end

local function nearStation(ply, station)
	return isStation(station) and station:GetPos():DistToSqr(ply:GetPos()) <= USE_RANGE
end

local function carNearStation(car, station)
	return car:GetPos():DistToSqr(station:GetPos()) <= GovCars.DistToCar
end

-- кому открывается станция: профессии всех машин её типа
local function stationTeams(tp)
	local teams = {}

	for _, cfg in pairs(GovCars.Cars) do
		if cfg.type == tp then
			for t, ok in pairs(cfg.teams or {}) do
				if ok then teams[t] = true end
			end
		end
	end

	return teams
end

local function carName(id)
	local vehicle = list.Get("simfphys_vehicles")[id]

	return vehicle and vehicle.Name or id
end

--[[---------------------------------------------------------------------------
	Станции на карте
---------------------------------------------------------------------------]]
local function spawnStations()
	for _, ent in ipairs(ents.FindByClass(STATION)) do
		if ent.GovStatic then ent:Remove() end
	end

	if not MAPS[game.GetMap()] or not GovCars then return end

	for _, v in ipairs(GovCars.EntSpawns) do
		local ent = ents.Create(STATION)
		if not IsValid(ent) then return end

		-- тип нужен до Spawn: по нему Initialize выбирает модель
		ent:SetNameType(v.name)
		ent:SetType(v.type)
		ent:SetBlinker(v.effect or 0)
		ent:SetSpawnPoint(v.spawn_point or 1)
		ent:SetPos(v.pos)
		ent:SetAngles(v.ang)
		ent.GovStatic = true
		ent:Spawn()
	end
end

hook.Add("InitPostEntity", "DarkRP.GovCars", spawnStations)

hook.Add("PostCleanupMap", "DarkRP.GovCars", function()
	for car in pairs(govCars) do
		if not IsValid(car) then govCars[car] = nil end
	end

	spawnStations()
end)

local function protected(ply, ent)
	if IsValid(ent) and ent.GovStatic and not (IsValid(ply) and ply:IsSuperAdmin()) then return false end
end

hook.Add("PhysgunPickup", "DarkRP.GovCars", protected)
hook.Add("CanPlayerUnfreeze", "DarkRP.GovCars", protected)
hook.Add("CanDrive", "DarkRP.GovCars", protected)

hook.Add("CanProperty", "DarkRP.GovCars", function(ply, property, ent)
	return protected(ply, ent)
end)

hook.Add("CanTool", "DarkRP.GovCars", function(ply, tr)
	return protected(ply, tr and tr.Entity)
end)

--[[---------------------------------------------------------------------------
	Меню станции
---------------------------------------------------------------------------]]
function DarkRP.Police.OpenGovCars(ply, station)
	if not IsValid(ply) or not ply:IsPlayer() or not isStation(station) then return end
	local ct = CurTime()
	if (ply.nyn_govCarOpenCD or 0) > ct then return end
	ply.nyn_govCarOpenCD = ct + 0.4
	if not ply:IsFreeman() or not nearStation(ply, station) then return end

	if not stationTeams(station:GetType())[ply:Team()] then
		if station:GetType() == "medic" and ply:getDarkRPVar("character") == 2 then
			DarkRP.UIEffect(ply, "nyn_OpenEMSJobs", {})
			return
		end
		DarkRP.notify(ply, 1, 4, "Служебный гараж недоступен для вашей должности")
		return
	end

	net.Start("GovCars")
		net.WriteEntity(station)
		net.WriteEntity(IsValid(ply.GovCar) and ply.GovCar or NULL)
	net.Send(ply)
end

-- серверная часть simfphys: без неё машина не поедет (Initialize в init.lua)
local function simfphysReady()
	local stored = scripted_ents.GetStored(CAR_CLASS)
	local ok = simfphys ~= nil and isfunction(simfphys.SpawnVehicleSimple) and istable(stored) and istable(stored.t) and isfunction(stored.t.Initialize)

	if not ok and not warned then
		warned = true
		print("[GovCars] нет серверной части simfphys (" .. CAR_CLASS .. "/init.lua): служебные машины не выдаются")
	end

	return ok
end

local function spawnBlocked(pos)
	for _, ent in ipairs(ents.FindInSphere(pos, SPAWN_CLEAR)) do
		if not IsValid(ent) then continue end
		if ent:IsPlayer() then
			if ent:Alive() then return true end
		elseif ent:IsVehicle() or ent:GetClass() == CAR_CLASS or (simfphys and simfphys.IsCar and simfphys.IsCar(ent)) then
			return true
		elseif ent:GetClass() == "prop_physics" and not ent.PermaProps then
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) and phys:IsMoveable() and phys:GetMass() >= 35 then
				return true
			end
		end
	end

	return false
end

local function nyn_findGovSpawnPos(basePos)
	for _, off in ipairs(NYN_GOV_SLOT_OFFSETS) do
		local candidate = basePos + off
		if (off:IsZero() or util.IsInWorld(candidate)) and not spawnBlocked(candidate) then
			return candidate
		end
	end

	return nil
end

local function countCars(id)
	local n = 0

	for car, data in pairs(govCars) do
		if IsValid(car) and data.id == id then n = n + 1 end
	end

	return n
end

-- почему машину не выдать (nil - можно)
local function denied(ply, cfg, id)
	local isSuper = ply:IsSuperAdmin()
	if not (cfg.teams and cfg.teams[ply:Team()]) and not isSuper then return "Эта машина не положена вашей должности" end
	if cfg.rank and not isSuper and rankOf(ply, cfg) < cfg.rank then return "Эта машина выдаётся с ранга " .. cfg.rank end
	if cfg.exclus and not isSuper and not cfg.exclus[ply:SteamID()] then return "Эта машина выдаётся только по личному разрешению" end

	if cfg.exam and not isSuper and rankOf(ply, cfg) < 6 then
		local exam = MRS and MRS.GetSData and MRS.GetSData(ply, cfg.exam)
		if not exam or exam == 0 then return "Сначала сдайте экзамен на служебный транспорт" end
	end

	if IsValid(ply.GovCar) then return "У вас уже есть служебная машина" end
	if cfg.max and not isSuper and countCars(id) >= cfg.max then return "Все такие машины уже на выезде" end
end

local function spawnCar(ply, id, station)
	local cfg = GovCars.Cars[id]
	if not cfg or not nearStation(ply, station) or cfg.type ~= station:GetType() then return end

	local why = denied(ply, cfg, id)

	if why then
		DarkRP.notify(ply, 1, 4, why)
		return
	end

	local price = tonumber(cfg.price or GovCars.Price) or 0

	if not ply:canAfford(price) then
		DarkRP.notify(ply, 1, 4, "Недостаточно средств (" .. money(price) .. ")")
		return
	end

	if not simfphysReady() then
		DarkRP.notify(ply, 1, 4, "Система транспорта временно недоступна")
		return
	end

	local vehicle = list.Get("simfphys_vehicles")[id]

	if not vehicle or not isstring(vehicle.Model) or vehicle.Model == "" then
		DarkRP.notify(ply, 1, 4, "Конфигурация автомобиля не найдена")
		return
	end

	if util.PrecacheModel then
		util.PrecacheModel(vehicle.Model)
	end

	local spawn = GovCars.Spwans[station:GetSpawnPoint()]
	if not spawn then return end

	-- как предпросмотр в меню: точка выдачи + pos_extra (без высоты) и ang_extra
	local extra = isvector(cfg.pos_extra) and Vector(cfg.pos_extra.x, cfg.pos_extra.y, 0) or Vector(0, 0, 0)
	local angExtra = isangle(cfg.ang_extra) and cfg.ang_extra or angle_zero
	local basePos = spawn[1] + extra
	local ang = spawn[2] + angExtra

	local pos = nyn_findGovSpawnPos(basePos)
	if not pos then
		DarkRP.notify(ply, 1, 4, "Место выдачи транспорта занято — освободите площадку")
		return
	end

	local car = simfphys.SpawnVehicleSimple(id, pos + SPAWN_LIFT + (isvector(vehicle.SpawnOffset) and vehicle.SpawnOffset or Vector(0, 0, 0)), ang)

	if not IsValid(car) then
		DarkRP.notify(ply, 1, 4, "Не удалось выдать автомобиль (проверьте контент модели)")
		return
	end

	if cfg.color then car:SetColor(cfg.color) end
	if cfg.skin then car:SetSkin(cfg.skin) end

	if istable(cfg.bodygroups) then
		for k, v in pairs(cfg.bodygroups) do
			car:SetBodygroup(k, v)
		end
	end

	if istable(cfg.submaterials) then
		for k, v in pairs(cfg.submaterials) do
			car:SetSubMaterial(k, v)
		end
	end

	-- IsECPDVeh - служебная машина для cardealer (не продаётся и т.п.)
	car.IsECPDVeh = true
	car.GovCarOwner = ply
	car.EntityOwner = ply
	if car.CPPISetOwner then car:CPPISetOwner(ply) end
	if car.keysOwn then car:keysOwn(ply) end

	govCars[car] = {owner = ply, id = id}
	ply.GovCar = car

	if price > 0 then ply:addMoney(-price) end

	DarkRP.notify(ply, 0, 4, "Выдан служебный транспорт: " .. carName(id))
	DarkRP.log("police", ply, nil, "арендовал служебную машину " .. carName(id) .. " за " .. money(price))
end

local function ejectOccupants(car)
	if not IsValid(car) then return end

	local driverSeat = car.GetDriverSeat and car:GetDriverSeat()
	if IsValid(driverSeat) and IsValid(driverSeat:GetDriver()) then
		driverSeat:GetDriver():ExitVehicle()
	end

	if istable(car.pSeat) then
		for i = 1, #car.pSeat do
			local pod = car.pSeat[i]
			if IsValid(pod) and IsValid(pod:GetDriver()) then
				pod:GetDriver():ExitVehicle()
			end
		end
	end
end

local function fillCar(ply, station)
	local car = ply.GovCar
	if not IsValid(car) or not nearStation(ply, station) then return end

	if not carNearStation(car, station) then
		return
	end

	local max = car.GetMaxFuel and car:GetMaxFuel() or 60

	if car.SetFuel then
		car:SetFuel(max)
	else
		car:SetNW2Float("Fuel", max)
	end

	if car.SetBattery and car.GetBattery and car:GetBattery() >= 5 then
		car:SetBattery(100)
	end
end

local function storeCar(ply, station)
	local car = ply.GovCar
	if not IsValid(car) or not nearStation(ply, station) then return end

	if not carNearStation(car, station) then
		return
	end

	local name = carName(govCars[car] and govCars[car].id or "")

	ejectOccupants(car)
	car:Remove()
	DarkRP.log("police", ply, nil, "сдал служебную машину " .. name)
end

local function towCar(ply)
	local car = ply.GovCar
	if not IsValid(car) then return end

	local near = false

	for _, station in ipairs(ents.FindByClass(STATION)) do
		if nearStation(ply, station) then
			near = true
			break
		end
	end

	if not near then return end

	local price = tonumber(GovCars.PriceTow) or 0

	if not ply:canAfford(price) then
		return
	end

	local name = carName(govCars[car] and govCars[car].id or "")

	if price > 0 then ply:addMoney(-price) end
	ejectOccupants(car)
	car:Remove()

	DarkRP.log("police", ply, nil, "вызвал эвакуатор для служебной машины " .. name .. " за " .. money(price))
end

net.Receive("GovCars", function(_, ply)
	local action = net.ReadString()
	if not IsValid(ply) or not GovCars then return end

	local ct = CurTime()
	if (ply.nyn_govCarActCD or 0) > ct then return end
	ply.nyn_govCarActCD = ct + 0.35

	if not ply:IsFreeman() then return end

	if action == "SpawnCar" then
		local id = net.ReadString()
		spawnCar(ply, id, net.ReadEntity())
	elseif action == "Fill" then
		fillCar(ply, net.ReadEntity())
	elseif action == "RemoveCar" then
		storeCar(ply, net.ReadEntity())
	elseif action == "Tow" then
		towCar(ply)
	end
end)

--[[---------------------------------------------------------------------------
	Пожарные машины FDNY: рукав fire_hose и СИЗОД (меню C в client/vgui.lua)
---------------------------------------------------------------------------]]
local function isFirefighter(ply)
	if TEAM_FIREFIGHTER then return ply:Team() == TEAM_FIREFIGHTER end
	return ply:Team() == 14
end

concommand.Add("get_hose", function(ply, _, args)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:InVehicle() then return end
	if DarkRP.NetDelay(ply, 0.4) then return end
	if not ply:IsFreeman() or not isFirefighter(ply) then return end

	local ent = ply:GetEyeTrace().Entity
	if not IsValid(ent) or not simfphys or not simfphys.IsCar(ent) then return end
	if not PUMP_CARS[ent:GetSpawn_List()] then return end
	if ent:GetPos():DistToSqr(ply:GetPos()) >= HOSE_RANGE then return end

	-- Надеть / снять маску и баллон СИЗОД поверх боёвки пожарного
	if args and args[1] == "scba" then
		local cur = ply:getDarkRPVar("scba")
		if cur ~= 1 and cur ~= 4 then return end

		ply:SetDarkRPVar("scba", cur == 1 and 4 or 1)
		ply:EmitSound("viper/weapons/akilo47/wfoly_ar_akilo47_reload_empty_twist.ogg", 65, 100)
		return
	end

	-- Сложить уже развёрнутый пожарный рукав
	if ply:HasWeapon("fire_hose") then
		ply:StripWeapon("fire_hose")
		if ply:HasWeapon("keys") then
			ply:SelectWeapon("keys")
		end
		ply:EmitSound("items/ammopickup.wav", 65, 95)
		return
	end

	-- Развернуть рукав и подключить к насосу пожарной машины
	local wep = ply:Give("fire_hose")
	if not IsValid(wep) then return end

	wep.GivenByTeam = true
	wep:SetPair(ent)
	wep:SetIntake(HOSE_INTAKE)
	ply:SelectWeapon("fire_hose")
	ply:EmitSound("items/ammopickup.wav", 65, 105)

	-- SWEP:Deploy() в fire_hose.lua сбрасывает Intake на координаты карты; возвращаем патрубок машины
	timer.Simple(0, function()
		if IsValid(wep) and IsValid(ent) then
			wep:SetPair(ent)
			wep:SetIntake(HOSE_INTAKE)
		end
	end)
end)

--[[---------------------------------------------------------------------------
	Когда машина убирается сама
---------------------------------------------------------------------------]]
hook.Add("EntityRemoved", "DarkRP.GovCars", function(ent)
	-- Если удалена пожарная машина, сворачиваем подключённые к ней рукава
	if IsValid(ent) and ent:GetClass() == CAR_CLASS and PUMP_CARS[ent.GetSpawn_List and ent:GetSpawn_List() or ""] then
		for _, ply in ipairs(player.GetAll()) do
			local hose = ply:GetWeapon("fire_hose")
			if IsValid(hose) and hose.GetPair and hose:GetPair() == ent then
				ply:StripWeapon("fire_hose")
				if ply:HasWeapon("keys") then
					ply:SelectWeapon("keys")
				end
			end
		end
	end

	local data = govCars[ent]
	if not data then return end

	govCars[ent] = nil

	if IsValid(data.owner) and data.owner.GovCar == ent then
		data.owner.GovCar = nil
	end
end)

hook.Add("OnPlayerChangedTeam", "DarkRP.GovCars", function(ply, _, new)
	local car = ply.GovCar
	if not IsValid(car) then return end

	local data = govCars[car]
	local cfg = data and GovCars.Cars[data.id]
	if cfg and cfg.teams and cfg.teams[new] then return end

	ejectOccupants(car)
	car:Remove()
end)

local function removeCar(ply)
	if IsValid(ply.GovCar) then
		ejectOccupants(ply.GovCar)
		ply.GovCar:Remove()
	end
end

hook.Add("PlayerDisconnected", "DarkRP.GovCars", removeCar)
hook.Add("MCR.CharacterReset", "DarkRP.GovCars", removeCar)
