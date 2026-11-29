--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Кассы, экран регистрации оружия, оптовая сдача и кран механика - сервер
---------------------------------------------------------------------------]]

util.AddNetworkString("McINV.BuyFromEnt")
util.AddNetworkString("nyn_register_ctrl")
util.AddNetworkString("nyn_carparts_order")

local RANGE = 300 * 300
local SCREEN_MODEL = "models/props_c17/cashregister01a.mdl"
local DEFAULT_MODEL = "models/props_wasteland/controlroom_storagecloset001a.mdl"
local DEFAULT_SPACE = 30
local MAX_MARKUP = 2
local MAX_NAME = 20
local MAX_NET = 60000
local MAX_ID = 32
local CAR_SCAN = 1500
local CAR_CLASS = "gmod_sent_vehicle_fphysics_base"
local PART_GAP = 25
local BULK_BUYER_GAP = 5

local CAR_PARTS = {
	parts_hull = false,
	parts_engine = false,
	parts_glass = false,
	parts_battery = true,
}

-- Кулдаун оптовой сдачи привязан к владельцу на сервере (переустановка кассы не сбрасывает таймер)
local nyn_bulkCooldowns = {}

local function finite(v)
	return isnumber(v) and v == v and v ~= math.huge and v ~= -math.huge
end

local function near(ply, ent)
	return IsValid(ply) and IsValid(ent) and ent:GetPos():DistToSqr(ply:GetPos()) <= RANGE
end

local function resolveBase(ent)
	if not IsValid(ent) then return nil end
	if ent:GetClass() == "register_screen" and ent.Getbase_ent then
		ent = ent:Getbase_ent()
	end
	return ent
end

local function isRegister(ent)
	return IsValid(ent) and ent.McINVRegister == true and istable(ent.inv)
end

local function markupOf(base)
	local markup = tonumber(base:GetCustomPrice())
	return finite(markup) and math.Clamp(markup, 0, MAX_MARKUP) or 0
end

local function ownerKey(ply)
	if not IsValid(ply) then return nil end
	if DarkRP and DarkRP.GetPlayerUID then
		local uid = DarkRP.GetPlayerUID(ply)
		if uid then return tostring(uid) end
	end
	return tostring(ply:SteamID64() or ply:SteamID() or ply:EntIndex())
end

local function isItemSpoiled(typeId, item, def)
	if typeId == INV_FOOD then
		local mt = tonumber(item.mt)
		local btime = istable(def) and tonumber(def.btime)
		if mt and btime and (mt + btime * 5 < os.time()) then
			return true
		end
		if istable(item.dt) then
			local fresh = tonumber(item.dt.fresh)
			if fresh and fresh > 0 and fresh < os.time() then
				return true
			end
		end
	end
	if item.class == "ice_bag" and tonumber(item.mt) and tonumber(item.mt) < os.time() then
		return true
	end
	return false
end

local function calcBulkUnitRaw(typeId, item, data)
	if not istable(data) or data.noresell then return nil end
	local raw = tonumber(data.price) or 0
	if raw <= 0 then return nil end

	if data.w_price and tonumber(item.weight) then
		raw = raw * math.max(tonumber(item.weight), 0)
	end

	if istable(item.dt) and tonumber(item.dt.uses) and tonumber(data.uses) and tonumber(data.uses) > 0 then
		raw = raw * math.Clamp(tonumber(item.dt.uses) / tonumber(data.uses), 0, 1)
	end

	return raw > 0 and raw or nil
end

