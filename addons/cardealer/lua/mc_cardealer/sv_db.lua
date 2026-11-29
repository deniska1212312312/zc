--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Автосалон (McCD) - база данных и реестр номеров (сервер)

	Таблица mccd_cars (SQLite sv.db / MySQL через MySQLite):
	  steamid VARCHAR(32) PRIMARY KEY - SteamID аккаунта (как слоты гаража
	    car_slots в MQS, баланс Glac.Credits и McCD.LastChoper)
	  data MEDIUMTEXT                 - JSON-массив личных машин игрока

	В памяти поддерживается индекс номерных знаков McCD.PlateRegistry для:
	  - проверки уникальности новых номеров DarkRP.GenLPlate;
	  - поиска владельца по номеру во вкладке "Автотранспорт" компьютера
	    полиции (slawer_mayor/modules/policemen/sv_cars.lua, GetCarOwners).

	Публичный API (вызывается из glac, sh_config.lua, sv_init.lua):
	  PLY:LoadCars()                                -> массив машин игрока
	  McCD.LoadCarsBySteamID(steamid)               -> массив машин по SteamID
	  McCD.SaveCars(plyOrSteamID, cars)             -> запись в mccd_cars
	  McCD.AddCar(ply, class, colorId)              -> покупка / выдача машины
	  McCD.AddCarParameter(ply, id, params, veh)    -> обновление полей машины
	  McCD.GenerateUniquePlate(seed)                -> уникальный 8-значный номер
	  McCD.LookupPlate(plateStr)                    -> данные для базы N.L.R.
---------------------------------------------------------------------------]]

McCD.Cache = McCD.Cache or {}
McCD.PlateRegistry = McCD.PlateRegistry or {}

local PlayerMeta = FindMetaTable("Player")

local function dbError(err, query)
	MsgC(Color(255, 90, 0), "[McCD] SQL: " .. tostring(err) .. "\n    " .. tostring(query) .. "\n")
end

local function normalizePlateKey(plate)
	if not isstring(plate) and not isnumber(plate) then return "" end
	local s = string.upper(string.Trim(tostring(plate)))
	s = string.Replace(s, "-", "@")
	s = string.Replace(s, " ", "@")
	return s
end

McCD.NormalizePlate = normalizePlateKey

local function toColorObj(c)
	if IsColor(c) then
		return Color(c.r, c.g, c.b, c.a or 255)
	end
	if istable(c) and c.r and c.g and c.b then
		return Color(tonumber(c.r) or 255, tonumber(c.g) or 255, tonumber(c.b) or 255, tonumber(c.a) or 255)
	end
	return Color(200, 200, 200, 255)
end

local function hydrateCarEntry(raw)
	if not istable(raw) or not isstring(raw.entity) then return nil end

	local cfg = McCD.Cars[raw.entity]
	raw.name = isstring(raw.name) and raw.name ~= "" and raw.name or (cfg and cfg.name) or raw.entity
	raw.color = toColorObj(raw.color)
	raw.skin = math.max(math.floor(tonumber(raw.skin) or 0), 0)
	raw.originalprice = tonumber(raw.originalprice) or (cfg and cfg.price) or 0
	raw.donate = tobool(raw.donate ~= nil and raw.donate or (cfg and cfg.donate))
	raw.nocase = tobool(raw.nocase ~= nil and raw.nocase or (cfg and cfg.nocase))
	raw.noskin = tobool(cfg and cfg.noskin)
	raw.tuneblock = tobool(cfg and cfg.tuneblock)
	raw.fweels = cfg and cfg.fweels or raw.fweels
	raw.wheel_ang = cfg and cfg.wheel_ang or raw.wheel_ang
	raw.garage_zoom = cfg and cfg.garage_zoom or raw.garage_zoom
	raw.allowed_skins = cfg and cfg.allowed_skins or nil
	raw.baned_bg = cfg and cfg.baned_bg or nil
	raw.baned_bgs = cfg and cfg.baned_bgs or nil

	if raw.unlockedbg == nil and cfg and cfg.unlockedbg then
		raw.unlockedbg = true
	end

	local refundPct = tonumber(McCD.Config.RefundPercentage) or 70
	if not tonumber(raw.refundprice) then
		raw.refundprice = math.Round(raw.originalprice * (refundPct / 100))
	end

	if istable(raw.bodygroups) then
		local fixedBg = {}
		for k, v in pairs(raw.bodygroups) do
			local idx = tonumber(k)
			local val = tonumber(v)
			if idx and val then
				fixedBg[math.floor(idx)] = math.floor(val)
			end
		end
		raw.bodygroups = fixedBg
	elseif cfg and istable(cfg.bodygroups) then
		raw.bodygroups = table.Copy(cfg.bodygroups)
	end

	raw.nitro = math.Clamp(math.floor(tonumber(raw.nitro) or 0), 0, 3)
	raw.breaks = math.Clamp(math.floor(tonumber(raw.breaks) or 0), 0, 3)
	raw.suspension = tonumber(raw.suspension) or 0
	raw.horn = tonumber(raw.horn) and math.floor(tonumber(raw.horn)) or 0
	raw.smoke = math.Clamp(math.floor(tonumber(raw.smoke) or 0), 0, 16)
	raw.neon = math.Clamp(math.floor(tonumber(raw.neon) or 0), 0, 16)
	raw.plates = math.Clamp(math.floor(tonumber(raw.plates) or 0), 0, 3)

	if not isstring(raw.uniqueid) or raw.uniqueid == "" then
		raw.uniqueid = McCD.GenerateUniquePlate(raw.entity)
	end

	return raw
