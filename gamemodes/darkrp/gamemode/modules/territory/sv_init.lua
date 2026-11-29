--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Территории: серверная часть, JSON-хранилище и синхронизация
---------------------------------------------------------------------------]]
local TR = Territories

util.AddNetworkString("territoryEnter")
util.AddNetworkString("territoryExit")
util.AddNetworkString("territorySendInfo")
util.AddNetworkString("territoryBuy")
util.AddNetworkString("territorySell")
util.AddNetworkString("territoryAddOwner")
util.AddNetworkString("territoryRemoveOwner")
util.AddNetworkString("TerritoryOnSellAdd")

util.AddNetworkString("nyn_ter_sync")
util.AddNetworkString("nyn_ter_one")
util.AddNetworkString("nyn_ter_funcs")
util.AddNetworkString("nyn_ter_edit")

local POLL = 1
local HINT_DELAY = 0.25
local RESERVE_TIME = 600
local DOOR_PROBE = 24
local DOOR_PROBE_UP = 0.35
local BUYABLE_BONUS = 10
local MAX_EDIT_BYTES = 65536
local MAX_VERTS = 64
local MAX_SPAWNS = 16

local ALLOWED_BUY_SPAWN = {
	workstation_cook = true,
	workstation_table = true,
	workstation_guns = true,
	workstation_drugs = true,
	workstation_car = true,
	prop_physics = true,
	prop_dynamic = true,
}

local DOOR_GROUPS = {
	police = "NYPD",
	firestation = "FDNY",
}

local reserved = {}
local doorsInitialized = false

local function safeCall(fn, ...)
	local ok, err = xpcall(fn, debug.traceback, ...)
	if not ok then
		ErrorNoHalt("[RPOCULUS] Территории: " .. tostring(err) .. "\n")
	end
	return ok
end

local function finite(n)
	return isnumber(n) and n == n and n ~= math.huge and n ~= -math.huge
end

--[[---------------------------------------------------------------------------
	Границы и порядок поиска: сначала арендуемые, внутри - от меньших к большим
---------------------------------------------------------------------------]]
local ordered = {}

