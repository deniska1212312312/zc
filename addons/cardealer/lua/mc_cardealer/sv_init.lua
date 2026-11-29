--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Автосалон, гараж, тюнинг, номера и страховка (McCD) - сервер
	(клиент: cl_init.lua, cl_util.lua; NPC: mcs_npcs/npcs/utill.lua "cardealler")

	Сетевой протокол McCD.Msg:
	  C->S: UInt(3) действие:
	    0: Bool isSell            -> открыть "Купленные авто" (true) или "Гараж" (false)
	    1: String class, Float c  -> купить / разблокировать авто
	    2: UInt(32) idx[, Bool]   -> продать за $ или обменять донат-авто на ¤
	    3: Float idx, String kind -> тюнинг в конфигураторе:
	         "color"      (UInt16 индекс TuneColors, $)
	         "skin"       (Float скин, $)
	         "skin_pack"  (String пакет субматериалов, флаг MQS)
	         "unlockgbs"  (750 ¤ за доступ к бодигруппам кузова)
	         "bodygroups" (Table бодигруппы, Float count, $ за изменённые детали)
	         "nitro"      (Float 0..3, $ - +2*k% тяги, -3*k% сцепления с 2 ур.)
	         "breaks"     (Float 0..3, $ - усиление тормозов)
	         "suspension" (Float 1..3 индекс Suspension, $ - клиренс v[1])
	         "horn"       (Float 1..16 индекс Horns, $ - клаксон)
	         "smoke"      (Float 0..16 индекс Smoke, $ - цвет дыма шин)
	         "neon"       (Float 0..16 индекс Neon, ¤ - подсветка днища на [B])
	         "plate_gen"  ($ - смена госномера на случайный, КД 6 часов)
	         "plates"     (Float 0..3 индекс Plates, ¤ - подложка номера)
	    4: UInt(16) idx           -> вывезти авто из гаража на свободную стоянку
	    5: (без полей)            -> убрать своё авто в гараж со стоянки

	  S->C: String метод McCD на клиенте:
	    "Garage"       -> Table cars, Bool isSell
	    "GarageUpdate" -> Table cars, Float idx
---------------------------------------------------------------------------]]

util.AddNetworkString("McCD.Msg")

-- На свежем старте сервера GetGlobalInt("LslChopShop") == 0, из-за чего проверка
-- 0 + 2400 > CurTime() в sh_config.lua:351 блокировала бы Рамона первые 40 минут
if GetGlobalInt("LslChopShop", 0) == 0 then
	SetGlobalInt("LslChopShop", -2400)
end

McCD.ActiveVehicles = McCD.ActiveVehicles or {}

local DEALER_FALLBACK_POS = Vector(-7569, 1591.5571289063, -31.96875)
local DEALER_USE_DIST_SQR = 450 * 450
local PARK_RETURN_DIST_SQR = 1500 * 1500
local RADIO_INSTALL_DIST_SQR = 110 * 110
local DESTROY_RETURN_COOLDOWN = 900 -- 15 минут возврата в гараж при взрыве авто
local UNLOCK_BG_CREDITS = 750

