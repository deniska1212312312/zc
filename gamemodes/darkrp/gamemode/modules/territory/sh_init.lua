--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
if Territories then return end
Territories = Territories or {}
Territories.list = Territories.list or {}
Territories.Funcs = Territories.Funcs or {}
Territories.FuncList = Territories.FuncList or {}
Territories.ModulePath = ((GM or GAMEMODE) and (GM or GAMEMODE).FolderName or "darkrp") .. "/gamemode/modules/territory/"

local TR = Territories
local nyn_disconReserve = {}

function checkRights(ply)
	return sAdmin and sAdmin.hasPermission and sAdmin.hasPermission(ply, "propspawn") or false
end

function TR.CanEdit(ply)
	return IsValid(ply) and ply:IsSuperAdmin()
end

TERRITORY_TYPE_BUYABLE = 0
TERRITORY_TYPE_PUBLIC = 1
TERRITORY_TYPE_TEAM = 2
TERRITORY_TYPE_JOB = 3

TERRITORY_TYPE_TABLE = {
	[0] = "TERRITORY_TYPE_BUYABLE",
	[1] = "TERRITORY_TYPE_PUBLIC",
	[2] = "TERRITORY_TYPE_TEAM",
	[3] = "TERRITORY_TYPE_JOB",
}

local TER_NON_COM = {
	["apartment"] = true,
	["big_house"] = true,
	["house"] = true,
}

TERRITORY_PROPSPAWN_ALLOWED_EVERYONE = 0
TERRITORY_PROPSPAWN_ALLOWED_OWNERS = 1
TERRITORY_PROPSPAWN_ALLOWED_NOONE = 2

TERRITORY_PROPSPAWN_TABLE = {
	[0] = "TERRITORY_PROPSPAWN_ALLOWED_EVERYONE",
	[1] = "TERRITORY_PROPSPAWN_ALLOWED_OWNERS",
	[2] = "TERRITORY_PROPSPAWN_ALLOWED_NOONE",
}

TERRITORY_DOOR_ACTION_LOCK = 0
TERRITORY_DOOR_ACTION_UNLOCK = 1
TERRITORY_DOOR_ACTION_DEFAULT = 2

TERRITORY_DOOR_ACTION_TABLE = {
	[0] = "TERRITORY_DOOR_ACTION_LOCK",
	[1] = "TERRITORY_DOOR_ACTION_UNLOCK",
	[2] = "TERRITORY_DOOR_ACTION_DEFAULT",
}

