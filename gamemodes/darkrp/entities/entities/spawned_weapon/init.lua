--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

util.AddNetworkString("att_data_spwaned_weapon")

local DEFAULT_MODEL = "models/weapons/w_pistol.mdl"
local REQUESTS_PER_SEC = 20
local USE_RANGE_SQR = 120 * 120
local FALLBACK_MINS = Vector(-8, -4, -2)
local FALLBACK_MAXS = Vector(8, 4, 4)

function DarkRP.EnsureWeaponPhysics(ent)
	if not IsValid(ent) then return false end

	ent:PhysicsInit(SOLID_VPHYSICS)
	ent:SetMoveType(MOVETYPE_VPHYSICS)
	ent:SetSolid(SOLID_VPHYSICS)

	local phys = ent:GetPhysicsObject()
	if not IsValid(phys) then
		local mins = isfunction(ent.OBBMins) and ent:OBBMins() or FALLBACK_MINS
		local maxs = isfunction(ent.OBBMaxs) and ent:OBBMaxs() or FALLBACK_MAXS
		local bxMin = Vector(math.min(mins.x, FALLBACK_MINS.x), math.min(mins.y, FALLBACK_MINS.y), math.min(mins.z, FALLBACK_MINS.z))
		local bxMax = Vector(math.max(maxs.x, FALLBACK_MAXS.x), math.max(maxs.y, FALLBACK_MAXS.y), math.max(maxs.z, FALLBACK_MAXS.z))

		ent:PhysicsInitBox(bxMin, bxMax)
		ent:SetMoveType(MOVETYPE_VPHYSICS)
		ent:SetSolid(SOLID_VPHYSICS)
		ent:SetCollisionBounds(bxMin, bxMax)
		phys = ent:GetPhysicsObject()
		if IsValid(phys) and phys:GetMass() < 1 then
			phys:SetMass(2)
		end
	end

	ent:SetCollisionGroup(COLLISION_GROUP_NONE)
	if ent.SetUseType then
		ent:SetUseType(SIMPLE_USE)
	end

	if IsValid(phys) then
		phys:Wake()
		return true
	end

	return false
end

-- модель, обвесы и патроны ставит тот, кто кладёт оружие на землю (DropDRPWeapon, McINV.SpawnItem)
function ENT:Initialize()
	local model = self:GetModel()

	if not model or model == "" then
		self:SetModel(DEFAULT_MODEL)
	end

	DarkRP.EnsureWeaponPhysics(self)
end

function ENT:Use(activator)
	if not IsValid(activator) or not activator:IsPlayer() or not activator:Alive() or activator:InVehicle() then return end
	if isfunction(activator.IsUnrestrained) and not activator:IsUnrestrained() then return end

	local ct = CurTime()
	if (activator.nyn_wepUseCD or 0) > ct then return end
	activator.nyn_wepUseCD = ct + 0.25

	if self.McINVTaken or self.Draged or self.NonPickeble or self:IsOnFire() then return end
	if activator:EyePos():DistToSqr(self:NearestPoint(activator:EyePos())) > USE_RANGE_SQR then return end

	local cls = (isfunction(self.Geteclass) and self:Geteclass()) or self.eclass or ""
	if not isstring(cls) or cls == "" then return end

	local job = DarkRP and DarkRP.Teams and DarkRP.Teams[activator:Team()]
	local canEquipGun = not (istable(job) and isfunction(job.checkguns) and job.checkguns(activator, cls) == false)

	-- Нажатие [E] без Alt: если этого оружия ещё нет в руках — экипируем сразу в руки; иначе — в инвентарь
	if canEquipGun and not activator:KeyDown(IN_WALK) and not activator:HasWeapon(cls) and weapons.GetStored(cls) then
		local wep = activator:Give(cls, true)
		if IsValid(wep) and wep:GetOwner() == activator then
			self.McINVTaken = true

			if isnumber(self.clip1) then
				wep:SetClip1(math.max(math.floor(self.clip1), 0))
			else
				local primary = wep.Primary
				local size = istable(primary) and tonumber(primary.ClipSize) or -1
				if size > 0 and (primary.Ammo == "" or primary.Ammo == "none") then
					wep:SetClip1(math.Clamp(math.floor(tonumber(primary.DefaultClip) or size), 0, size))
				end
			end

			if isnumber(self.clip2) then
				wep:SetClip2(math.max(math.floor(self.clip2), 0))
			end

			if (not isstring(self.wepid) or self.wepid == "") and DarkRP.GenerateWepID then
				self.wepid = DarkRP.GenerateWepID()
			end

			wep.att_saved = istable(self.att_saved) and table.Copy(self.att_saved) or (istable(self.att_precache) and table.Copy(self.att_precache) or nil)
			wep.gunstate = self.gunstate or 1
			DarkRP.CopyGunDate(self, wep)
			if DarkRP.TrackWeaponInstance and wep.wepid then
				DarkRP.TrackWeaponInstance(wep.wepid, DarkRP.WeaponItemData and DarkRP.WeaponItemData(wep) or {class = cls, wepid = wep.wepid}, activator)
			end

			activator:SelectWeapon(cls)
			activator:EmitSound("items/ammo_pickup.wav", 60, 100)
			DarkRP.log("other", activator, nil, "подобрал с пола в руки оружие [" .. cls .. "]" .. (wep.wepid and (" {" .. wep.wepid .. "}") or ""))
			self:Remove()
			return
		elseif IsValid(wep) and not IsValid(wep:GetOwner()) then
			wep:Remove()
		end
	end

	if isfunction(activator.Pickup) then
		if activator:Pickup(self) then
			activator:EmitSound("items/ammo_pickup.wav", 60, 100)
		elseif isfunction(activator.HaveSpace) and McINV and isfunction(McINV.GetWeight) and not activator:HaveSpace(McINV.GetWeight(self, INV_WEAPON, cls)) then
			DarkRP.notify(activator, 1, 4, "Недостаточно места в инвентаре")
		end
	end
end

function ENT:OnTakeDamage(dmg)
	self:TakePhysicsDamage(dmg)
end

--[[---------------------------------------------------------------------------
	Обвесы и настоящая модель (cl_init.lua спрашивает через секунду после появления)
	ответ: Entity, Table обвесы, Bool есть remodel, [String remodel]
---------------------------------------------------------------------------]]
net.Receive("att_data_spwaned_weapon", function(_, ply)
	if not IsValid(ply) then return end

	-- клиент спрашивает про каждое оружие, которое появилось рядом; чаще - спам
	local CT = CurTime()

	if not ply.McINVAttTime or ply.McINVAttTime <= CT then
		ply.McINVAttTime = CT + 1
		ply.McINVAttCount = 0
	end

	ply.McINVAttCount = ply.McINVAttCount + 1
	if ply.McINVAttCount > REQUESTS_PER_SEC then return end

	local ent = net.ReadEntity()
	if not IsValid(ent) or ent:GetClass() ~= "spawned_weapon" then return end

	local atts = istable(ent.att_saved) and ent.att_saved or nil
	local remodel = isstring(ent.remodel) and ent.remodel or nil
	if not atts and not remodel then return end

	net.Start("att_data_spwaned_weapon")
		net.WriteEntity(ent)
		net.WriteTable(atts or {})
		net.WriteBool(remodel ~= nil)

		if remodel then
			net.WriteString(remodel)
		end
	net.Send(ply)
end)