end

local function indexPlayerPlates(steamid, cars)
	for key, info in pairs(McCD.PlateRegistry) do
		if info.steamid == steamid then
			McCD.PlateRegistry[key] = nil
		end
	end

	if not istable(cars) then return end

	for idx, car in ipairs(cars) do
		if istable(car) and isstring(car.uniqueid) and car.uniqueid ~= "" then
			local key = normalizePlateKey(car.uniqueid)
			if key ~= "" then
				McCD.PlateRegistry[key] = {
					steamid = steamid,
					carIndex = idx,
					car = car,
				}
			end
		end
	end
end

function McCD.StampCharacterOwner(ply, car)
	if not IsValid(ply) or not istable(car) then return end

	car.owner_name = isfunction(ply.SteamName) and ply:SteamName() or ply:Nick()

	if ply:getDarkRPVar("character") ~= nil then
		local full = isfunction(ply.FullName) and ply:FullName() or ply:Nick()
		local parts = string.Explode(" ", tostring(full or ""))
		car.char_fname = parts[1] or ""
		car.char_sname = table.concat(parts, " ", 2) or ""
		if isfunction(DarkRP.PassId) then
			local pid = DarkRP.PassId(ply)
			if pid then
				car.passid = tostring(pid)
			end
		end
	end
end

function McCD.GenerateUniquePlate(seed)
	local baseSeed = tostring(seed or math.random(100000, 999999))
	for attempt = 1, 64 do
		local plate = isfunction(DarkRP.GenLPlate)
			and DarkRP.GenLPlate(baseSeed .. "_" .. attempt .. "_" .. math.random(1000, 9999))
			or string.format("NYC@%04d", math.random(1000, 9999))

		local key = normalizePlateKey(plate)
		if key ~= "" and not McCD.PlateRegistry[key] then
			return plate
		end
	end

	return string.format("NY%d@%04d", math.random(0, 9), math.random(1000, 9999))
end