function IsInPolygon(vertices, x, y, z, height)
	if not istable(vertices) or #vertices < 3 then return false end

	local intersectionCount = 0
	local x0 = vertices[#vertices].x - x
	local y0 = vertices[#vertices].y - y
	local minZ

	for i = 1, #vertices do
		if not minZ or vertices[i].z < minZ then
			minZ = vertices[i].z
		end

		local x1 = vertices[i].x - x
		local y1 = vertices[i].y - y

		if y0 > 0 and y1 <= 0 and x1 * y0 > y1 * x0 then
			intersectionCount = intersectionCount + 1
		end

		if y1 > 0 and y0 <= 0 and x0 * y1 > y0 * x1 then
			intersectionCount = intersectionCount + 1
		end

		x0 = x1
		y0 = y1
	end

	if z < minZ or z > minZ + (tonumber(height) or 0) then return false end

	return (intersectionCount % 2) == 1
end

local playerMeta = FindMetaTable("Player")

function playerMeta:IsTerritoryMasterOwner(territory)
	return territory and territory.buyable and territory.masterOwner == self
end

function playerMeta:IsTerritoryOwner(territory)
	if not territory or self:Team() == 0 then return false end
	return (territory.buyable and territory.masterOwner == self) or (territory.extraOwners and territory.extraOwners[self:AccountID()]) or false
end

setmetatable(Territories, {
	__call = function(self, name) return self:Get(name) end
})

function TR.ClassFor(t)
	if t == TERRITORY_TYPE_BUYABLE then return BuyableTerritory end
	if t == TERRITORY_TYPE_TEAM then return TeamTerritory end
	if t == TERRITORY_TYPE_JOB then return JobTerritory end
	return PublicTerritory
end

function Territories:New(name, t)
	if not TERRITORY_TYPE_TABLE[t] then
		t = TERRITORY_TYPE_PUBLIC
	end

	local obj = table.Merge({
		name = name
	}, table.Copy(TR.ClassFor(t)))

	self.list[name] = obj
	obj.type = t
	obj.m_type = t

	return obj
end

function Territories:__call(name)
	return self.list[name]
end

function Territories:Get(name)
	return self.list[name]
end

--[[---------------------------------------------------------------------------
	Функции зон и спавна предметов (sv_zfuncs.lua)
---------------------------------------------------------------------------]]
TR.FuncEvents = {"OnLoad", "OnEnter", "OnExit", "OnBuy", "OnUnOwn"}

function TR.RegisterFunc(id, data)
	if not isstring(id) or not istable(data) then return end
	data.id = id
	TR.Funcs[id] = data
end

function TR.BuildFuncList()
	local list = {}

	for id, f in pairs(TR.Funcs) do
		local hasZoneEvent = false
		for _, ev in ipairs(TR.FuncEvents) do
			if isfunction(f[ev]) then
				hasZoneEvent = true
				break
			end
		end

		list[#list + 1] = {
			id = id,
			name = f.name or id,
			desc = f.desc or "",
			zone = hasZoneEvent,
			spawn = isfunction(f.OnSpawn),
		}
	end

	if table.SortByMember then
		table.SortByMember(list, "name", true)
	end

	return list
end

function TR.RunFunc(ter, event, ...)
	if not ter or not istable(ter.funcs) then return end

	for _, fid in ipairs(ter.funcs) do
		local f = TR.Funcs[fid]
		if f and isfunction(f[event]) then
			xpcall(f[event], ErrorNoHaltWithStack or ErrorNoHalt, ter, ...)
		end
	end
end

function TR.RunSpawnFunc(fid, ent, ter)
	local f = fid and TR.Funcs[fid]
	if f and isfunction(f.OnSpawn) then
		xpcall(f.OnSpawn, ErrorNoHaltWithStack or ErrorNoHalt, ent, ter)
	end
end

--[[---------------------------------------------------------------------------
	Схема полей территорий и сериализация (data/territories/<map>.json)
---------------------------------------------------------------------------]]
TR.TypeNames = {
	[TERRITORY_TYPE_BUYABLE] = "Покупаемая",
	[TERRITORY_TYPE_PUBLIC] = "Публичная",
	[TERRITORY_TYPE_TEAM] = "Командная",
	[TERRITORY_TYPE_JOB] = "Рабочая",
}

TR.TypeOrder = {TERRITORY_TYPE_BUYABLE, TERRITORY_TYPE_PUBLIC, TERRITORY_TYPE_TEAM, TERRITORY_TYPE_JOB}

TR.PropSpawnNames = {
	{TERRITORY_PROPSPAWN_ALLOWED_EVERYONE, "Всем"},
	{TERRITORY_PROPSPAWN_ALLOWED_OWNERS, "Владельцам"},
	{TERRITORY_PROPSPAWN_ALLOWED_NOONE, "Никому"},
}

TR.DoorNames = {
	{TERRITORY_DOOR_ACTION_DEFAULT, "Не трогать"},
	{TERRITORY_DOOR_ACTION_LOCK, "Закрыть"},
	{TERRITORY_DOOR_ACTION_UNLOCK, "Открыть"},
}

TR.Kinds = {"apartment", "house", "big_house", "store", "warehouse", "workshop"}

local nyn_typeOpts = {}
for _, t in ipairs(TR.TypeOrder) do
	nyn_typeOpts[#nyn_typeOpts + 1] = {t, TR.TypeNames[t]}
end

TR.Fields = {
	{k = "m_type", t = "enum", label = "Тип", opts = nyn_typeOpts, default = TERRITORY_TYPE_PUBLIC, required = true},
	{k = "printName", t = "string", label = "Название", required = true},
	{k = "printStr", t = "string", label = "Адрес"},
	{k = "group", t = "string", label = "Группа"},
	{k = "terDescr", t = "text", label = "Описание"},
	{k = "type", t = "kind", label = "Вид недвижимости"},
	{k = "price", t = "number", label = "Цена", min = 0, max = 100000000},
	{k = "height", t = "number", label = "Высота", min = 1, max = 32768, default = 200, required = true},
	{k = "propSpawn", t = "enum", label = "Спавн пропов", opts = TR.PropSpawnNames},
	{k = "lockDoors", t = "enum", label = "Двери при загрузке", opts = TR.DoorNames},
	{k = "noDoorAction", t = "bool", label = "Не открывать двери при покупке"},
	{k = "police_zone", t = "bool", label = "Полицейская зона"},
	{k = "newbie_zone", t = "bool", label = "Охраняемая зона для новичков (< 1 дня)"},
	{k = "club_zone", t = "bool", label = "Зона клуба"},
	{k = "peace", t = "bool", label = "Без урона (только публичные)"},
	{k = "nozone", t = "bool", label = "Без осадков"},
	{k = "city_storage", t = "bool", label = "Городской склад"},
	{k = "gps_point", t = "vector"},
	{k = "camPos", t = "vector"},
	{k = "camAng", t = "angle"},
	{k = "mailbox", t = "mailbox"},
	{k = "restrict", t = "sids"},
	{k = "coords", t = "coords"},
	{k = "buySpawn", t = "spawns"},
	{k = "funcs", t = "funcs"},
}

TR.NewbieTime = 86400

local function nyn_playerPlayTime(ply)
	if sAdmin and isfunction(sAdmin.mcTime) then
		local t = tonumber(sAdmin.mcTime(ply))
		if t then return t end
	end
	if ply.getDarkRPVar then
		local t1 = tonumber(ply:getDarkRPVar("playtime"))
		if t1 then
			local t2 = tonumber(ply:getDarkRPVar("synctime")) or CurTime()
			return math.max(0, t1 + (CurTime() - t2))
		end
	end
	return 0
end

function TR.IsArrestZone(ter, ply)
	if not ter then return false end
	if ter.police_zone then return true end
	if not ter.newbie_zone or not IsValid(ply) then return false end
	return nyn_playerPlayTime(ply) < TR.NewbieTime
end

function TR.InArrestZone(ply)
	if not IsValid(ply) then return false end
	local ter = ply.currentTerritory or ply.LastTerritiry
	return ter and TR.IsArrestZone(ter, ply) and ter:IsInside(ply) or false
end

TR.FieldByKey = {}
for _, f in ipairs(TR.Fields) do
	TR.FieldByKey[f.k] = f
end

local function nyn_copyVal(v)
	return istable(v) and table.Copy(v) or v
end

function TR.Build(id, data)
	if not istable(data) then return nil end
	local mtype = TERRITORY_TYPE_TABLE[data.m_type] and data.m_type or TERRITORY_TYPE_PUBLIC
	local ter = TR.list[id]

	if not ter or ter.m_type ~= mtype then
		local old = ter
		ter = Territories:New(id, mtype)

		if old then
			ter.doors = old.doors or {}
			ter.visitors = old.visitors or {}
			ter.EntTable = old.EntTable
			ter.MailboxEnt = old.MailboxEnt
			ter.loadedScene = old.loadedScene
			if mtype == TERRITORY_TYPE_BUYABLE and old.buyable then
				ter.masterOwner = old.masterOwner
				ter.extraOwners = old.extraOwners or {}
				ter.propetytype = old.propetytype
			end

			hook.Run("TerritoryReplaced", old, ter)
		end
	end

	local base = TR.ClassFor(mtype)

	for _, f in ipairs(TR.Fields) do
		ter[f.k] = nyn_copyVal(base[f.k])
	end

	for k in pairs(ter._extra or {}) do
		ter[k] = nyn_copyVal(base[k])
	end

	ter._extra = {}

	for k, v in pairs(data) do
		if TR.FieldByKey[k] then
			ter[k] = nyn_copyVal(v)
		elseif base[k] == nil and k ~= "name" and k ~= "_extra" and not isfunction(v) then
			ter[k] = nyn_copyVal(v)
			ter._extra[k] = true
		end
	end

	ter.name = id
	ter.m_type = mtype
	ter.coords = istable(ter.coords) and ter.coords or {}
	ter.height = tonumber(ter.height) or 200
	ter.printName = ter.printName or id
	ter.type = isstring(data.type) and data.type or mtype

	return ter
end

function TR.Serialize(ter)
	local out = {}

	for _, f in ipairs(TR.Fields) do
		local v = ter[f.k]
		if f.k == "type" and not isstring(v) then continue end
		if f.k == "buySpawn" and istable(v) then
			local cleanSpawns = {}
			for _, sp in ipairs(v) do
				if istable(sp) and isstring(sp.e) then
					cleanSpawns[#cleanSpawns + 1] = {
						e = sp.e,
						p = sp.p,
						a = sp.a,
						m = sp.m,
						f = sp.f or (isfunction(sp.sf) and sp.e == "workstation_cook" and "cafe_stove" or nil),
					}
				end
			end
			if #cleanSpawns > 0 then
				out.buySpawn = cleanSpawns
			end
			continue
		end
		if v ~= nil and not isfunction(v) then
			out[f.k] = nyn_copyVal(v)
		end
	end

	for k in pairs(ter._extra or {}) do
		if ter[k] ~= nil and not isfunction(ter[k]) then
			out[k] = nyn_copyVal(ter[k])
		end
	end

	return out
end

function TR.Remove(id)
	local ter = TR.list[id]
	TR.list[id] = nil

	if ter then
		hook.Run("TerritoryRemoved", ter)
	end
end

function TR.MinZ(ter)
	local minZ
	for _, v in ipairs(ter.coords or {}) do
		if not minZ or v.z < minZ then minZ = v.z end
	end
	return minZ
end

function TR.Center(ter)
	local coords = ter and ter.coords
	local n = istable(coords) and #coords or 0
	if n == 0 then return nil end

	local sx, sy = 0, 0
	for _, v in ipairs(coords) do
		sx = sx + v.x
		sy = sy + v.y
	end

	return Vector(sx / n, sy / n, TR.MinZ(ter) or 0)
end

--[[---------------------------------------------------------------------------
	Классы территорий
---------------------------------------------------------------------------]]
local TERRITORY = {}
TERRITORY.printName = "Territory"
TERRITORY.doors = {}
TERRITORY.visitors = {}

function TERRITORY:Init()
	for _, v in pairs(self.doors) do
		if not IsValid(v) then continue end

		if self.lockDoors == TERRITORY_DOOR_ACTION_UNLOCK then
			v:Fire("unlock", "", 0)
		elseif self.lockDoors == TERRITORY_DOOR_ACTION_LOCK then
			v:Fire("lock", "", 0)
		end
	end
end

function TERRITORY:DoorAction()
end

function TERRITORY:IsInsideV(vec)
	return IsInPolygon(self.coords, vec.x, vec.y, vec.z, self.height)
end

function TERRITORY:IsInside(ent)
	if not IsValid(ent) then return false end
	local pos = ent:GetPos()
	return IsInPolygon(self.coords, pos.x, pos.y, pos.z, self.height)
end

function TERRITORY:OnInitialEnter(ply)
	ply.currentTerritory = self
	self.visitors[ply:UserID()] = true
	self:OnEnter(ply)

	if self.onEnterSV then
		self.onEnterSV(self, ply)
	end

	TR.RunFunc(self, "OnEnter", ply)
end

function TERRITORY:OnInitialExit(ply)
	ply.currentTerritory = nil
	self.visitors[ply:UserID()] = nil
	self:OnExit(ply)

	if self.onExitSV then
		self.onExitSV(self, ply)
	end

	TR.RunFunc(self, "OnExit", ply)
end

function TERRITORY:IsEmpty()
	for k in pairs(self.visitors) do
		if IsValid(Player(k)) then
			return false
		end
	end
	return true
end

function TERRITORY:OnEnter(ply)
	if self:AllowedPropSpawn(ply) then
		self:GiveWeapons(ply)
	end
	ply.LastTerritiry = self
end

function TERRITORY:OnExit(ply)
	if self:AllowedPropSpawn(ply) then
		self:StripWeapons(ply)
	end
end

function TERRITORY:StripWeapons(ply)
	if checkRights(ply) then return end
	ply:StripWeapon("weapon_physgun")
	ply:StripWeapon("gmod_tool")
end

function TERRITORY:GiveWeapons(ply)
	if checkRights(ply) then return end
	ply:Give("weapon_physgun")
	ply:Give("gmod_tool")
end

RP_TYPE = 0
RP_TYPE_ROBERRY = 1
RP_TYPE_PICKPOCKET = 2
RP_TYPE_LOCKPICK = 3
RP_TYPE_PROP_SPAWN = 4
RP_TYPE_ARREST = 5
RP_TYPE_SLUT = 6

function TERRITORY:RPAction()
	return true
end

function TERRITORY:AllowedPropSpawn(ply)
	return self.propSpawn ~= TERRITORY_PROPSPAWN_ALLOWED_NOONE
		and ((self.propSpawn == TERRITORY_PROPSPAWN_ALLOWED_OWNERS and ply:IsTerritoryOwner(self))
			or self.propSpawn == TERRITORY_PROPSPAWN_ALLOWED_EVERYONE)
end

function playerMeta:OwnedPrtCount(cur)
	if self:IsAdmin() then return 0 end

	local count = 0
	for _, v in pairs(Territories.list) do
		if self:IsTerritoryMasterOwner(v) then
			if not TER_NON_COM[cur.type] and not TER_NON_COM[v.type] then
				return 10
			end
			count = count + 1
		end
	end

	return count
end

BuyableTerritory = table.Merge({}, TERRITORY)
BuyableTerritory.price = 150
BuyableTerritory.masterOwner = nil
BuyableTerritory.isboutby = nil
BuyableTerritory.syndicate = nil
BuyableTerritory.extraOwners = {}
BuyableTerritory.buyable = true
BuyableTerritory.money = 0
BuyableTerritory.permaOwner = nil
BuyableTerritory.permaExtraOwners = {}
BuyableTerritory.warnings = 0
BuyableTerritory.propSpawn = nil

function BuyableTerritory:HasPlayersInside(except)
	for _, ply in ipairs(player.GetAll()) do
		if ply ~= except and self:IsInside(ply) then
			return true
		end
	end
	return false
end

function BuyableTerritory:CloseDoors()
	for _, v in pairs(self.doors) do
		if not IsValid(v) or not v:isDoor() then continue end
		v:Fire("Unlock", "", 0)
		v:Fire("Close", "", 0.1)
		v:Fire("Lock", "", 0.5)
	end
end

function BuyableTerritory:LockTimerName()
	return "nyn_TerritoryLock." .. tostring(self.name)
end

function BuyableTerritory:StartLockTimer()
	local name = self.name
	local tname = self:LockTimerName()

	timer.Create(tname, 60, 0, function()
		local ter = Territories.list[name]
		if not ter or not ter.buyable or ter:Owned() then
			timer.Remove(tname)
			return
		end

		if ter:HasPlayersInside() then return end

		ter:CloseDoors()
		timer.Remove(tname)
	end)
end

function BuyableTerritory:keysUnOwn(discon)
	local occupied = discon and self:HasPlayersInside(self.masterOwner)

	for _, v in pairs(self.doors) do
		if not IsValid(v) or not v:isDoor() then continue end
		v:keysUnOwn()
		v:setKeysNonOwnable(true)
		DarkRP.updateDoorData(v, "owner")
		DarkRP.updateDoorData(v, "nonOwnable")

		if occupied then
			v:Fire("Unlock", "", 0)
		end
	end

	if occupied then
		self:StartLockTimer()
	else
		timer.Remove(self:LockTimerName())
		self:CloseDoors()
	end

	if discon and IsValid(self.masterOwner) then
		nyn_disconReserve[self.name] = {CurTime() + 600, self.masterOwner:SteamID()}
	end

	self.propetytype = nil
	self.masterOwner = nil
	self.extraOwners = {}

	for k in pairs(self.visitors) do
		local vp = Player(k)
		if IsValid(vp) then
			self:StripWeapons(vp)
		end
	end

	if self.EntTable then
		for _, v in pairs(self.EntTable) do
			if IsValid(v) then
				v:Remove()
			end
		end
		self.EntTable = {}
	end

	TR.RunFunc(self, "OnUnOwn")
	TerritoriesInfoUpdate()
end

function BuyableTerritory:SetOwner(ply)
	timer.Remove(self:LockTimerName())
	self.masterOwner = ply

	for _, v in pairs(self.doors) do
		if not IsValid(v) then continue end
		v:setKeysNonOwnable(false)
		v:keysOwn(ply)
		v:setKeysTitle(nil)
		v:removeAllKeysExtraOwners()
		v:removeAllKeysAllowedToOwn()
		DarkRP.updateDoorData(v, "owner")
		DarkRP.updateDoorData(v, "nonOwnable")
		if v:GetClass() == "func_door" and not self.noDoorAction then
			v:Fire("unlock", "", 0)
			v:Fire("Open")
			v:Fire("Lock")
		end
	end
end

function BuyableTerritory:Owned()
	return self.masterOwner or self.syndicate or self.permaOwner
end

function BuyableTerritory:DoorAction()
end

function BuyableTerritory:SpawnBuyEnts()
	if not istable(self.buySpawn) then return end

	for _, v in ipairs(self.buySpawn) do
		local ent = ents.Create(v.e)
		if not IsValid(ent) then continue end

		ent:SetPos(v.p)
		ent:SetAngles(v.a)
		ent:Spawn()
		if not IsValid(ent) then continue end

		if self.EntTable then
			table.insert(self.EntTable, ent)
		else
			self.EntTable = {ent}
		end

		ent:DrawShadow(false)

		if v.m then
			ent:SetModel(v.m)
			ent:PhysicsInit(SOLID_VPHYSICS)
		end

		local phys = ent:GetPhysicsObject()
		if IsValid(phys) then
			phys:EnableMotion(false)
		end

		if isfunction(v.sf) then
			v.sf(ent, self)
		end

		if v.f then
			TR.RunSpawnFunc(v.f, ent, self)
		end
	end
end

function BuyableTerritory:OnBuy(ply)
	if self:Owned() then return end

	local price = tonumber(self.price) or 0

	if nyn_disconReserve[self.name] and nyn_disconReserve[self.name][1] > CurTime() then
		if nyn_disconReserve[self.name][2] ~= ply:SteamID() then
			return
		else
			price = 0
		end
	end

	if not ply:canAfford(price) then
		DarkRP.notify(ply, 1, 5, "У вас не хватает средств для покупки")
		return
	end

	if ply:OwnedPrtCount(self) > 2 then
		timer.Simple(math.random(5), function()
			if not IsValid(ply) then return end
			McPhone.NewMail("SkyLine Риелтор", "К сожалению, мы не смогли одобрить ваш запрос из-за ограничения лимита на недвижимость этого типа.", ply)
		end)
		return
	end

	ply:addMoney(-price)

	DarkRP.log("property", ply, nil, "купил недвижимость [" .. (self.name or "null") .. "] " .. (self.printName or "null") .. " " .. (self.printStr or "") .. " за $" .. price)
	if price > 0 then
		timer.Simple(10 + math.random(5) * 5, function()
			if not IsValid(ply) then return end
			McPhone.NewMail("SkyLine Риелтор", "Вы купили недвижимость " .. self.printName .. " за $" .. price .. ". Местоположение вашей недвижимости было добавлено к вам в GPS", ply)
			TerritoriesInfoUpdate(ply)
		end)
	else
		DarkRP.notify(ply, 0, 5, "Мы вернули ваше помещение без дополнительной платы")
	end

	self:SetOwner(ply)

	if self:IsInside(ply) then
		self:GiveWeapons(ply)
	end

	self.isboutby = ply
	self:SpawnBuyEnts()

	TR.RunFunc(self, "OnBuy", ply)
end

function BuyableTerritory:OnSell(ply)
	if not ply:IsTerritoryMasterOwner(self) then return end
	McPhone.NewMail("SkyLine Риелтор", "Вы продали недвижимость " .. self.printName .. " за $" .. self.price * 0.5 .. ".", ply)

	self.isboutby = nil
	ply:addMoney(self.price * 0.5)
	self:keysUnOwn()
	net.Start("TerritoryOnSellAdd")
	net.WriteString(self.name)
	net.Send(ply)
	TerritoriesInfoUpdate(ply)
	DarkRP.log("property", ply, nil, "продал недвижимость [" .. (self.name or "null") .. "] " .. (self.printName or "null") .. " " .. (self.printStr or "") .. " за $" .. self.price * 0.5)
end

function BuyableTerritory:AddOwner(ply)
	self.extraOwners[ply:AccountID()] = true
	if self:IsInside(ply) then
		self:OnEnter(ply)
	end

	for _, v in pairs(self.doors) do
		if IsValid(v) then v:addKeysDoorOwner(ply) end
	end

	McPhone.NewMail("SkyLine Риелтор", "Вам выдали доступ к недвижимости " .. self.printName, ply)
end

function BuyableTerritory:RemoveOwner(ply)
	if CLIENT then return end
	self.extraOwners[ply:AccountID()] = nil

	if self:IsInside(ply) then
		self:OnExit(ply)
	end

	for _, v in pairs(self.doors) do
		if IsValid(v) then v:removeKeysDoorOwner(ply) end
	end
	McPhone.NewMail("SkyLine Риелтор", "У вас забрали доступ к недвижимости " .. self.printName, ply)
end

function BuyableTerritory:RPAction(tp, ply)
	return (tp == RP_TYPE_PROP_SPAWN and ply:IsTerritoryOwner(self)) or tp ~= RP_TYPE_PROP_SPAWN
end

TeamTerritory = table.Merge({}, TERRITORY)

function TeamTerritory:DoorAction(e)
	if IsValid(e) and self.group then
		e:setDoorGroup(self.group)
	end
end

function TeamTerritory:RPAction(tp)
	return tp ~= RP_TYPE_PROP_SPAWN
end

JobTerritory = table.Merge({}, TERRITORY)

function JobTerritory:DoorAction()
end

function JobTerritory:RPAction(tp)
	return tp ~= RP_TYPE_PROP_SPAWN
end

PublicTerritory = table.Merge({}, TERRITORY)

function PublicTerritory:RPAction(tp)
	return tp == RP_TYPE_ARREST
end

function PublicTerritory:DoorAction()
end

TR.ChunkSize = 60000

function TR.Pack(tbl)
	return util.Compress(util.TableToJSON(tbl))
end

function TR.Unpack(data)
	local raw = data and util.Decompress(data, 8388608)
	return raw and util.JSONToTable(raw, false, true)
end

local mapName = string.lower(game.GetMap() or "")
local mapFile = "data/" .. mapName .. ".lua"
if file.Exists(TR.ModulePath .. mapFile, "LUA") then
	include(mapFile)
	if SERVER then
		AddCSLuaFile(mapFile)
	end
end
