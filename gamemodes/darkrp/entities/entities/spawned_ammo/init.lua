--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

-- модель и поля предмета ставит McINV.SpawnItem до Spawn
function ENT:Initialize()
	local model = self:GetModel()

	if not model or model == "" then
		self:SetModel("models/props_junk/cardboard_box004a.mdl")
	end

	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetCollisionGroup(COLLISION_GROUP_WEAPON)

	local phys = self:GetPhysicsObject()

	if IsValid(phys) then
		phys:Wake()
	end
end

function ENT:OnTakeDamage(dmg)
	self:TakePhysicsDamage(dmg)
end

--[[---------------------------------------------------------------------------
	Взрыв коробки с дробью и облако белого дыма при простреле огнетушителя
---------------------------------------------------------------------------]]
local BUCKSHOT_CLASSES = {
	["buckshot"] = true,
	["buckshot_mag"] = true,
	["buckshot_row"] = true,
}

local EXTINGUISHER_MODELS = {
	["models/props/cs_office/fire_extinguisher.mdl"] = true,
	["models/weapons/w_fire_extinguisher.mdl"] = true,
	["models/weapons/c_fire_extinguisher.mdl"] = true,
}

local function isBuckshotEntity(ent)
	local cls = ent:GetClass()
	if cls ~= "spawned_ammo" and cls ~= "spawned_junk" then return false end

	local ec = isfunction(ent.Geteclass) and ent:Geteclass() or ent.eclass
	return isstring(ec) and BUCKSHOT_CLASSES[ec] == true
end

local function isExtinguisherEntity(ent)
	if ent:IsPlayer() or ent:IsNPC() then return false end

	local mdl = string.lower(tostring(ent:GetModel() or ""))
	if EXTINGUISHER_MODELS[mdl] or string.find(mdl, "fire_extinguisher", 1, true) then
		return true
	end

	if ent:GetClass() == "spawned_weapon" then
		local ec = isfunction(ent.Geteclass) and ent:Geteclass() or ent.eclass
		if ec == "fire_extinguisher" then return true end
	end

	return false
end

local function isProjectileOrShotDamage(dmg)
	if dmg:IsBulletDamage() or dmg:IsExplosionDamage() then return true end
	local dt = dmg:GetDamageType()
	return bit.band(dt, bit.bor(DMG_BULLET, DMG_BUCKSHOT, DMG_BLAST, DMG_BURN, DMG_PLASMA)) ~= 0
end

hook.Add("EntityTakeDamage", "DarkRP.ShotPropsEffects", function(ent, dmg)
	if not IsValid(ent) or (tonumber(dmg:GetDamage()) or 0) <= 0 then return end
	if not isProjectileOrShotDamage(dmg) then return end

	-- 1. Прострел коробки с дробью -> мгновенный взрыв на месте
	if isBuckshotEntity(ent) then
		if ent.BuckshotDetonated then return end
		ent.BuckshotDetonated = true

		local pos = ent:WorldSpaceCenter()
		local atk = dmg:GetAttacker()
		if not IsValid(atk) then atk = ent end

		ent:Remove()

		local ed = EffectData()
		ed:SetOrigin(pos)
		ed:SetScale(1)
		util.Effect("Explosion", ed, true, true)

		util.BlastDamage(atk, atk, pos, 180, 90)
		return
	end

	-- 2. Прострел огнетушителя -> густое облако белого дыма
	if isExtinguisherEntity(ent) then
		local CT = CurTime()
		if (ent.NextExtPuncture or 0) > CT then return end
		ent.NextExtPuncture = CT + 0.35
		ent.ExtPunctures = (ent.ExtPunctures or 0) + 1
		if ent.ExtPunctures > 8 then return end

		local hitPos = dmg:GetDamagePosition()
		if not isvector(hitPos) or hitPos:IsZero() then
			hitPos = ent:WorldSpaceCenter()
		end

		local dir = -dmg:GetDamageForce():GetNormalized()
		if dir:IsZero() then dir = Vector(0, 0, 1) end

		ent:EmitSound("ambient/gas/cannister_loop.wav", 75, 110, 0.75)
		timer.Create("DarkRP.ExtStopSound." .. ent:EntIndex(), 2.5, 1, function()
			if IsValid(ent) then
				ent:StopSound("ambient/gas/cannister_loop.wav")
			end
		end)

		local ed = EffectData()
		ed:SetScale(1.4)
		ed:SetEntity(ent)
		ed:SetOrigin(hitPos)
		ed:SetNormal(dir)
		util.Effect("extinguish", ed, true, true)

		local nearby = {}
		for _, ply in ipairs(player.GetAll()) do
			if ply:GetPos():DistToSqr(hitPos) <= 2000 * 2000 then
				nearby[#nearby + 1] = ply
			end
		end

		if #nearby > 0 and DarkRP and DarkRP.UIEffect then
			DarkRP.UIEffect(nearby, "ExtinguisherSmoke", {pos = hitPos, dir = dir})
		end

		for _, v in ipairs(ents.FindInSphere(hitPos, 90)) do
			if IsValid(v) and v:IsOnFire() then
				if v.SoftExtinguish then
					v:SoftExtinguish(5)
				elseif vFireGetFires then
					for _, fire in pairs(vFireGetFires(v) or {}) do
						if IsValid(fire) and fire.SoftExtinguish then fire:SoftExtinguish(5) end
					end
				else
					v:Extinguish()
				end
			end
		end
	end
end)