--[[---------------------------------------------------------------------------
	Вспомогательные проверки расстояния и прав
---------------------------------------------------------------------------]]
local function canUseDealership(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
	if isfunction(ply.IsFreeman) and not ply:IsFreeman() then return false end

	if McCD.Config.BlackListJobs and McCD.Config.BlackListJobs[ply:Team()] then
		DarkRP.notify(ply, 1, 4, "Вашей профессии недоступен автосалон")
		return false
	end

	local pos = ply:GetPos()

	-- Проверка расстояния до NPC продавца (MCS "cardealler") или площадки mcarspawn
	for _, npc in ipairs(ents.FindByClass("mcs_npc")) do
		if IsValid(npc) and (npc.uid == "cardealler" or npc.uid == "cardealler_night" or (npc.GetUID and npc:GetUID() == "cardealler")) then
			if npc:GetPos():DistToSqr(pos) <= DEALER_USE_DIST_SQR then
				return true
			end
		end
	end

	for _, pad in ipairs(ents.FindByClass("mcarspawn")) do
		if IsValid(pad) and pad:GetPos():DistToSqr(pos) <= DEALER_USE_DIST_SQR then
			return true
		end
	end

	if pos:DistToSqr(DEALER_FALLBACK_POS) <= DEALER_USE_DIST_SQR then
		return true
	end

	return false
end

local function getActiveVehicle(ply)
	local sid = IsValid(ply) and ply:SteamID() or nil
	if not sid then return nil end

	local veh = McCD.ActiveVehicles[sid]
	if IsValid(veh) and not veh._destroyed then
		return veh
	end

	McCD.ActiveVehicles[sid] = nil
	return nil
end

local function isSpecificCarSpawned(uniqueid)
	if not isstring(uniqueid) or uniqueid == "" then return false end
	for _, veh in ipairs(ents.FindByClass("gmod_sent_vehicle_fphysics_base")) do
		if IsValid(veh) and not veh._destroyed and veh.McCD_UniqueId == uniqueid then
			return true
		end
	end
	return false
end

local function getMaxGarageSlots(ply)
	local extra = (MQS and MQS.GetDataStored and tonumber(MQS.GetDataStored(ply, "car_slots"))) or 0
	return 5 + math.max(math.floor(extra), 0)
end

local function payCash(ply, amount)
	amount = math.max(math.floor(tonumber(amount) or 0), 0)
	if amount == 0 then return true end
	if not ply:canAfford(amount) then
		DarkRP.notify(ply, 1, 4, "Недостаточно наличных средств")
		return false
	end
	ply:addMoney(-amount)
	return true
end

local function payCredits(ply, amount)
	amount = math.max(math.floor(tonumber(amount) or 0), 0)
	if amount == 0 then return true end
	if not isfunction(ply.TakeCredits) or not ply:TakeCredits(amount) then
		DarkRP.notify(ply, 1, 4, "Недостаточно кредитов")
		return false
	end
	return true
end

--[[---------------------------------------------------------------------------
	Отправка гаража и точечного обновления клиенту
---------------------------------------------------------------------------]]
function McCD.SendGarage(ply, isSell)
	if not IsValid(ply) then return end
	local cars = ply:LoadCars()

	net.Start("McCD.Msg")
		net.WriteString("Garage")
		net.WriteTable(McCD.BuildClientCarList(cars))
		net.WriteBool(tobool(isSell))
	net.Send(ply)
end

function McCD.SendGarageUpdate(ply, idx)
	if not IsValid(ply) then return end
	local cars = ply:LoadCars()
	if not cars[idx] then return end

	net.Start("McCD.Msg")
		net.WriteString("GarageUpdate")
		net.WriteTable(McCD.BuildClientCarList(cars))
		net.WriteFloat(idx)
	net.Send(ply)
end

--[[---------------------------------------------------------------------------
	Сохранение и восстановление технического состояния и багажника авто
---------------------------------------------------------------------------]]
local function serializeTrunk(veh)
	if not istable(veh.inv) then return nil end

	local hasItems = false
	for _, catTbl in pairs(veh.inv) do
		if istable(catTbl) and next(catTbl) ~= nil then
			hasItems = true
			break
		end
	end

	if not hasItems then return nil end
	return table.Copy(veh.inv)
end

function McCD.CaptureVehicleState(veh)
	if not IsValid(veh) or veh._destroyed or veh._chopped then return end
	if not veh.Owner or not veh.McCD_UniqueId then return end

	local sid = isstring(veh.McCD_OwnerSID) and veh.McCD_OwnerSID
		or (IsValid(veh.Owner) and veh.Owner:SteamID())
	if not sid or sid == "" then return end

	local cars = McCD.LoadCarsBySteamID(sid)
	local car
	for i, c in ipairs(cars) do
		if c.uniqueid == veh.McCD_UniqueId then
			car = c
			veh.McCD_CarDataId = i
			break
		end
	end
	if not car or car.wci then return end

	local flatTires = {}
	if istable(veh.Wheels) then
		for i = 1, #veh.Wheels do
			if IsValid(veh.Wheels[i]) and veh.Wheels[i]:GetDamaged() then
				flatTires[i] = true
			end
		end
	end

	local maxHP = math.max(veh:GetMaxHealth(), 1)
	local maxFuel = math.max(veh:GetMaxFuel(), 1)

	car.saved_state = {
		hull_ratio = math.Clamp(veh:GetHullHealth() / maxHP, 0.05, 1),
		fuel_ratio = math.Clamp(veh:GetFuel() / maxFuel, 0, 1),
		ehp = math.Clamp(veh:GetEngineHP(), 0, 100),
		bat = math.Clamp(veh:GetBattery(), 0, 100),
		glass_broken = tobool(veh.glassbroken ~= nil),
		flat_tires = next(flatTires) ~= nil and flatTires or nil,
		trunk = serializeTrunk(veh),
	}

	McCD.SaveCars(sid, cars)
end

local function applyTuningAndState(veh, car, carShop)
	if not IsValid(veh) or not istable(car) then return end

	-- Покраска, скин, пакеты субматериалов и бодигруппы
	local col = IsColor(car.color) and car.color or Color(200, 200, 200)
	veh:SetColor(col)
	if istable(veh.ColorableProps) then
		for _, prop in pairs(veh.ColorableProps) do
			if IsValid(prop) then
				prop:SetColor(col)
			end
		end
	end

	veh:SetSkin(tonumber(car.skin) or 0)

	if carShop and istable(carShop.skins_pack) and isstring(car.skin_pack) and carShop.skins_pack[car.skin_pack] then
		for matIdx, matPath in pairs(carShop.skins_pack[car.skin_pack]) do
			veh:SetSubMaterial(matIdx, matPath)
		end
	end

	if istable(car.bodygroups) then
		for bgIdx, bgVal in pairs(car.bodygroups) do
			veh:SetBodygroup(tonumber(bgIdx) or 0, tonumber(bgVal) or 0)
		end
	end

	-- Подложка и текст номерных знаков (для L4D2 и JDM-авто)
	local plateCfg = McCD.Config.Plates[tonumber(car.plates) or 0]
	local plateMat = plateCfg and plateCfg[2] or ""
	veh.customplates = plateMat ~= "" and plateMat or nil

	if REN and isfunction(REN.AttachLicensePlates) then
		if not IsValid(veh.frontplt) and not IsValid(veh.rearplt) then
			REN.AttachLicensePlates(veh)
		else
			if IsValid(veh.frontplt) then
				REN.SetLicensePlateNumber(veh.frontplt, car.uniqueid)
				veh.frontplt:SetSubMaterial(0, plateMat)
			end
			if IsValid(veh.rearplt) then
				REN.SetLicensePlateNumber(veh.rearplt, car.uniqueid)
				veh.rearplt:SetSubMaterial(0, plateMat)
			end
		end
	end

	-- Характеристики двигателя, тормозов и подвески
	local baseTorque = tonumber(veh.PeakTorque) or veh:GetMaxTorque()
	local baseGrip = tonumber(veh.MaxGrip) or veh:GetMaxTraction()
	local baseBrake = tonumber(veh.BrakePower) or math.max(veh:GetBrakePower() - 30, 10)

	local nitroLvl = math.Clamp(tonumber(car.nitro) or 0, 0, 3)
	if nitroLvl > 0 then
		veh:SetMaxTorque(baseTorque * (1 + 0.02 * nitroLvl))
		if nitroLvl >= 2 then
			veh:SetMaxTraction(math.max(baseGrip * (1 - 0.03 * nitroLvl), 5))
		end
	end

	local brakeLvl = math.Clamp(tonumber(car.breaks) or 0, 0, 3)
	if brakeLvl > 0 then
		veh:SetBrakePower((baseBrake + 30) * (1 + 0.15 * brakeLvl))
	end

	local susVal = tonumber(car.suspension) or 0
	if susVal ~= 0 then
		veh:SetFrontSuspensionHeight(math.Clamp(susVal, -1, 1))
		veh:SetRearSuspensionHeight(math.Clamp(susVal, -1, 1))
	end

	-- Клаксон, дым шин, неон и автомагнитола
	local hornCfg = McCD.Config.Horns[tonumber(car.horn) or 0]
	if hornCfg and isstring(hornCfg[2]) and hornCfg[2] ~= "" then
		veh.snd_horn = hornCfg[2]
	end

	local smokeCfg = McCD.Config.Smoke[tonumber(car.smoke) or 0]
	if smokeCfg and IsColor(smokeCfg[2]) then
		veh:SetTireSmokeColor(Vector(smokeCfg[2].r / 255, smokeCfg[2].g / 255, smokeCfg[2].b / 255))
	end

	local neonIdx = tonumber(car.neon) or 0
	if neonIdx > 0 and McCD.Config.Neon[neonIdx] and McCD.Config.Neon[neonIdx][2] then
		veh:SetNW2Int("MccD.Neon", neonIdx)
	else
		veh:SetNW2Int("MccD.Neon", 0)
	end

	if car.radio then
		veh:SetNWBool("MccD.Radio", true)
		veh:SetNW2Float("radio_vol", 0.3)
	else
		veh:SetNWBool("MccD.Radio", false)
	end

	-- Восстановление прошлого состояния кузова, топлива и багажника
	local st = car.saved_state
	if istable(st) then
		if tonumber(st.fuel_ratio) then
			veh:SetFuel(veh:GetMaxFuel() * math.Clamp(tonumber(st.fuel_ratio), 0, 1))
		end
		if tonumber(st.hull_ratio) then
			local hp = math.max(math.Round(veh:GetMaxHealth() * math.Clamp(tonumber(st.hull_ratio), 0.05, 1)), 1)
			veh:SetHullHealth(hp)
			if (hp / veh:GetMaxHealth()) < 0.5 then
				veh:SetOnSmoke(true)
			end
		end
		if tonumber(st.ehp) then
			veh:SetEngineHP(tonumber(st.ehp))
		end
		if tonumber(st.bat) then
			veh:SetBattery(tonumber(st.bat))
		end
		if st.glass_broken and isfunction(veh.BreakGlass) then
			veh:BreakGlass()
		end
		if istable(st.flat_tires) and istable(veh.Wheels) then
			for idx, damaged in pairs(st.flat_tires) do
				local w = veh.Wheels[tonumber(idx) or 0]
				if damaged and IsValid(w) and isfunction(w.SetDamaged) then
					w:SetDamaged(true)
				end
			end
		end
		if istable(st.trunk) and istable(veh.inv) then
			for cat, items in pairs(st.trunk) do
				if istable(items) then
					veh.inv[cat] = table.Copy(items)
				end
			end
		end
	end
end

--[[---------------------------------------------------------------------------
	Поиск свободного парковочного места (SpawnZone салона и платформы mcarspawn)
---------------------------------------------------------------------------]]
local function isBoxFree(v1, v2, ignoreEnt)
	local mins = Vector(math.min(v1.x, v2.x), math.min(v1.y, v2.y), math.min(v1.z, v2.z))
	local maxs = Vector(math.max(v1.x, v2.x), math.max(v1.y, v2.y), math.max(v1.z, v2.z))

	for _, ent in ipairs(ents.FindInBox(mins, maxs)) do
		if IsValid(ent) and ent ~= ignoreEnt then
			if ent:IsPlayer() and ent:Alive() then return false end
			if ent:IsNPC() then return false end
			local cls = ent:GetClass()
			if cls == "gmod_sent_vehicle_fphysics_base" or cls == "gmod_sent_vehicle_fphysics_gib" or ent:IsVehicle() then
				return false
			end
			if cls == "prop_physics" and not ent.PermaProps then
				return false
			end
		end
	end

	return true
end

local function findFreeSpawnSpot(ply)
	-- 1. Размеченные парковочные карманы автосалона (sh_config.lua)
	for _, zone in ipairs(McCD.Config.SpawnZone or {}) do
		local v1, v2, ang = zone[1], zone[2], zone[3]
		if isvector(v1) and isvector(v2) and isBoxFree(v1, v2) then
			local center = (v1 + v2) * 0.5
			local floorZ = math.min(v1.z, v2.z) + 28
			return Vector(center.x, center.y, floorZ), ang or Angle(0, -90, 0), nil
		end
	end

	-- 2. Платформы mcarspawn поблизости (на других картах или доп. стоянках)
	local plyPos = IsValid(ply) and ply:GetPos() or DEALER_FALLBACK_POS
	for _, pad in ipairs(ents.FindByClass("mcarspawn")) do
		if IsValid(pad) and pad:GetPos():DistToSqr(plyPos) <= PARK_RETURN_DIST_SQR then
			if not pad:Occupied({"gmod_sent_vehicle_fphysics_base", "player"}, nil, true) then
				return nil, nil, pad
			end
		end
	end

	return nil, nil, nil
end

local function isCarInReturnZone(ply, veh)
	local vPos = veh:GetPos()

	for _, zone in ipairs(McCD.Config.SpawnZone or {}) do
		local v1, v2 = zone[1], zone[2]
		if isvector(v1) and isvector(v2) then
			local mins = Vector(math.min(v1.x, v2.x) - 120, math.min(v1.y, v2.y) - 120, math.min(v1.z, v2.z) - 60)
			local maxs = Vector(math.max(v1.x, v2.x) + 120, math.max(v1.y, v2.y) + 120, math.max(v1.z, v2.z) + 120)
			if vPos:WithinAABox(mins, maxs) then
				return true
			end
		end
	end

	for _, pad in ipairs(ents.FindByClass("mcarspawn")) do
		if IsValid(pad) and pad:GetPos():DistToSqr(vPos) <= (420 * 420) then
			return true
		end
	end

	return vPos:DistToSqr(ply:GetPos()) <= PARK_RETURN_DIST_SQR
end

local function ejectAllOccupants(veh)
	if IsValid(veh.DriverSeat) and IsValid(veh.DriverSeat:GetDriver()) then
		veh.DriverSeat:GetDriver():ExitVehicle()
	end
	if istable(veh.pSeat) then
		for i = 1, #veh.pSeat do
			if IsValid(veh.pSeat[i]) and IsValid(veh.pSeat[i]:GetDriver()) then
				veh.pSeat[i]:GetDriver():ExitVehicle()
			end
		end
	end
end

--[[---------------------------------------------------------------------------
	Обработчики действий McCD.Msg (0..5)
---------------------------------------------------------------------------]]
local Actions = {}

-- 0: Открыть список на продажу (true) или гараж (false)
Actions[0] = function(ply)
	local isSell = net.ReadBool()
	if not canUseDealership(ply) then return end

	local cars = ply:LoadCars()
	if #cars < 1 then
		DarkRP.notify(ply, 1, 4, "У вас ещё нет купленных автомобилей")
		return
	end

	McCD.SendGarage(ply, isSell)
end

-- 1: Покупка автомобиля за $ или кредиты ¤
Actions[1] = function(ply)
	local class = net.ReadString()
	local colorId = math.floor(tonumber(net.ReadFloat()) or 1)

	if not canUseDealership(ply) then return end

	local cfg = McCD.Cars[class]
	if not cfg or cfg.nobuy then return end

	local vList = list.Get("simfphys_vehicles")
	if not vList or not vList[class] then return end

	if istable(cfg.grouprequirements) and #cfg.grouprequirements > 0 then
		local ug = ply:GetUserGroup()
		if not table.HasValue(cfg.grouprequirements, ug) and not ply:IsSuperAdmin() then
			DarkRP.notify(ply, 1, 4, "У вас нет доступа к этому автомобилю")
			return
		end
	end

	local cars = ply:LoadCars()
	local maxCars = getMaxGarageSlots(ply)
	if #cars >= maxCars then
		DarkRP.notify(ply, 1, 4, "В вашем гараже нет свободных мест (" .. #cars .. " из " .. maxCars .. ")")
		return
	end

	if cfg.donate then
		local credPrice = math.max(math.Round((tonumber(cfg.price) or 0) * (tonumber(McCD.Config.Discount) or 1)), 0)
		if not payCredits(ply, credPrice) then return end
		local _, entry = McCD.AddCar(ply, class, colorId)
		DarkRP.log("money", ply, nil, "разблокировал донат-авто " .. tostring(cfg.name) .. " [" .. tostring(entry and entry.uniqueid) .. "]", nil, credPrice)
	else
		local cashPrice = math.max(math.Round(tonumber(cfg.price) or 0), 0)
		if not payCash(ply, cashPrice) then return end
		local _, entry = McCD.AddCar(ply, class, colorId)
		DarkRP.log("money", ply, nil, "купил авто " .. tostring(cfg.name) .. " [" .. tostring(entry and entry.uniqueid) .. "]", nil, cashPrice)
	end

	DarkRP.notify(ply, 0, 4, "Вы приобрели " .. tostring(cfg.name))
end

-- 2: Продажа автомобиля за $ или обмен донат-авто на ¤
Actions[2] = function(ply)
	local idx = net.ReadUInt(32)
	local cars = ply:LoadCars()
	local car = cars[idx]

	-- В cl_init.lua:785/796 Bool пишется только для v.donate
	local toCredits = false
	if (car and car.donate) or (isfunction(net.BytesLeft) and net.BytesLeft() > 0) then
		toCredits = net.ReadBool()
	end

	if not canUseDealership(ply) then return end
	if not car or car.nocase then return end

	if car.wcitimer and car.wcitimer > os.time() then
		DarkRP.notify(ply, 1, 4, "Автомобиль потерян — дождитесь его возврата в гараж")
		return
	end

	if isSpecificCarSpawned(car.uniqueid) then
		DarkRP.notify(ply, 1, 4, "Сначала уберите автомобиль в гараж")
		return
	end

	local carName = car.name or car.entity
	local carPlate = car.uniqueid

	if car.donate then
		if toCredits then
			local creds = math.max(math.Round((tonumber(car.refundprice) or 0) / 2), 0)
			table.remove(cars, idx)
			McCD.SaveCars(ply, cars)
			if isfunction(ply.AddCredits) and creds > 0 then
				ply:AddCredits(creds)
			end
			DarkRP.log("money", ply, nil, "обменял донат-авто " .. tostring(carName) .. " [" .. tostring(carPlate) .. "] на кредиты", nil, creds)
		else
			local cash = math.max(math.Round((tonumber(car.refundprice) or 0) * 150 / 2), 0)
			table.remove(cars, idx)
			McCD.SaveCars(ply, cars)
			if cash > 0 then
				ply:addMoney(cash)
			end
			DarkRP.log("money", ply, nil, "продал донат-авто " .. tostring(carName) .. " [" .. tostring(carPlate) .. "]", nil, cash)
		end
	else
		local cash = math.max(math.Round(tonumber(car.refundprice) or 0), 0)
		table.remove(cars, idx)
		McCD.SaveCars(ply, cars)
		if cash > 0 then
			ply:addMoney(cash)
		end
		DarkRP.log("money", ply, nil, "продал авто " .. tostring(carName) .. " [" .. tostring(carPlate) .. "]", nil, cash)
	end

	DarkRP.notify(ply, 0, 4, "Вы продали " .. tostring(carName))
end

-- 3: Конфигуратор / тюнинг автомобиля в гараже
Actions[3] = function(ply)
	local idx = math.floor(tonumber(net.ReadFloat()) or 0)
	local kind = net.ReadString()

	if not canUseDealership(ply) then return end

	local cars = ply:LoadCars()
	local car = cars[idx]
	if not car then return end

	if car.wcitimer and car.wcitimer > os.time() then return end
	if isSpecificCarSpawned(car.uniqueid) then
		DarkRP.notify(ply, 1, 4, "Сначала уберите автомобиль в гараж")
		return
	end

	local carShop = McCD.Cars[car.entity]
	if not carShop then return end

	local changed = false

	if kind == "color" then
		local colIdx = net.ReadUInt(16)
		local entry = McCD.Config.TuneColors[colIdx]
		if not entry or not IsColor(entry[1]) then return end
		if not payCash(ply, entry[2]) then return end
		car.color = Color(entry[1].r, entry[1].g, entry[1].b)
		changed = true

	elseif kind == "skin" then
		local skin = math.floor(tonumber(net.ReadFloat()) or 0)
		if car.noskin or skin < 0 or skin > 31 then return end
		if car.allowed_skins and not car.allowed_skins[skin] then return end
		if not payCash(ply, McCD.Config.CarSkinPrice or 0) then return end
		car.skin = skin
		changed = true

	elseif kind == "skin_pack" then
		local pack = net.ReadString()
		if not istable(carShop.skins_pack) then return end
		if pack == "" then
			car.skin_pack = nil
			changed = true
		elseif carShop.skins_pack[pack] then
			if not (MQS and MQS.GetSData and MQS.GetSData(ply, pack)) then return end
			car.skin_pack = pack
			changed = true
		end

	elseif kind == "unlockgbs" then
		if not carShop.cantune or car.unlockedbg then return end
		if not payCredits(ply, UNLOCK_BG_CREDITS) then return end
		car.unlockedbg = true
		changed = true

	elseif kind == "bodygroups" then
		local rawBg = net.ReadTable()
		net.ReadFloat() -- клиентское число изменений игнорируем, считаем на сервере
		if not carShop.cantune or not car.unlockedbg or not istable(rawBg) then return end

		local current = istable(car.bodygroups) and car.bodygroups or {}
		local nextBg = table.Copy(current)
		local diffCount = 0

		for k, v in pairs(rawBg) do
			local bgId = tonumber(k) and math.floor(tonumber(k)) or nil
			local bgVal = tonumber(v) and math.floor(tonumber(v)) or nil
			local validRange = bgId and bgVal and bgId >= 0 and bgId <= 31 and bgVal >= 0 and bgVal <= 16
			local blocked = validRange and ((car.baned_bg and car.baned_bg[bgId]) or (car.baned_bgs and car.baned_bgs[bgId] and car.baned_bgs[bgId][bgVal]))

			if validRange and not blocked then
				local prevVal = tonumber(current[bgId]) or 0
				if prevVal ~= bgVal then
					diffCount = diffCount + 1
				end
				nextBg[bgId] = bgVal
			end
		end

		if diffCount < 1 then return end
		local price = diffCount * (tonumber(McCD.Config.BodyGroupPrice) or 950)
		if not payCash(ply, price) then return end

		car.bodygroups = nextBg
		changed = true

	elseif kind == "nitro" then
		local lvl = math.floor(tonumber(net.ReadFloat()) or 0)
		local price = McCD.Config.Nitro[lvl]
		if car.tuneblock or price == nil or (car.nitro or 0) == lvl then return end
		if not payCash(ply, price) then return end
		car.nitro = lvl
		changed = true

	elseif kind == "breaks" then
		local lvl = math.floor(tonumber(net.ReadFloat()) or 0)
		local price = McCD.Config.Breaks[lvl]
		if car.tuneblock or price == nil or (car.breaks or 0) == lvl then return end
		if not payCash(ply, price) then return end
		car.breaks = lvl
		changed = true

	elseif kind == "suspension" then
		local sIdx = math.floor(tonumber(net.ReadFloat()) or 0)
		local sus = McCD.Config.Suspension[sIdx]
		if not sus or tonumber(car.suspension or 0) == sus[1] then return end
		if not payCash(ply, sus[3]) then return end
		car.suspension = sus[1]
		changed = true

	elseif kind == "horn" then
		local hIdx = math.floor(tonumber(net.ReadFloat()) or 0)
		local hCfg = McCD.Config.Horns[hIdx]
		if not hCfg or (car.horn or 0) == hIdx then return end
		if not payCash(ply, hCfg[3]) then return end
		car.horn = hIdx
		changed = true

	elseif kind == "smoke" then
		local smIdx = math.floor(tonumber(net.ReadFloat()) or 0)
		local smCfg = McCD.Config.Smoke[smIdx]
		if not smCfg or (car.smoke or 0) == smIdx then return end
		if not payCash(ply, McCD.Config.TireSmokePrice or 10000) then return end
		car.smoke = smIdx
		changed = true

	elseif kind == "neon" then
		local nIdx = math.floor(tonumber(net.ReadFloat()) or 0)
		local nCfg = McCD.Config.Neon[nIdx]
		if car.tuneblock or not nCfg or (car.neon or 0) == nIdx then return end
		if not payCredits(ply, McCD.Config.NeonPrice or 500) then return end
		car.neon = nIdx
		changed = true

	elseif kind == "plate_gen" then
		if car.lpcd and car.lpcd > os.time() then return end
		if not payCash(ply, McCD.Config.RandomPlate or 5000) then return end
		car.uniqueid = McCD.GenerateUniquePlate(ply:SteamID() .. "_regen")
		car.lpcd = os.time() + (tonumber(McCD.Config.CoolDown) or 21600)
		changed = true

	elseif kind == "plates" then
		local pIdx = math.floor(tonumber(net.ReadFloat()) or 0)
		local pCfg = McCD.Config.Plates[pIdx]
		if not pCfg or (car.plates or 0) == pIdx then return end
		local credCost = pIdx == 0 and 0 or (tonumber(pCfg[3]) or 0)
		if not payCredits(ply, credCost) then return end
		car.plates = pIdx
		changed = true
	end

	if changed then
		McCD.SaveCars(ply, cars)
		McCD.SendGarageUpdate(ply, idx)
	end
end

-- 4: Вывезти автомобиль из гаража на стоянку
Actions[4] = function(ply)
	local idx = net.ReadUInt(16)
	if not canUseDealership(ply) then return end

	if IsValid(getActiveVehicle(ply)) then
		DarkRP.notify(ply, 1, 4, "У вас уже вывезен автомобиль из гаража")
		return
	end

	local cars = ply:LoadCars()
	local car = cars[idx]
	if not car then return end

	if car.wcitimer and car.wcitimer > os.time() then
		DarkRP.notify(ply, 1, 4, "Автомобиль потерян — подождите, пока его вернут в гараж")
		return
	end

	if isSpecificCarSpawned(car.uniqueid) then
		DarkRP.notify(ply, 1, 4, "Этот автомобиль уже находится на улице")
		return
	end

	local spawnPos, spawnAng, pad = findFreeSpawnSpot(ply)
	if not spawnPos and not IsValid(pad) then
		DarkRP.notify(ply, 1, 4, "Все парковочные места у автосалона сейчас заняты")
		return
	end

	local fee = McCD.GetSpawnFee(car, tobool(car.wci))
	if not payCash(ply, fee) then return end

	local veh
	if IsValid(pad) then
		veh = pad:SpawnVehicle(car.entity)
	else
		veh = simfphys.SpawnVehicleSimple(car.entity, spawnPos, spawnAng)
	end

	if not IsValid(veh) then
		ply:addMoney(fee)
		DarkRP.notify(ply, 1, 4, "Не удалось вывезти автомобиль")
		return
	end

	if car.wci then
		car.wci = nil
		car.wcitimer = nil
		car.saved_state = nil
	end

	McCD.StampCharacterOwner(ply, car)
	McCD.SaveCars(ply, cars)

	local sid = ply:SteamID()
	McCD.ActiveVehicles[sid] = veh

	veh.Owner = ply
	veh.EntityOwner = ply
	veh.McCD_OwnerSID = sid
	veh.McCD_CarData = car
	veh.McCD_CarDataId = idx
	veh.McCD_UniqueId = car.uniqueid
	veh:SetNWString("McCD.UniqueId", car.uniqueid)

	if isfunction(veh.keysOwn) then
		veh:keysOwn(ply)
	else
		simfphys.SetOwner(ply, veh)
	end

	local carShop = McCD.Cars[car.entity]
	applyTuningAndState(veh, car, carShop)

	-- Повторная синхронизация после отложенной инициализации шасси и номеров (0.12с)
	timer.Simple(0.15, function()
		if IsValid(veh) then
			applyTuningAndState(veh, car, carShop)
		end
	end)
end

-- 5: Убрать личный автомобиль обратно в гараж
Actions[5] = function(ply)
	if not canUseDealership(ply) then return end

	local veh = getActiveVehicle(ply)
	if not IsValid(veh) then
		DarkRP.notify(ply, 1, 4, "У вас нет вывезенного автомобиля")
		return
	end

	if veh:OnFire() or veh._destroyed then
		DarkRP.notify(ply, 1, 4, "Горящий или разрушенный автомобиль нельзя убрать в гараж")
		return
	end

	if not isCarInReturnZone(ply, veh) then
		DarkRP.notify(ply, 1, 4, "Припаркуйте автомобиль на стоянке у автосалона")
		return
	end

	McCD.CaptureVehicleState(veh)
	veh._storedCleanly = true
	ejectAllOccupants(veh)
	veh:Remove()

	McCD.ActiveVehicles[ply:SteamID()] = nil
	DarkRP.notify(ply, 0, 4, "Автомобиль убран в гараж")
end

net.Receive("McCD.Msg", function(_, ply)
	if DarkRP.NetDelay(ply, 0.2) then return end

	local op = net.ReadUInt(3)
	local fn = Actions[op]
	if fn then
		fn(ply)
	end
end)

--[[---------------------------------------------------------------------------
	Установка предмета "Радио (от машины)" (spawned_junk: car_radio) в авто
---------------------------------------------------------------------------]]
function McCD.InstallCarRadioOnVehicle(veh, itemEnt, installer)
	if not IsValid(veh) or not veh.IsSimfphyscar or veh._destroyed then return false end
	if not IsValid(itemEnt) or itemEnt.McINVTaken then return false end
	if itemEnt:GetClass() ~= "spawned_junk" or not itemEnt.Geteclass or itemEnt:Geteclass() ~= "car_radio" then
		return false
	end

	if veh:GetIsVehicleLocked() then
		if IsValid(installer) then
			DarkRP.notify(installer, 1, 4, "Сначала откройте автомобиль")
		end
		return false
	end

	if veh:GetNWBool("MccD.Radio") then
		if IsValid(installer) then
			DarkRP.notify(installer, 1, 4, "В этом автомобиле уже установлена автомагнитола")
		end
		return false
	end

	itemEnt.McINVTaken = true
	itemEnt:Remove()

	veh:SetNWBool("MccD.Radio", true)
	veh:SetNW2Float("radio_vol", 0.3)
	veh:EmitSound("mc_cardealer/fix.wav", 70, 100)

	if veh.McCD_OwnerSID and veh.McCD_CarDataId then
		McCD.AddCarParameter(veh.McCD_OwnerSID, veh.McCD_CarDataId, {radio = true}, veh)
	end

	if IsValid(installer) then
		DarkRP.notify(installer, 0, 4, "Автомагнитола установлена в автомобиль")
	end

	return true
end

function McCD.TryInstallCarRadio(ply, itemEnt)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
	if isfunction(ply.IsFreeman) and not ply:IsFreeman() then return false end
	if not IsValid(itemEnt) or itemEnt:GetClass() ~= "spawned_junk" then return false end
	if not itemEnt.Geteclass or itemEnt:Geteclass() ~= "car_radio" then return false end

	local refPos = itemEnt:GetPos()
	if refPos:DistToSqr(ply:GetPos()) > (130 * 130) then return false end

	local bestVeh, bestDist = nil, RADIO_INSTALL_DIST_SQR
	for _, veh in ipairs(ents.FindByClass("gmod_sent_vehicle_fphysics_base")) do
		if IsValid(veh) and not veh._destroyed then
			local d = veh:NearestPoint(refPos):DistToSqr(refPos)
			if d <= bestDist then
				bestDist = d
				bestVeh = veh
			end
		end
	end

	if not IsValid(bestVeh) then return false end
	return McCD.InstallCarRadioOnVehicle(bestVeh, itemEnt, ply)
end

--[[---------------------------------------------------------------------------
	Жизненный цикл личных машин: взрыв (wci), удаление, выход владельца
---------------------------------------------------------------------------]]
hook.Add("simfphys_OnDestroyed", "McCD.VehicleDestroyed", function(veh)
	if not IsValid(veh) or not veh.McCD_OwnerSID or not veh.McCD_CarDataId then return end

	McCD.AddCarParameter(veh.McCD_OwnerSID, veh.McCD_CarDataId, {
		wci = true,
		radio = false,
		wcitimer = os.time() + DESTROY_RETURN_COOLDOWN,
	}, veh)

	McCD.ActiveVehicles[veh.McCD_OwnerSID] = nil
end)

hook.Add("EntityRemoved", "McCD.TrackRemovedVehicle", function(ent)
	if not IsValid(ent) or ent:GetClass() ~= "gmod_sent_vehicle_fphysics_base" then return end

	local sid = ent.McCD_OwnerSID
	if not sid then return end

	if not ent._storedCleanly and not ent._destroyed and not ent._chopped then
		McCD.CaptureVehicleState(ent)
	end

	if McCD.ActiveVehicles[sid] == ent then
		McCD.ActiveVehicles[sid] = nil
	end
end)

hook.Add("PlayerDisconnected", "McCD.OwnerDisconnected", function(ply)
	local sid = ply:SteamID()
	local veh = sid and McCD.ActiveVehicles[sid]
	if not IsValid(veh) then return end

	-- Сохраняем топливо, урон и багажник сразу; сама машина убирается через 120 с,
	-- если её не угнали и не сдали Рамону на разборку (ChopShop)
	McCD.CaptureVehicleState(veh)

	timer.Create("McCD.DisconnectCleanup_" .. sid, 120, 1, function()
		if IsValid(player.GetBySteamID(sid)) then return end
		if not IsValid(veh) or veh._destroyed or veh._chopped then return end

		if IsValid(veh.DriverSeat) and IsValid(veh.DriverSeat:GetDriver()) then return end
		if istable(veh.pSeat) then
			for i = 1, #veh.pSeat do
				if IsValid(veh.pSeat[i]) and IsValid(veh.pSeat[i]:GetDriver()) then return end
			end
		end

		McCD.CaptureVehicleState(veh)
		veh._storedCleanly = true
		veh:Remove()
	end)
end)

hook.Add("PlayerInitialSpawn", "McCD.CancelDisconnectCleanup", function(ply)
	if not IsValid(ply) or ply:IsBot() then return end
	local sid = ply:SteamID()
	timer.Remove("McCD.DisconnectCleanup_" .. sid)

	local veh = McCD.ActiveVehicles[sid]
	if IsValid(veh) then
		veh.Owner = ply
		veh.EntityOwner = ply
		if isfunction(veh.keysOwn) then
			veh:keysOwn(ply)
		end
	end
end)