local function decodeCarList(jsonStr)
	if not isstring(jsonStr) or jsonStr == "" then return {} end

	local parsed = util.JSONToTable(jsonStr)
	if not istable(parsed) then return {} end

	local out = {}
	for _, entry in ipairs(parsed) do
		local hydrated = hydrateCarEntry(entry)
		if hydrated then
			out[#out + 1] = hydrated
		end
	end

	return out
end

--[[---------------------------------------------------------------------------
	Инициализация таблицы mccd_cars и предзагрузка реестра номеров
---------------------------------------------------------------------------]]
local function initDatabase()
	if not MySQLite then return end

	local isMySQL = MySQLite.isMySQL and MySQLite.isMySQL()
	local textType = isMySQL and "MEDIUMTEXT" or "TEXT"

	MySQLite.query(string.format([[
		CREATE TABLE IF NOT EXISTS mccd_cars (
			steamid VARCHAR(32) NOT NULL PRIMARY KEY,
			data %s
		);
	]], textType), function()
		MySQLite.query("SELECT steamid, data FROM mccd_cars;", function(rows)
			if not istable(rows) then return end

			for _, row in ipairs(rows) do
				local sid = isstring(row.steamid) and row.steamid or nil
				if sid and sid ~= "" and not McCD.Cache[sid] then
					local cars = decodeCarList(row.data)
					McCD.Cache[sid] = cars
					indexPlayerPlates(sid, cars)
				end
			end
		end, dbError)
	end, dbError)

	McCD.DBInitialized = true
end

hook.Add("DatabaseInitialized", "McCD.DatabaseInit", initDatabase)
if MySQLite and MySQLite.isInitialized and MySQLite.isInitialized() then
	initDatabase()
end

--[[---------------------------------------------------------------------------
	Загрузка и сохранение списка машин игрока
---------------------------------------------------------------------------]]
function McCD.LoadCarsBySteamID(steamid, callback)
	if not isstring(steamid) or steamid == "" then
		if callback then callback({}) end
		return {}
	end

	if McCD.Cache[steamid] then
		if callback then callback(McCD.Cache[steamid]) end
		return McCD.Cache[steamid]
	end

	McCD.Cache[steamid] = {}

	if MySQLite and MySQLite.query then
		MySQLite.query(string.format(
			"SELECT data FROM mccd_cars WHERE steamid = %s;",
			MySQLite.SQLStr(steamid)
		), function(rows)
			local loaded = (istable(rows) and rows[1] and decodeCarList(rows[1].data)) or {}
			-- Если до ответа БД игроку уже успели выдать авто в память, не теряем его
			if McCD.Cache[steamid] and #McCD.Cache[steamid] > 0 and #loaded == 0 then
				McCD.SaveCars(steamid, McCD.Cache[steamid])
			else
				McCD.Cache[steamid] = loaded
			end

			indexPlayerPlates(steamid, McCD.Cache[steamid])

			local ply = player.GetBySteamID(steamid)
			if IsValid(ply) then
				ply.McCD_Cars = McCD.Cache[steamid]
			end

			if callback then callback(McCD.Cache[steamid]) end
		end, dbError)
	end

	return McCD.Cache[steamid]
end

function PlayerMeta:LoadCars()
	local sid = self:SteamID()
	if not sid or sid == "" then return {} end

	local cars = McCD.LoadCarsBySteamID(sid)
	self.McCD_Cars = cars
	return cars
end

function McCD.SaveCars(plyOrSteamID, cars)
	local sid = isstring(plyOrSteamID) and plyOrSteamID
		or (IsValid(plyOrSteamID) and plyOrSteamID:IsPlayer() and plyOrSteamID:SteamID())

	if not isstring(sid) or sid == "" then return false end

	cars = istable(cars) and cars or McCD.Cache[sid] or {}
	McCD.Cache[sid] = cars

	local ply = isentity(plyOrSteamID) and IsValid(plyOrSteamID) and plyOrSteamID or player.GetBySteamID(sid)
	if IsValid(ply) then
		ply.McCD_Cars = cars
	end

	indexPlayerPlates(sid, cars)

	if MySQLite and MySQLite.query then
		local json = util.TableToJSON(cars, false) or "[]"
		MySQLite.query(string.format(
			"REPLACE INTO mccd_cars(steamid, data) VALUES(%s, %s);",
			MySQLite.SQLStr(sid),
			MySQLite.SQLStr(json)
		), nil, dbError)
	end

	return true
end

hook.Add("PlayerInitialSpawn", "McCD.PreloadPlayerCars", function(ply)
	if not IsValid(ply) or ply:IsBot() then return end
	McCD.LoadCarsBySteamID(ply:SteamID())
end)

--[[---------------------------------------------------------------------------
	Подготовка клиентского представления списка машин (без тяжёлого багажника)
---------------------------------------------------------------------------]]
local SERVER_ONLY_KEYS = {
	saved_state = true,
	char_fname = true,
	char_sname = true,
	passid = true,
	owner_name = true,
}

function McCD.BuildClientCarList(cars)
	local out = {}
	if not istable(cars) then return out end

	for i, car in ipairs(cars) do
		local copy = {}
		for k, v in pairs(car) do
			if not SERVER_ONLY_KEYS[k] then
				copy[k] = v
			end
		end
		copy.color = toColorObj(car.color)
		out[i] = copy
	end

	return out
end

--[[---------------------------------------------------------------------------
	Добавление автомобиля игроку и обновление его параметров
---------------------------------------------------------------------------]]
function McCD.AddCar(ply, class, colorId)
	if not IsValid(ply) or not ply:IsPlayer() then return nil end
	if not isstring(class) then return nil end

	local cfg = McCD.Cars[class]
	if not cfg then return nil end

	local cars = ply:LoadCars()
	local palette = istable(cfg.palette) and cfg.palette or McCD.Config.CarColors
	local pickedIdx = math.Clamp(math.floor(tonumber(colorId) or math.random(#palette)), 1, #palette)
	local pickedColor = palette[pickedIdx] and palette[pickedIdx][1] or Color(200, 200, 200)

	local basePrice = tonumber(cfg.price) or 0
	local buyPrice = cfg.donate and math.Round(basePrice * (tonumber(McCD.Config.Discount) or 1)) or basePrice
	local refundPct = tonumber(McCD.Config.RefundPercentage) or 70

	local entry = hydrateCarEntry({
		entity = class,
		name = cfg.name or class,
		uniqueid = McCD.GenerateUniquePlate(ply:SteamID() .. "_" .. class),
		color = toColorObj(pickedColor),
		skin = 0,
		originalprice = basePrice,
		refundprice = math.Round(buyPrice * (refundPct / 100)),
		donate = tobool(cfg.donate),
		nocase = tobool(cfg.nocase),
		unlockedbg = tobool(cfg.unlockedbg),
		bodygroups = istable(cfg.bodygroups) and table.Copy(cfg.bodygroups) or {},
		nitro = 0,
		breaks = 0,
		suspension = 0,
		horn = 0,
		smoke = 0,
		neon = 0,
		plates = 0,
		radio = false,
	})

	McCD.StampCharacterOwner(ply, entry)

	cars[#cars + 1] = entry
	McCD.SaveCars(ply, cars)

	return #cars, entry
end

function McCD.AddCarParameter(plyOrSteamID, id, params, veh)
	if not istable(params) then return false end

	local sid = isstring(plyOrSteamID) and plyOrSteamID
		or (IsValid(plyOrSteamID) and plyOrSteamID:IsPlayer() and plyOrSteamID:SteamID())
	if not isstring(sid) or sid == "" then return false end

	local cars = McCD.LoadCarsBySteamID(sid)
	local idx = tonumber(id) and math.floor(tonumber(id)) or nil
	local car = idx and cars[idx] or nil

	-- Если до этого продали более раннюю машину и индексы сдвинулись, ищем по номеру
	if not car and IsValid(veh) and isstring(veh.McCD_UniqueId) then
		for i, c in ipairs(cars) do
			if c.uniqueid == veh.McCD_UniqueId then
				car = c
				idx = i
				veh.McCD_CarDataId = i
				break
			end
		end
	end

	if not car then return false end

	for k, v in pairs(params) do
		car[k] = v
	end

	if params.wci then
		car.saved_state = nil
		if IsValid(veh) then
			veh._chopped = true
		end
	end

	if IsValid(veh) and params.radio ~= nil then
		veh:SetNWBool("MccD.Radio", tobool(params.radio))
		if not params.radio and isfunction(veh.WCR_SetChannel) then
			veh:WCR_SetChannel(0)
		end
	end

	McCD.SaveCars(sid, cars)
	return true
end

--[[---------------------------------------------------------------------------
	Поиск автомобиля по госномеру для базы N.L.R. (полицейский компьютер)
---------------------------------------------------------------------------]]
function McCD.LookupPlate(plateInput)
	local key = normalizePlateKey(plateInput)
	if key == "" then return nil end

	local reg = McCD.PlateRegistry[key]
	if reg and istable(reg.car) then
		local car = reg.car
		local res = {
			carname = car.name or car.entity,
			number = car.uniqueid,
			owner = car.owner_name or reg.steamid,
		}

		local onlinePly = player.GetBySteamID(reg.steamid)
		if IsValid(onlinePly) and onlinePly:getDarkRPVar("character") ~= nil then
			local full = isfunction(onlinePly.FullName) and onlinePly:FullName() or onlinePly:Nick()
			local parts = string.Explode(" ", tostring(full or ""))
			res.name = parts[1] or ""
			res.sname = table.concat(parts, " ", 2) or ""
			res.plypassid = tostring((isfunction(DarkRP.PassId) and DarkRP.PassId(onlinePly)) or car.passid or "—")
		elseif isstring(car.char_fname) and car.char_fname ~= "" then
			res.name = car.char_fname
			res.sname = car.char_sname or ""
			res.plypassid = tostring(car.passid or "—")
		end

		return res
	end

	-- Поиск среди машин на карте (служебные, арендованные, квестовые)
	for _, veh in ipairs(ents.FindByClass("gmod_sent_vehicle_fphysics_base")) do
		if IsValid(veh) and isstring(veh.McCD_UniqueId) and normalizePlateKey(veh.McCD_UniqueId) == key then
			local vName = veh.VehicleTable and veh.VehicleTable.Name
				or (McCD.Cars[veh:GetSpawn_List()] and McCD.Cars[veh:GetSpawn_List()].name)
				or veh:GetSpawn_List()

			local res = {
				carname = vName,
				number = veh.McCD_UniqueId,
			}

			if veh.IsECPDVeh or (GAMEMODE and GAMEMODE.Config and GAMEMODE.Config.GovCars and GAMEMODE.Config.GovCars[veh:GetSpawn_List()]) then
				res.owner = "Муниципальный автопарк г. Нью-Йорк"
			elseif IsValid(veh.Owner) and veh.Owner:IsPlayer() and veh.Owner:getDarkRPVar("character") ~= nil then
				local parts = string.Explode(" ", tostring(veh.Owner:FullName() or ""))
				res.name = parts[1] or ""
				res.sname = table.concat(parts, " ", 2) or ""
				res.plypassid = tostring((isfunction(DarkRP.PassId) and DarkRP.PassId(veh.Owner)) or "—")
			else
				res.owner = "Не зарегистрирован"
			end

			return res
		end
	end

	return nil
end