local function nyn_calcBulkSummary(ply, base)
	local key = ownerKey(ply)
	local cdLeft = key and math.max(0, math.ceil((nyn_bulkCooldowns[key] or 0) - CurTime())) or 0
	local sales = (base.GetRecentSales and base:GetRecentSales()) or 0
	local mult = (base.GetBulkSellMult and base:GetBulkSellMult(sales)) or (tonumber(base.BulkSellBase) or 0.95)

	local rawSum = 0
	local validCount = 0
	local spoiledCount = 0
	local sellableSlots = {}

	if istable(base.SellTypes) and istable(base.inv) then
		for typeId, allowed in pairs(base.SellTypes) do
			if allowed and istable(base.inv[typeId]) then
				for slotId, item in pairs(base.inv[typeId]) do
					if istable(item) and isstring(item.class) then
						local def = McINV.GetItem(typeId, item.class)
						if isItemSpoiled(typeId, item, def) then
							spoiledCount = spoiledCount + 1
						else
							local unitRaw = calcBulkUnitRaw(typeId, item, def)
							if unitRaw then
								rawSum = rawSum + unitRaw
								validCount = validCount + 1
								sellableSlots[#sellableSlots + 1] = {typeId = typeId, slotId = slotId}
							end
						end
					end
				end
			end
		end
	end

	local totalPayout = math.max(0, math.Round(rawSum * mult))

	return {
		cd = math.Clamp(cdLeft, 0, 65535),
		total = math.Clamp(totalPayout, 0, 2147483647),
		count = math.Clamp(validCount, 0, 65535),
		sales = math.Clamp(sales, 0, 65535),
		spoiled = math.Clamp(spoiledCount, 0, 65535),
		slots = sellableSlots,
	}
end

local function shopData(base)
	local inv = {}

	for type, list in pairs(base.inv) do
		inv[type] = base.SellTypes and base.SellTypes[type] and list or {}
	end

	return DarkRP.TableCompress(inv)
end

local function canShop(ply, base)
	return IsValid(ply) and ply:IsPlayer() and ply:IsFreeman() and ply:getDarkRPVar("character") ~= nil and istable(ply.inv)
		and isRegister(base) and not base:IsOnFire() and near(ply, base)
end

local function openShop(base, ply)
	if not canShop(ply, base) then return end

	local data, len = shopData(base)
	if len > MAX_NET then return end

	ply.McINVShop = base
	base.McINVBuyers = base.McINVBuyers or {}
	base.McINVBuyers[ply] = true

	net.Start("McINV.BuyFromEnt")
		net.WriteEntity(base)
		net.WriteInt(len, 32)
		net.WriteData(data, len)
	net.Send(ply)
end

local function closeBuyers(base)
	local targets = {}

	for ply in pairs(base.McINVBuyers or {}) do
		if IsValid(ply) and ply.McINVShop == base then
			ply.McINVShop = nil
			targets[#targets + 1] = ply
		end
	end

	base.McINVBuyers = {}

	if #targets == 0 then return end

	net.Start("McINV.UpdateStorage")
		net.WriteEntity(base)
		net.WriteString("remove")
	net.Send(targets)
end

-- меню экрана: 0 управление, 1 регистрация оружия, 2 запчасти
local function openMenu(base, ply, mode)
	local screen = base:Getscreen()
	local data, len

	if mode == 1 then
		data, len = DarkRP.TableCompress(base.inv)
		if len > MAX_NET then return end
	end

	net.Start("nyn_register_ctrl")
		net.WriteEntity(base)
		net.WriteEntity(IsValid(screen) and screen or base)
		net.WriteUInt(mode, 2)

		if mode == 1 then
			net.WriteInt(len, 32)
			net.WriteData(data, len)
		elseif mode == 0 then
			local hasBulk = tobool(base.BulkSell)
			net.WriteBool(hasBulk)
			if hasBulk then
				local sum = nyn_calcBulkSummary(ply, base)
				net.WriteUInt(sum.cd, 16)
				net.WriteUInt(sum.total, 32)
				net.WriteUInt(sum.count, 16)
				net.WriteUInt(sum.sales, 16)
				net.WriteUInt(sum.spoiled, 16)
			end
		end
	net.Send(ply)
end

--[[---------------------------------------------------------------------------
	Касса и экран
---------------------------------------------------------------------------]]
function McINV.AttachScreen(base)
	if IsValid(base:Getscreen()) then return base:Getscreen() end

	local screen = ents.Create("register_screen")
	if not IsValid(screen) then return end

	local maxs = base:OBBMaxs()

	screen:SetModel(SCREEN_MODEL)
	screen:SetPos(base:LocalToWorld(Vector(maxs.x - 8, 0, maxs.z)))
	screen:SetAngles(base:GetAngles())
	screen:Spawn()
	screen:SetParent(base)
	screen:Setbase_ent(base)

	base:Setscreen(screen)

	return screen
end

function McINV.UseRegister(base, ply, screen)
	if not IsValid(base) or not IsValid(ply) or not ply:IsFreeman() or not near(ply, base) then return end

	if base:GetClass() == "workstation_car" then
		if ply:Team() == TEAM_CAR then openMenu(base, ply, 2) end
		return
	end

	if not isRegister(base) then return end

	if McINV.OwnerOf(base) == ply then
		if not screen then
			McINV.Loot(base, ply, false)
		elseif base:GetClass() == "register_gun" and not ply:KeyDown(IN_SPEED) then
			openMenu(base, ply, 1)
		else
			openMenu(base, ply, 0)
		end

		return
	end

	if base.IsUnLocked and not screen then
		McINV.Loot(base, ply, false)
		return
	end

	openShop(base, ply)
end

function McINV.SetupRegister(ENT)
	ENT.McINVOwnerOnly = true
	ENT.McINVRegister = true

	function ENT:Initialize()
		local data = DarkRP.Stations[self:GetClass()]
		local model = self:GetModel()

		if not model or model == "" then
			self:SetModel(data and data.model or DEFAULT_MODEL)
		end

		self:PhysicsInit(SOLID_VPHYSICS)
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
		self:SetUseType(SIMPLE_USE)

		local phys = self:GetPhysicsObject()
		if IsValid(phys) then
			phys:Wake()
		end

		if self:GetSpace() <= 0 then self:SetSpace(DEFAULT_SPACE) end
		if self:GetStorageName() == "" then self:SetStorageName(data and data.name or self.PrintName or "Касса") end

		local initMarkup = markupOf(self)
		self:SetCustomPrice(initMarkup)

		if self.SetSpawnTime and self:GetSpawnTime() <= 0 then
			self:SetSpawnTime(CurTime())
		end
		if self.SetMaxPrice then
			self:SetMaxPrice(math.max(self:GetMaxPrice() or 0, initMarkup))
		end

		self.inv = self.inv or McINV.NewInventory()
		self.McINVBuyers = {}
		self.nyn_buyerStamp = {}

		McINV.AttachScreen(self)
	end

	function ENT:Use(ply)
		if not IsValid(ply) or not ply:IsPlayer() then return end
		if DarkRP.UseDelay(ply, 1) then return end

		McINV.UseRegister(self, ply, false)
	end

	function ENT:OnRemove()
		local screen = self:Getscreen()
		if IsValid(screen) then screen:Remove() end

		closeBuyers(self)
	end

	function ENT:OnInventoryChanged()
		local targets = {}

		for ply in pairs(self.McINVBuyers or {}) do
			if not IsValid(ply) or ply.McINVShop ~= self then
				self.McINVBuyers[ply] = nil
			elseif near(ply, self) then
				targets[#targets + 1] = ply
			end
		end

		if #targets == 0 then return end

		local data, len = shopData(self)
		if len > MAX_NET then return end

		net.Start("McINV.UpdateStorage")
			net.WriteEntity(self)
			net.WriteString("none")
			net.WriteUInt(len, 32)
			net.WriteData(data, len)
		net.Send(targets)
	end
end

--[[---------------------------------------------------------------------------
	Покупка
---------------------------------------------------------------------------]]
net.Receive("McINV.BuyFromEnt", function(_, ply)
	if not IsValid(ply) or DarkRP.NetDelay(ply, 0.3) then return end

	local base = net.ReadEntity()
	local type = net.ReadString()
	local id = net.ReadInt(16)

	if not canShop(ply, base) or ply.McINVShop ~= base then return end
	if not base.SellTypes or not base.SellTypes[type] or not istable(base.inv[type]) then return end

	local item = base.inv[type][id]
	if not istable(item) then return end

	local data = McINV.GetItem(type, item.class)
	if not data or data.noresell then return end

	local owner = McINV.OwnerOf(base)
	if not IsValid(owner) or owner == ply then return end

	local price, tax = McINV.Tax(tonumber(data.price) or 0, type, item)
	local total = math.Round(math.max(price + price * markupOf(base), 1))
	tax = math.Clamp(math.Round(tonumber(tax) or 0), 0, total)

	if not ply:HaveSpace(McINV.GetWeight(item, type, item.class)) or not ply:canAfford(total) then return end

	local taken = base:RemoveItem(type, id)
	if not taken then return end

	if not ply:AddItem(type, taken) then
		base:AddItem(type, taken)
		return
	end

	ply:addMoney(-total)
	Slawer.Mayor:AddFunds(tax)
	owner:addMoney(total - tax)

	if base.BulkSell and base.AddBulkSale then
		base.nyn_buyerStamp = base.nyn_buyerStamp or {}
		local bKey = ownerKey(ply)
		if bKey and (base.nyn_buyerStamp[bKey] or 0) <= CurTime() then
			base.nyn_buyerStamp[bKey] = CurTime() + BULK_BUYER_GAP
			base:AddBulkSale()
		end
	end

	DarkRP.log("money", ply, owner, "купил в кассе " .. McINV.prt(taken, type) .. " за $" .. total, nil, tax, base)
end)

--[[---------------------------------------------------------------------------
	Экран: управление, оптовая сдача и регистрация оружия
---------------------------------------------------------------------------]]
local function cleanName(name)
	if not isstring(name) or not utf8.len(name) then return nil end

	name = string.Trim((string.gsub(name, "%c", "")))
	if name == "" then return nil end

	if utf8.len(name) > MAX_NAME then name = utf8.sub(name, 1, MAX_NAME) end

	return name
end

local AUTO_PISTOL_ATT = {
	attachment_vm_pi_mike9_barauto_diamatti = true,
	att_vm_pi_golf18_slide = true,
	attachment_vm_pi_mike_barauto = true,
}

local function canRegisterGun(item)
	if DarkRP.SingleWep.RifleWeps[item.class] or item.class == "mwb_93r" then return false end

	for _, att in pairs(istable(item.att_saved) and item.att_saved or {}) do
		if istable(att) and att.m_Index ~= nil and AUTO_PISTOL_ATT[att.m_Index] then return false end
	end

	return true
end

McINV.CanRegisterGun = canRegisterGun

local function saveRegister(ply, rawEnt, name, markup)
	local base = resolveBase(rawEnt)
	if not isRegister(base) or McINV.OwnerOf(base) ~= ply or not near(ply, base) then return end
	if not finite(markup) then return end

	local clamped = math.Round(math.Clamp(markup, 0, MAX_MARKUP), 2)
	local station = DarkRP.Stations[base:GetClass()]

	base:SetStorageName(cleanName(name) or (station and station.name) or base.PrintName or "Касса")
	base:SetCustomPrice(clamped)

	if base.SetMaxPrice and base.GetMaxPrice then
		base:SetMaxPrice(math.max(tonumber(base:GetMaxPrice()) or 0, clamped))
	end

	closeBuyers(base)
end

local function nyn_sellWholesale(ply, rawEnt)
	local base = resolveBase(rawEnt)
	if not isRegister(base) or not base.BulkSell then return end
	if McINV.OwnerOf(base) ~= ply or not near(ply, base) then return end
	if base:IsOnFire() or ply:getDarkRPVar("character") == nil then return end

	local minAge = tonumber(base.BulkSellMinAge) or (45 * 60)
	local spawnAt = (base.GetSpawnTime and tonumber(base:GetSpawnTime())) or 0
	if spawnAt <= 0 or (CurTime() - spawnAt) < minAge then
		DarkRP.notify(ply, 1, 4, "Касса ещё не проработала 45 минут.")
		return
	end

	local key = ownerKey(ply)
	if not key then return end
	if (nyn_bulkCooldowns[key] or 0) > CurTime() then
		DarkRP.notify(ply, 1, 4, "Оптовая сдача ещё недоступна по таймеру.")
		return
	end

	local summary = nyn_calcBulkSummary(ply, base)
	if summary.count <= 0 or summary.total <= 0 then
		DarkRP.notify(ply, 1, 4, "В кассе нет годного товара для оптовой сдачи.")
		return
	end

	-- Идем с конца индексов по каждому типу, чтобы table.remove в RemoveItem не сдвигал оставшиеся слоты
	table.sort(summary.slots, function(a, b)
		if a.typeId == b.typeId then
			return (tonumber(a.slotId) or 0) > (tonumber(b.slotId) or 0)
		end
		return tostring(a.typeId) < tostring(b.typeId)
	end)

	local removedCount = 0
	local paidRaw = 0
	local sales = (base.GetRecentSales and base:GetRecentSales()) or 0
	local mult = (base.GetBulkSellMult and base:GetBulkSellMult(sales)) or (tonumber(base.BulkSellBase) or 0.95)

	for _, s in ipairs(summary.slots) do
		local slotTbl = base.inv[s.typeId]
		local it = istable(slotTbl) and slotTbl[s.slotId]
		if istable(it) then
			local def = McINV.GetItem(s.typeId, it.class)
			if not isItemSpoiled(s.typeId, it, def) then
				local unitRaw = calcBulkUnitRaw(s.typeId, it, def)
				if unitRaw then
					local taken = base.RemoveItem and base:RemoveItem(s.typeId, s.slotId)
					if not taken and istable(slotTbl) then
						taken = slotTbl[s.slotId]
						slotTbl[s.slotId] = nil
					end
					if taken then
						removedCount = removedCount + 1
						paidRaw = paidRaw + unitRaw
					end
				end
			end
		end
	end

	if removedCount <= 0 or paidRaw <= 0 then return end

	local finalPayout = math.max(1, math.Round(paidRaw * mult))
	local cdDuration = tonumber(base.BulkSellCooldown) or (3 * 3600)
	nyn_bulkCooldowns[key] = CurTime() + cdDuration

	if McINV.ContainerChanged then
		McINV.ContainerChanged(base)
	end
	closeBuyers(base)

	ply:addMoney(finalPayout)
	DarkRP.notify(ply, 0, 5, "Оптовая партия (" .. removedCount .. " шт.) сдана за $" .. string.Comma(finalPayout))
	DarkRP.log("money", ply, nil, "сдал оптом кассу (" .. removedCount .. " шт.) за $" .. finalPayout, nil, finalPayout, base)
end

local function registerGun(ply, rawEnt, id, passid)
	local base = resolveBase(rawEnt)
	if not isRegister(base) or base:GetClass() ~= "register_gun" then return end
	if ply:Team() ~= TEAM_GUN or McINV.OwnerOf(base) ~= ply or not near(ply, base) then return end

	local item = istable(base.inv[INV_WEAPON]) and base.inv[INV_WEAPON][id]
	if not istable(item) or not DarkRP.SingleWep.FireArms[item.class] then return end

	if item.register == false then return end
	if istable(item.register) and tostring(item.register.passid) ~= tostring(DarkRP.CharacterID(ply)) then return end
	if not canRegisterGun(item) then return end

	local target = DarkRP.findBYPassID(string.Trim(string.sub(passid, 1, MAX_ID)))
	if not IsValid(target) or target:getDarkRPVar("character") == nil then return end

	local fee = math.max(math.Round(tonumber(McINV.WeaponTax(item)) or 0), 0)
	if not ply:canAfford(fee) then return end

	local passTo = tostring(DarkRP.CharacterID(target))
	local serial = istable(item.register) and item.register.id

	if serial ~= nil and DarkRP.GunRegister(serial, item.class, passTo) then
		item.register = {id = tostring(serial), passid = passTo}
	else
		item.register = {id = DarkRP.NewGunSerial(item.class, passTo), passid = passTo}
	end

	item.wepid = item.wepid or (DarkRP.GenerateWepID and DarkRP.GenerateWepID() or nil)
	if DarkRP.TrackWeaponInstance and item.wepid then
		DarkRP.TrackWeaponInstance(item.wepid, item, target)
	end

	ply:addMoney(-fee)
	Slawer.Mayor:AddFunds(fee)

	McINV.ContainerChanged(base)

	DarkRP.log("property", ply, target, "зарегистрировал оружие " .. McINV.prt(item, INV_WEAPON), nil, fee, base)
end

net.Receive("nyn_register_ctrl", function(_, ply)
	if not IsValid(ply) or DarkRP.NetDelay(ply, 0.5) then return end
	if not ply:IsFreeman() then return end

	local mode = net.ReadUInt(2)

	if mode == 1 then
		local base = net.ReadEntity()
		local name = net.ReadString()
		local markup = net.ReadFloat()

		saveRegister(ply, base, name, markup)
	elseif mode == 2 then
		local base = net.ReadEntity()
		local id = net.ReadUInt(10)
		local passid = net.ReadString()

		registerGun(ply, base, id, passid)
	elseif mode == 3 then
		local base = net.ReadEntity()
		nyn_sellWholesale(ply, base)
	end
end)

--[[---------------------------------------------------------------------------
	Кран механика: заказ запчастей
---------------------------------------------------------------------------]]
local function partPos(base, ply)
	local maxs = base:OBBMaxs()
	local dir = ply:GetPos() - base:GetPos()
	dir.z = 0

	if dir:LengthSqr() < 1 then dir = base:GetForward() end
	dir:Normalize()

	return base:GetPos() + dir * (math.max(maxs.x, maxs.y) + PART_GAP) + Vector(0, 0, 16)
end

net.Receive("nyn_carparts_order", function(_, ply)
	if not IsValid(ply) or DarkRP.NetDelay(ply, 1) then return end

	local base = net.ReadEntity()
	local class = net.ReadString()
	local car = net.ReadEntity()

	if not ply:IsFreeman() or ply:Team() ~= TEAM_CAR then return end
	if not IsValid(base) or base:GetClass() ~= "workstation_car" or not near(ply, base) then return end

	local data = CAR_PARTS[class] ~= nil and DarkRP.Junk[class]
	if not data then return end

	local raw, carclass

	if CAR_PARTS[class] then
		raw = data.price
	else
		local mult = base.CarPartMult and tonumber(base.CarPartMult[class])
		if not mult or not IsValid(car) or car:GetClass() ~= CAR_CLASS then return end

		local scan = tonumber(base.CarPartScanRange) or CAR_SCAN
		if car:GetPos():DistToSqr(base:GetPos()) > scan * scan then return end

		carclass = isfunction(car.GetSpawn_List) and car:GetSpawn_List() or nil
		local cd = carclass and McCD and McCD.Cars and McCD.Cars[carclass]
		if not istable(cd) then return end

		local carprice = tonumber(cd.price)
		if carprice and cd.donate then carprice = carprice * 150 end

		raw = carprice and math.Round(carprice * mult) or data.price
	end

	local price, tax = McINV.Tax(tonumber(raw) or 0)
	price = math.Round(price)
	if price <= 0 or not ply:canAfford(price) then return end

	local ent = DarkRP.CreateJunk(class, partPos(base, ply), base:GetAngles())
	if not IsValid(ent) then return end

	if ent.CPPISetOwner then ent:CPPISetOwner(ply) end
	if ent.Setowning_ent then ent:Setowning_ent(ply) end
	ent.carclass = carclass

	ply:addMoney(-price)
	Slawer.Mayor:AddFunds(tax)

	DarkRP.log("money", ply, nil, "заказал " .. (data.name or class) .. (carclass and (" для " .. carclass) or "") .. " за $" .. price, nil, price, base)
end)