local function prepare()
	ordered = {}

	for name, t in pairs(Territories.list) do
		local coords = t.coords or {}
		if #coords < 3 then continue end

		local minx, miny, minz = math.huge, math.huge, math.huge
		local maxx, maxy = -math.huge, -math.huge
		local area = 0

		for i, v in ipairs(coords) do
			minx, maxx = math.min(minx, v.x), math.max(maxx, v.x)
			miny, maxy = math.min(miny, v.y), math.max(maxy, v.y)
			minz = math.min(minz, v.z)

			local n = coords[i % #coords + 1]
			area = area + v.x * n.y - n.x * v.y
		end

		t.name = t.name or name
		t.doors = t.doors or {}
		t.visitors = t.visitors or {}
		if t.buyable then t.extraOwners = t.extraOwners or {} end

		t.BoundsMin = Vector(minx, miny, minz)
		t.BoundsMax = Vector(maxx, maxy, minz + (tonumber(t.height) or 0))
		t.Area = math.abs(area) / 2

		ordered[#ordered + 1] = t
	end

	table.sort(ordered, function(a, b)
		if (a.buyable and true or false) ~= (b.buyable and true or false) then return a.buyable and true or false end
		if a.Area ~= b.Area then return a.Area < b.Area end
		return a.name < b.name
	end)
end

prepare()

local function inside(t, pos)
	local a, b = t.BoundsMin, t.BoundsMax
	if not a or not b then return t:IsInsideV(pos) end
	if pos.x < a.x or pos.x > b.x or pos.y < a.y or pos.y > b.y or pos.z < a.z or pos.z > b.z then return false end

	return t:IsInsideV(pos)
end

function Territories.Find(pos)
	for _, t in ipairs(ordered) do
		if inside(t, pos) then return t end
	end
end

--[[---------------------------------------------------------------------------
	Хранение в DATA/territories/<map>.json и сетевая синхронизация
---------------------------------------------------------------------------]]
local function jsonPath()
	return "territories/" .. string.lower(game.GetMap() or "default") .. ".json"
end

local function migrateLegacyCallbacks()
	for id, ter in pairs(TR.list) do
		if id == "shelter" and ter.onEnterSV and not istable(ter.funcs) then
			ter.funcs = {"scene_shelter"}
			ter.onEnterSV = nil
			ter.onExitSV = nil
		elseif (id == "junkyard" or id == "dumpco" or ter.printName == "Свалка") and ter.onEnterSV and not istable(ter.funcs) then
			ter.funcs = {"scene_dumpco"}
			ter.onEnterSV = nil
			ter.onExitSV = nil
		end
		if istable(ter.buySpawn) then
			for _, sp in ipairs(ter.buySpawn) do
				if istable(sp) and isfunction(sp.sf) and sp.e == "workstation_cook" and not sp.f then
					sp.f = "cafe_stove"
					sp.sf = nil
				end
			end
		end
	end
end

function TR.SaveToDisk()
	if not file.Exists("territories", "DATA") then
		file.CreateDir("territories")
	end

	local dump = {}
	for id, ter in pairs(TR.list) do
		dump[id] = TR.Serialize(ter)
	end

	file.Write(jsonPath(), util.TableToJSON(dump, true))
end

local function sendFullSync(target)
	local serialized = {}
	for id, ter in pairs(TR.list) do
		serialized[id] = TR.Serialize(ter)
	end

	local packed = TR.Pack({
		territories = serialized,
		funcs = TR.BuildFuncList(),
	})
	if not packed then return end

	local chunkSz = TR.ChunkSize or 60000
	local total = math.max(1, math.ceil(#packed / chunkSz))

	for i = 1, total do
		local slice = string.sub(packed, (i - 1) * chunkSz + 1, i * chunkSz)
		net.Start("nyn_ter_sync")
			net.WriteUInt(i, 16)
			net.WriteUInt(total, 16)
			net.WriteUInt(#slice, 32)
			net.WriteData(slice, #slice)
		if target then
			net.Send(target)
		else
			net.Broadcast()
		end
	end
end

local function sendOneTerritory(id, ter)
	net.Start("nyn_ter_one")
		net.WriteString(id)
		if ter then
			local packed = TR.Pack(TR.Serialize(ter))
			net.WriteBool(true)
			net.WriteUInt(#packed, 32)
			net.WriteData(packed, #packed)
		else
			net.WriteBool(false)
		end
	net.Broadcast()
end

local function sendFuncs(target)
	local packed = TR.Pack(TR.BuildFuncList())
	if not packed then return end
	net.Start("nyn_ter_funcs")
		net.WriteUInt(#packed, 32)
		net.WriteData(packed, #packed)
	if target then
		net.Send(target)
	else
		net.Broadcast()
	end
end

net.Receive("nyn_ter_sync", function(_, ply)
	if not IsValid(ply) or DarkRP.NetDelay(ply, 2) then return end
	sendFullSync(ply)
end)

--[[---------------------------------------------------------------------------
	Список для SkyLine
---------------------------------------------------------------------------]]
local function infoFor(ply)
	local list = {}
	local sid64 = ply:SteamID64()
	local sid = ply:SteamID()
	local CT = CurTime()

	for name, t in pairs(Territories.list) do
		if not t.buyable then continue end

		if t.masterOwner == ply then
			list[name] = {masterOwner = ply, propetytype = t.propetytype}
		elseif t:Owned() then
			if t.propetytype then list[name] = {masterOwner = t.masterOwner, propetytype = t.propetytype} end
		elseif not t.restrict or t.restrict[sid64] then
			local r = reserved[name]
			if not r or r[1] <= CT or r[2] == sid then list[name] = {} end
		end
	end

	return list
end

local function sendInfo(ply)
	net.Start("territorySendInfo")
		net.WriteTable(infoFor(ply))
	net.Send(ply)
end

function TerritoriesInfoUpdate(ply)
	if IsValid(ply) then
		if ply:IsPlayer() and not ply:IsBot() then sendInfo(ply) end
		return
	end

	for _, v in ipairs(player.GetHumans()) do
		if v.DarkRPClientReady then sendInfo(v) end
	end
end

net.Receive("territorySendInfo", function(_, ply)
	if not IsValid(ply) or DarkRP.NetDelay(ply, 1) then return end
	sendInfo(ply)
end)

hook.Add("DarkRP.PlayerLoaded", "DarkRP.Territories", function(ply)
	sendInfo(ply)
end)

--[[---------------------------------------------------------------------------
	Вход / выход и защита мирных зон (peace)
---------------------------------------------------------------------------]]
local function exitTerritory(ply)
	local t = ply.currentTerritory
	if not t then return end

	safeCall(t.OnInitialExit, t, ply)
	ply.currentTerritory = nil

	if t.visitors then t.visitors[ply:UserID()] = nil end
	if ply.TerritoryPropAllowed then safeCall(t.StripWeapons, t, ply) end

	ply.TerritoryPropAllowed = nil
end

local function enterTerritory(ply, t)
	safeCall(t.OnInitialEnter, t, ply)
	ply.currentTerritory = t
	ply.TerritoryPropAllowed = t:AllowedPropSpawn(ply) and true or false
end

local function updatePlayer(ply)
	if not IsValid(ply) then return end

	if not ply:Alive() or ply:Team() == 0 then
		exitTerritory(ply)
		return
	end

	local cur = ply.currentTerritory
	local new = Territories.Find(ply:GetPos())

	if new ~= cur then
		exitTerritory(ply)
		if new then enterTerritory(ply, new) end
		return
	end

	if not cur then return end

	local allowed = cur:AllowedPropSpawn(ply) and true or false
	if allowed == ply.TerritoryPropAllowed then return end

	ply.TerritoryPropAllowed = allowed

	if allowed then
		safeCall(cur.GiveWeapons, cur, ply)
	else
		safeCall(cur.StripWeapons, cur, ply)
	end
end

Territories.UpdatePlayer = updatePlayer

timer.Create("DarkRP.Territories", POLL, 0, function()
	for _, ply in ipairs(player.GetAll()) do
		safeCall(updatePlayer, ply)
	end
end)

net.Receive("territoryEnter", function(_, ply)
	if not IsValid(ply) or DarkRP.NetDelay(ply, HINT_DELAY) then return end
	safeCall(updatePlayer, ply)
end)

net.Receive("territoryExit", function(_, ply)
	if not IsValid(ply) or DarkRP.NetDelay(ply, HINT_DELAY) then return end
	safeCall(updatePlayer, ply)
end)

hook.Add("PlayerSpawn", "DarkRP.Territories", function(ply)
	exitTerritory(ply)
end)

hook.Add("EntityTakeDamage", "nyn_TerritoryPeace", function(target)
	if not IsValid(target) or not target:IsPlayer() then return end
	local ter = target.currentTerritory
	if ter and ter.m_type == TERRITORY_TYPE_PUBLIC and ter.peace == true and ter:IsInside(target) then
		return true
	end
end)

--[[---------------------------------------------------------------------------
	Пропы - только в своём помещении
---------------------------------------------------------------------------]]
hook.Add("PlayerSpawnProp", "DarkRP.Territories", function(ply)
	if not IsValid(ply) or checkRights(ply) then return end

	local t = ply.currentTerritory
	if t and t:AllowedPropSpawn(ply) then
		local eye = ply:EyePos()
		local tr = util.TraceLine({start = eye, endpos = eye + ply:GetAimVector() * 2048, filter = ply})
		if t:IsInsideV(tr.HitPos) then return end
	end

	return false
end)

--[[---------------------------------------------------------------------------
	Совладельцы и аренда SkyLine
---------------------------------------------------------------------------]]
local function dropCoOwner(t, ply)
	local id = ply:AccountID()
	if not id or not t.extraOwners or not t.extraOwners[id] then return false end

	t.extraOwners[id] = nil
	for _, door in ipairs(t.doors) do
		if IsValid(door) then door:removeKeysDoorOwner(ply) end
	end

	return true
end

local function addCoOwner(ply, t, target)
	if not IsValid(target) or not target:IsPlayer() or target == ply then return end
	if target:Team() == 0 then return end

	local id = target:AccountID()
	if not id or t.extraOwners[id] then return end

	if not safeCall(t.AddOwner, t, target) then return end
	DarkRP.log("property", ply, target, "добавил совладельца [" .. t.name .. "] " .. tostring(t.printName))
end

local function removeCoOwner(ply, t, target)
	if not IsValid(target) or not target:IsPlayer() or target == ply then return end

	local id = target:AccountID()
	if not id or not t.extraOwners[id] then return end

	if not safeCall(t.RemoveOwner, t, target) then return end
	DarkRP.log("property", ply, target, "убрал совладельца [" .. t.name .. "] " .. tostring(t.printName))
end

local function buyable(name)
	local t = isstring(name) and Territories:Get(name)
	return t and t.buyable and t or nil
end

net.Receive("territoryBuy", function(_, ply)
	if not IsValid(ply) then return end
	local t = buyable(net.ReadString())
	if DarkRP.NetDelay(ply, 1) or not t or ply:Team() == 0 then return end

	if t.restrict and not t.restrict[ply:SteamID64()] then return end
	if t.masterOwner == ply then return end

	if t:Owned() then
		TerritoriesInfoUpdate(ply)
		return
	end

	local r = reserved[t.name]
	if r and r[1] > CurTime() and r[2] ~= ply:SteamID() then return end

	safeCall(t.OnBuy, t, ply)

	if t.masterOwner == ply then
		reserved[t.name] = nil
		TerritoriesInfoUpdate()
	end
end)

net.Receive("territorySell", function(_, ply)
	if not IsValid(ply) then return end
	local t = buyable(net.ReadString())
	if DarkRP.NetDelay(ply, 1) or not t or not ply:IsTerritoryMasterOwner(t) then return end

	safeCall(t.OnSell, t, ply)
end)

net.Receive("territoryAddOwner", function(_, ply)
	if not IsValid(ply) then return end
	local t = buyable(net.ReadString())
	local target = net.ReadEntity()
	if DarkRP.NetDelay(ply, 1) or not t or not ply:IsTerritoryMasterOwner(t) then return end

	addCoOwner(ply, t, target)
end)

net.Receive("territoryRemoveOwner", function(_, ply)
	if not IsValid(ply) then return end
	local t = buyable(net.ReadString())
	local target = net.ReadEntity()
	if DarkRP.NetDelay(ply, 1) or not t or not ply:IsTerritoryMasterOwner(t) then return end

	removeCoOwner(ply, t, target)
end)

function Territories.DoorToggleOwn(ply, door)
	local t = door.DoorTerritory
	if not ply:IsTerritoryMasterOwner(t) then
		dropCoOwner(t, ply)
	end
end

function Territories.DoorAddOwner(ply, door, target)
	local t = door.DoorTerritory
	if not ply:IsTerritoryMasterOwner(t) then return end
	addCoOwner(ply, t, target)
end

function Territories.DoorRemoveOwner(ply, door, target)
	local t = door.DoorTerritory
	if not ply:IsTerritoryMasterOwner(t) then return end
	removeCoOwner(ply, t, target)
end

--[[---------------------------------------------------------------------------
	Выход игрока: бронь на 10 минут
---------------------------------------------------------------------------]]
local function release(ply)
	exitTerritory(ply)

	for name, t in pairs(Territories.list) do
		if not t.buyable then continue end

		if t.masterOwner == ply then
			reserved[name] = {CurTime() + RESERVE_TIME, ply:SteamID()}
			safeCall(t.keysUnOwn, t, true)
		else
			dropCoOwner(t, ply)
		end
	end
end

timer.Create("DarkRP.TerritoryReserve", 10, 0, function()
	local CT = CurTime()
	local changed = false

	for name, r in pairs(reserved) do
		if r[1] <= CT then
			reserved[name] = nil
			changed = true
		end
	end

	if changed then TerritoriesInfoUpdate() end
end)

hook.Add("PlayerDisconnected", "DarkRP.Territories", release)
hook.Add("MCR.CharacterReset", "DarkRP.Territories", exitTerritory)

--[[---------------------------------------------------------------------------
	Двери, почтовые ящики, спавн предметов и перезагрузка зон
---------------------------------------------------------------------------]]
local function territoryOfDoor(door)
	local center = door:WorldSpaceCenter()
	local size = door:OBBMaxs() - door:OBBMins()
	local side = size.x <= size.y and door:GetForward() or door:GetRight()

	side = Vector(side.x, side.y, 0)
	if side:LengthSqr() < 0.01 then side = Vector(1, 0, 0) end
	side:Normalize()
	side = side * DOOR_PROBE

	local up = Vector(0, 0, size.z * DOOR_PROBE_UP)
	local scores = {}

	for _, h in ipairs({0, 1, -1}) do
		for _, s in ipairs({0, 1, -1}) do
			local pos = center + up * h + side * s
			local weight = s == 0 and 2 or 1

			for _, t in ipairs(ordered) do
				if inside(t, pos) then scores[t] = (scores[t] or 0) + weight end
			end
		end
	end

	local best, bestScore
	for t, score in pairs(scores) do
		if t.buyable then score = score + BUYABLE_BONUS end

		if not best or score > bestScore or (score == bestScore and (t.Area < best.Area or (t.Area == best.Area and t.name < best.name))) then
			best, bestScore = t, score
		end
	end

	return best
end

Territories.DoorTerritory = territoryOfDoor

local function applyDoor(t, door)
	if t.buyable then
		if IsValid(t.masterOwner) then
			door:setKeysNonOwnable(false)
			door:keysOwn(t.masterOwner)
			door:setKeysTitle(nil)

			for _, ply in ipairs(player.GetAll()) do
				local id = ply:AccountID()
				if id and t.extraOwners[id] and ply ~= t.masterOwner then door:addKeysDoorOwner(ply) end
			end
		else
			door:setKeysNonOwnable(true)
		end
	elseif DOOR_GROUPS[t.name] then
		door:setKeysNonOwnable(false)
		door:setDoorGroup(DOOR_GROUPS[t.name])
	else
		door:setKeysNonOwnable(true)
	end

	safeCall(t.DoorAction, t, door)
end

local function spawnMailbox(t)
	if IsValid(t.MailboxEnt) then t.MailboxEnt:Remove() end
	t.MailboxEnt = nil

	local data = t.mailbox
	if not istable(data) or not isvector(data[1]) then return end

	local ent = ents.Create("mailbox")
	if not IsValid(ent) then return end

	ent:SetPos(data[1])
	ent:SetAngles(data[2] or Angle(0, 0, 0))
	ent.territory = t.name
	ent:Spawn()
	ent:Activate()

	t.MailboxEnt = ent
end

local function spawnBuyEnts(t)
	for _, ent in ipairs(t.EntTable or {}) do
		if IsValid(ent) then ent:Remove() end
	end
	t.EntTable = {}

	if t.SpawnBuyEnts then
		safeCall(t.SpawnBuyEnts, t)
	end
end

local function setupTerritory(t)
	if t.buyable and t.masterOwner ~= nil and not IsValid(t.masterOwner) then
		t.masterOwner = nil
		t.extraOwners = {}
		t.propetytype = nil
	end

	for _, door in ipairs(t.doors) do
		applyDoor(t, door)
	end

	safeCall(t.Init, t)
	spawnMailbox(t)

	if t.buyable and IsValid(t.masterOwner) then spawnBuyEnts(t) end
	TR.RunFunc(t, "OnLoad")
end

local function rebindAllDoors()
	for _, t in pairs(Territories.list) do
		t.doors = {}
	end

	for _, door in ipairs(ents.GetAll()) do
		if IsValid(door) and DarkRP.DoorClasses and DarkRP.DoorClasses[door:GetClass()] and door:MapCreationID() >= 0 and not DarkRP.isDoorOverridden(door) then
			door.DoorTerritory = nil
			local t = territoryOfDoor(door)
			if t then
				t.doors[#t.doors + 1] = door
				door.DoorTerritory = t
			end
		end
	end

	for _, t in ipairs(ordered) do
		safeCall(setupTerritory, t)
	end

	TerritoriesInfoUpdate()
end

function TR.LoadFromDisk()
	migrateLegacyCallbacks()

	local path = jsonPath()
	if not file.Exists(path, "DATA") then
		TR.SaveToDisk()
		prepare()
		return
	end

	local raw = file.Read(path, "DATA")
	local parsed = isstring(raw) and raw ~= "" and util.JSONToTable(raw, false, true)
	if not istable(parsed) then return end

	for id, data in pairs(parsed) do
		if isstring(id) and istable(data) then
			TR.Build(id, data)
		end
	end

	for id in pairs(TR.list) do
		if not parsed[id] then
			local old = TR.list[id]
			if old and IsValid(old.MailboxEnt) then old.MailboxEnt:Remove() end
			TR.Remove(id)
		end
	end

	prepare()
	if doorsInitialized then
		rebindAllDoors()
	end
end

hook.Add("InitPostEntity", "nyn_TerritoriesLoadJSON", function()
	TR.LoadFromDisk()
end)

hook.Add("DarkRP.SetupDoors", "DarkRP.Territories", function()
	doorsInitialized = true
	TR.LoadFromDisk()
	rebindAllDoors()
end)

hook.Add("DarkRP.DoorOverridden", "DarkRP.Territories", function(door, t)
	if not t or not t.doors then return end
	table.RemoveByValue(t.doors, door)
	door.DoorTerritory = nil
end)

hook.Add("DarkRP.DoorReset", "DarkRP.Territories", function(door)
	local t = territoryOfDoor(door)
	if not t then return end

	if not table.HasValue(t.doors, door) then t.doors[#t.doors + 1] = door end
	door.DoorTerritory = t

	applyDoor(t, door)

	if t.lockDoors == TERRITORY_DOOR_ACTION_LOCK then
		door:Fire("lock", "", 0)
	elseif t.lockDoors == TERRITORY_DOOR_ACTION_UNLOCK then
		door:Fire("unlock", "", 0)
	end

	return t
end)

--[[---------------------------------------------------------------------------
	Валидация и сохранение правок из внутриигрового редактора (только SuperAdmin)
---------------------------------------------------------------------------]]
local function cleanVec(v)
	if not isvector(v) and not istable(v) then return nil end
	local x, y, z = tonumber(v.x), tonumber(v.y), tonumber(v.z)
	if not (finite(x) and finite(y) and finite(z)) then return nil end
	return Vector(math.Clamp(x, -32768, 32768), math.Clamp(y, -32768, 32768), math.Clamp(z, -32768, 32768))
end

local function cleanAng(a)
	if not isangle(a) and not istable(a) then return nil end
	local p, y, r = tonumber(a.p), tonumber(a.y), tonumber(a.r)
	if not (finite(p) and finite(y) and finite(r)) then return nil end
	return Angle(math.Clamp(p, -180, 180), math.Clamp(y, -360, 360), math.Clamp(r, -180, 180))
end

local function cleanStr(s, maxLen)
	if not isstring(s) then return nil end
	s = string.Trim((string.gsub(s, "%c", "")))
	if s == "" then return nil end
	local subFn = (utf8 and utf8.sub) or string.sub
	return subFn(s, 1, maxLen or 128)
end

local kindLookup = {}
for _, k in ipairs(TR.Kinds) do kindLookup[k] = true end

local function sanitizeTerritoryPayload(raw)
	if not istable(raw) then return nil end

	local coords = {}
	if istable(raw.coords) then
		for i = 1, math.min(#raw.coords, MAX_VERTS) do
			local cv = cleanVec(raw.coords[i])
			if cv then coords[#coords + 1] = cv end
		end
	end
	if #coords < 3 then return nil end

	local mtype = TERRITORY_TYPE_TABLE[raw.m_type] and raw.m_type or TERRITORY_TYPE_PUBLIC
	local out = {
		m_type = mtype,
		printName = cleanStr(raw.printName, 64) or "Территория",
		printStr = cleanStr(raw.printStr, 80),
		group = cleanStr(raw.group, 64),
		terDescr = isstring(raw.terDescr) and ((utf8 and utf8.sub) or string.sub)(string.Trim(raw.terDescr), 1, 2000) or nil,
		type = (isstring(raw.type) and kindLookup[raw.type]) and raw.type or nil,
		price = math.Clamp(math.floor(tonumber(raw.price) or 150), 0, 100000000),
		height = math.Clamp(math.floor(tonumber(raw.height) or 200), 1, 32768),
		propSpawn = TERRITORY_PROPSPAWN_TABLE[raw.propSpawn] and raw.propSpawn or TERRITORY_PROPSPAWN_ALLOWED_NOONE,
		lockDoors = TERRITORY_DOOR_ACTION_TABLE[raw.lockDoors] and raw.lockDoors or TERRITORY_DOOR_ACTION_DEFAULT,
		noDoorAction = raw.noDoorAction and true or nil,
		police_zone = raw.police_zone and true or nil,
		newbie_zone = raw.newbie_zone and true or nil,
		club_zone = raw.club_zone and true or nil,
		peace = raw.peace and true or nil,
		nozone = raw.nozone and true or nil,
		city_storage = raw.city_storage and true or nil,
		gps_point = cleanVec(raw.gps_point),
		camPos = cleanVec(raw.camPos),
		camAng = cleanAng(raw.camAng),
		coords = coords,
	}

	if istable(raw.mailbox) and raw.mailbox[1] then
		local mp = cleanVec(raw.mailbox[1])
		if mp then
			out.mailbox = {mp, cleanAng(raw.mailbox[2]) or Angle(0, 0, 0)}
		end
	end

	if istable(raw.restrict) then
		local sids = {}
		local n = 0
		for k, v in pairs(raw.restrict) do
			if v and isstring(k) and #k <= 32 and n < 64 then
				sids[k] = true
				n = n + 1
			end
		end
		if n > 0 then out.restrict = sids end
	end

	if istable(raw.funcs) then
		local fns = {}
		for _, fid in ipairs(raw.funcs) do
			if isstring(fid) and TR.Funcs[fid] then
				fns[#fns + 1] = fid
			end
		end
		if #fns > 0 then out.funcs = fns end
	end

	if istable(raw.buySpawn) then
		local spawns = {}
		for i = 1, math.min(#raw.buySpawn, MAX_SPAWNS) do
			local sp = raw.buySpawn[i]
			if istable(sp) and isstring(sp.e) and ALLOWED_BUY_SPAWN[sp.e] then
				local p = cleanVec(sp.p)
				if p then
					spawns[#spawns + 1] = {
						e = sp.e,
						p = p,
						a = cleanAng(sp.a) or Angle(0, 0, 0),
						m = cleanStr(sp.m, 128),
						f = (isstring(sp.f) and TR.Funcs[sp.f]) and sp.f or nil,
					}
				end
			end
		end
		if #spawns > 0 then out.buySpawn = spawns end
	end

	return out
end

net.Receive("nyn_ter_edit", function(bitLen, ply)
	if not TR.CanEdit(ply) or DarkRP.NetDelay(ply, 0.4) then return end

	local action = net.ReadUInt(2)
	local id = string.Trim(net.ReadString() or "")
	if id == "" or #id > 64 or not string.match(id, "^[%w_%-]+$") then return end

	if action == 1 then
		local byteLen = net.ReadUInt(32)
		if byteLen <= 0 or byteLen > MAX_EDIT_BYTES or byteLen * 8 > bitLen then return end
		local raw = TR.Unpack(net.ReadData(byteLen))
		local clean = sanitizeTerritoryPayload(raw)
		if not clean then
			DarkRP.notify(ply, 1, 4, "Некорректные параметры территории.")
			return
		end

		local ter = TR.Build(id, clean)
		prepare()
		if doorsInitialized then
			rebindAllDoors()
		end
		TR.SaveToDisk()
		sendOneTerritory(id, ter)
		DarkRP.notify(ply, 0, 4, "Территория '" .. id .. "' сохранена.")
		DarkRP.log("other", ply, nil, "сохранил территорию [" .. id .. "]")
	elseif action == 2 then
		local old = TR.list[id]
		if not old then return end
		if old.buyable and IsValid(old.masterOwner) then
			safeCall(old.keysUnOwn, old)
		end
		if IsValid(old.MailboxEnt) then old.MailboxEnt:Remove() end
		for _, pl in ipairs(player.GetAll()) do
			if pl.currentTerritory == old then
				exitTerritory(pl)
			end
		end
		TR.Remove(id)
		prepare()
		if doorsInitialized then
			rebindAllDoors()
		end
		TR.SaveToDisk()
		sendOneTerritory(id, nil)
		DarkRP.notify(ply, 0, 4, "Территория '" .. id .. "' удалена.")
		DarkRP.log("other", ply, nil, "удалил территорию [" .. id .. "]")
	elseif action == 3 then
		local ter = TR.list[id]
		local center = ter and (ter.gps_point or TR.Center(ter))
		if isvector(center) then
			ply:SetPos(center + Vector(0, 0, 16))
		end
	end
end)

hook.Add("PlayerSay", "nyn_TerritoryChatCmd", function(ply, text)
	local cmd = string.lower(string.Trim(text or ""))
	if cmd == "/teredit" or cmd == "!teredit" then
		if TR.CanEdit(ply) then
			ply:ConCommand("rpoculus_teredit")
		end
		return ""
	end
end)

concommand.Add("territory_reload", function(ply)
	if IsValid(ply) and not TR.CanEdit(ply) then return end
	TR.LoadFromDisk()
	sendFullSync()
	print("[RPOCULUS] Территории перезагружены из " .. jsonPath())
end)

concommand.Add("territory_reload_funcs", function(ply)
	if IsValid(ply) and not TR.CanEdit(ply) then return end
	include("sv_zfuncs.lua")
	sendFuncs()
	print("[RPOCULUS] Функции территорий перезагружены")
end)
