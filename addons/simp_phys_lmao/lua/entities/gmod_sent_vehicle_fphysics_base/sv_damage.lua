--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Повреждения кузова, узлов, стёкол, оптики и разрушение авто - сервер
	(клиент: client/damage.lua, client/lighting.lua, ремонт: weapon_simrepair.lua)

	Согласовано с клиентским и оружейным кодом сборки:
	  - ENT:ApplyDamage(dmg, type) - вызывается оружием (weapon_axe, weapon_ram),
	    столкновениями и OnTakeDamage;
	  - ENT:BreakGlass() - бьёт стёкла модели (сохраняет исходные субматериалы в
	    self.glassbroken и ставит NW2Int "BrokenGlass" = 1 для weapon_simrepair);
	  - износ двигателя (EHP) и аккумулятора (Bat) при ударах в моторный отсек;
	  - разбитие фар (simfphys_spritedamage) и полный ремонт (simfphys_lightsfixall);
	  - дым при здоровье < 50% (OnSmoke + startdelay), пожар при < 12% и взрыв
	    с разлётом gmod_sent_vehicle_fphysics_gib при полном разрушении.
---------------------------------------------------------------------------]]

local IMPACT_SOUNDS_LIGHT = {
	"vehicles/v8/vehicle_impact_medium1.wav",
	"vehicles/v8/vehicle_impact_medium2.wav",
	"vehicles/v8/vehicle_impact_medium3.wav",
	"vehicles/v8/vehicle_impact_medium4.wav",
}

local IMPACT_SOUNDS_HEAVY = {
	"vehicles/v8/vehicle_impact_heavy1.wav",
	"vehicles/v8/vehicle_impact_heavy2.wav",
	"vehicles/v8/vehicle_impact_heavy3.wav",
	"vehicles/v8/vehicle_impact_heavy4.wav",
}

local GLASS_BREAK_SOUNDS = {
	"physics/glass/glass_sheet_break1.wav",
	"physics/glass/glass_sheet_break2.wav",
	"physics/glass/glass_sheet_break3.wav",
}

--[[---------------------------------------------------------------------------
	Разбитие стёкол (совместимо с weapon_axe и режимом glass в weapon_simrepair)
---------------------------------------------------------------------------]]
local function isGlassMaterialName(matPath, hint)
	local lower = string.lower(tostring(matPath or ""))
	if lower == "" then return false end

	-- Не трогаем материалы фар и номерных знаков
	if string.find(lower, "light", 1, true) or string.find(lower, "plate", 1, true) then
		return false
	end

	if isstring(hint) and hint ~= "" and hint ~= "default" then
		if string.find(lower, string.lower(hint), 1, true) then
			return true
		end
	end

	return string.find(lower, "glass", 1, true) ~= nil
		or string.find(lower, "window", 1, true) ~= nil
		or string.find(lower, "windshield", 1, true) ~= nil
end

function ENT:BreakGlass()
	if self.noglass or self.glassbroken then return end

	local broken = {}
	local count = 0

	if istable(self.glassmats) then
		for idx0, enabled in pairs(self.glassmats) do
			if enabled and isnumber(idx0) and idx0 >= 0 then
				broken[idx0] = self:GetSubMaterial(idx0) or ""
				self:SetSubMaterial(idx0, "null")
				count = count + 1
			end
		end
	else
		local mats = self:GetMaterials() or {}
		for i = 1, #mats do
			local idx0 = i - 1
			if isGlassMaterialName(mats[i], self.brokenglass) then
				broken[idx0] = self:GetSubMaterial(idx0) or ""
				self:SetSubMaterial(idx0, "null")
				count = count + 1
			end
		end
	end

	-- Даже если у модели не нашлось отдельных стеклянных слотов, ставим таблицу,
	-- чтобы удар топором и последующий ремонт отрабатывали консистентно
	if count == 0 then
		broken[31] = self:GetSubMaterial(31) or ""
	end

	self.glassbroken = broken
	self:SetNW2Int("BrokenGlass", 1)
	self:EmitSound(GLASS_BREAK_SOUNDS[math.random(#GLASS_BREAK_SOUNDS)], 78, math.random(95, 105))
end

--[[---------------------------------------------------------------------------
	Разбитие оптики у точки удара и полный ремонт машины
---------------------------------------------------------------------------]]
function ENT:DamageLightsAt(worldPos)
	if not isvector(worldPos) or worldPos:IsZero() then return end

	local ct = CurTime()
	if (self._nextSpriteDmg or 0) > ct then return end
	self._nextSpriteDmg = ct + 0.15

	local localPos = self:WorldToLocal(worldPos)

	net.Start("simfphys_spritedamage")
		net.WriteEntity(self)
		net.WriteVector(localPos)
		net.WriteBool(false)
	net.Broadcast()
end

function ENT:Repair()
	self:SetHullHealth(self:GetMaxHealth())
	self:SetEngineHP(100)
	self:SetEngineTemp(20)
	if self:GetBattery() > 0 then
		self:SetBattery(100)
	end

	self:SetOnSmoke(false)
	self:SetOnFire(false)
	self.startdelay = nil
	timer.Remove("simfphys_fire_" .. self:EntIndex())

	if self.glassbroken then
		for k, v in pairs(self.glassbroken) do
			self:SetSubMaterial(k, v)
		end
		self.glassbroken = nil
		self:SetNW2Int("BrokenGlass", nil)
	end

	if istable(self.Wheels) then
		for i = 1, #self.Wheels do
			if IsValid(self.Wheels[i]) then
				self.Wheels[i]:SetDamaged(false)
			end
		end
	end

	net.Start("simfphys_lightsfixall")
		net.WriteEntity(self)
	net.Broadcast()
end

--[[---------------------------------------------------------------------------
	Передача части урона пассажирам при тяжёлых авариях и взрывах
---------------------------------------------------------------------------]]
function ENT:HurtOccupants(amount, dmgType, attacker, inflictor)
	if not simfphys.pDamageEnabled or amount <= 0 then return end

	local function hurtSeat(seat)
		if not IsValid(seat) then return end
		local ply = seat:GetDriver()
		if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end

		local info = DamageInfo()
		info:SetDamage(amount)
		info:SetDamageType(dmgType or DMG_VEHICLE)
		info:SetAttacker(IsValid(attacker) and attacker or game.GetWorld())
		info:SetInflictor(IsValid(inflictor) and inflictor or self)
		ply:TakeDamageInfo(info)
	end

	hurtSeat(self.DriverSeat)

	if istable(self.pSeat) then
		for i = 1, #self.pSeat do
			hurtSeat(self.pSeat[i])
		end
	end
end

--[[---------------------------------------------------------------------------
	Основное начисление урона автомобилю
---------------------------------------------------------------------------]]
function ENT:ApplyDamage(damage, dmgType, hitPos, attacker)
	if not simfphys.DamageEnabled then return end
	if self._destroyed then return end

	local dmg = tonumber(damage) or 0
	if dmg <= 0 then return end

	local maxHP = self:GetMaxHealth()
	local oldHP = self:GetHullHealth()
	local newHP = math.Clamp(oldHP - dmg, 0, maxHP)
	self:SetHullHealth(newHP)

	-- Удар рядом с капотом сильнее бьёт по двигателю и аккумулятору
	local nearEngine = false
	if isvector(hitPos) and not hitPos:IsZero() then
		self:DamageLightsAt(hitPos)
		nearEngine = hitPos:DistToSqr(self:GetEnginePos()) <= (85 * 85)
	end

	local engineLoss = (dmg / maxHP) * (nearEngine and 145 or 65)
	if engineLoss >= 1 or (dmg > 15 and math.random(1, 3) == 1) then
		local curEHP = self:GetEngineHP()
		local nextEHP = math.max(curEHP - math.max(math.Round(engineLoss), 1), 0)
		self:SetEngineHP(nextEHP)

		if nextEHP <= 0 and self:EngineActive() then
			self:StopEngine()
		end
	end

	if nearEngine and dmg > 35 and self:GetBattery() > 5 then
		local batLoss = math.Clamp(math.Round(dmg * 0.06), 1, 15)
		self:SetBattery(math.max(self:GetBattery() - batLoss, 5))
	end

	local ratio = newHP / maxHP

	-- Разбитие стёкол при сильном ударе или падении прочности ниже 65%
	if not self.glassbroken and (dmg >= maxHP * 0.14 or ratio < 0.65) then
		self:BreakGlass()
	end

	-- Дым из-под капота и затруднённый пуск стартера при прочности < 50%
	if ratio < 0.5 then
		if not self:OnSmoke() then
			self:SetOnSmoke(true)
		end
		self.startdelay = math.Clamp((0.5 - ratio) * 5, 0.8, 3.5)
	end

	-- Критическое состояние: возгорание перед взрывом
	if newHP <= 0 then
		self:DestroyVehicle(attacker)
	elseif ratio < 0.12 and not self:OnFire() then
		self:StartVehicleFire(attacker)
	end
end

function ENT:StartVehicleFire(attacker)
	if self:OnFire() or self._destroyed then return end

	self:SetOnFire(true)
	self:SetOnSmoke(true)
	self:StopEngine()

	local timerName = "simfphys_fire_" .. self:EntIndex()
	timer.Create(timerName, 1, 8, function()
		if not IsValid(self) or self._destroyed or not self:OnFire() then
			timer.Remove(timerName)
			return
		end

		local cur = self:GetHullHealth()
		local step = math.max(self:GetMaxHealth() * 0.025, 35)
		if cur - step <= 0 or timer.RepsLeft(timerName) == 0 then
			timer.Remove(timerName)
			self:DestroyVehicle(attacker)
		else
			self:SetHullHealth(cur - step)
			self:HurtOccupants(4, DMG_BURN, attacker, self)
		end
	end)
end

function ENT:DestroyVehicle(attacker)
	if self._destroyed then return end
	self._destroyed = true

	timer.Remove("simfphys_fire_" .. self:EntIndex())
	self:StopEngine()

	-- Выбрасываем и наносим взрывной урон тем, кто остался внутри
	local function ejectAndBlast(seat)
		if not IsValid(seat) then return end
		local ply = seat:GetDriver()
		if not IsValid(ply) or not ply:IsPlayer() then return end

		ply:ExitVehicle()
		if ply:Alive() then
			local info = DamageInfo()
			info:SetDamage(90)
			info:SetDamageType(DMG_BLAST)
			info:SetAttacker(IsValid(attacker) and attacker or game.GetWorld())
			info:SetInflictor(self)
			ply:TakeDamageInfo(info)
		end
	end

	ejectAndBlast(self.DriverSeat)
	if istable(self.pSeat) then
		for i = 1, #self.pSeat do
			ejectAndBlast(self.pSeat[i])
		end
	end

	local pos = self:GetPos()
	local ang = self:GetAngles()
	local vel = self:GetVelocity()

	-- Служебные машины просто получают нулевую прочность без удаления/дюпа, если помечены неуничтожаемыми;
	-- обычные и служебные разлетаются на обломки gmod_sent_vehicle_fphysics_gib
	local gib = ents.Create("gmod_sent_vehicle_fphysics_gib")
	if IsValid(gib) then
		gib:SetModel(self:GetModel())
		gib:SetPos(pos)
		gib:SetAngles(ang)
		gib:SetSkin(self:GetSkin())
		gib:SetColor(Color(65, 65, 65, 255))
		for i = 0, self:GetNumBodyGroups() - 1 do
			gib:SetBodygroup(i, self:GetBodygroup(i))
		end
		gib.MakeSound = true
		gib:Spawn()
		gib:Activate()

		local gPhys = gib:GetPhysicsObject()
		if IsValid(gPhys) then
			gPhys:SetMass(math.min(self.Mass or 1500, 2500))
			gPhys:SetVelocity(vel + Vector(math.random(-80, 80), math.random(-80, 80), math.random(180, 320)))
			gPhys:AddAngleVelocity(VectorRand() * 140)
		end

		simfphys.SetOwner(self.EntityOwner, gib)
	end

	-- Отлетающие колёса
	if istable(self.Wheels) then
		for i = 1, math.min(#self.Wheels, 4) do
			local w = self.Wheels[i]
			local ghost = self.GhostWheels and self.GhostWheels[i]
			local wMdl = (IsValid(ghost) and ghost:GetModel()) or self.CustomWheelModel
			if IsValid(w) and isstring(wMdl) and wMdl ~= "" then
				local wGib = ents.Create("gmod_sent_vehicle_fphysics_gib")
				if IsValid(wGib) then
					wGib:SetModel(wMdl)
					wGib:SetPos(w:GetPos())
					wGib:SetAngles(w:GetAngles())
					wGib.MakeSound = false
					wGib:Spawn()
					wGib:Activate()

					local wgPhys = wGib:GetPhysicsObject()
					if IsValid(wgPhys) then
						wgPhys:SetVelocity(vel + VectorRand() * 260 + Vector(0, 0, 180))
						wgPhys:AddAngleVelocity(VectorRand() * 250)
					end

					simfphys.SetOwner(self.EntityOwner, wGib)
				end
			end
		end
	end

	util.BlastDamage(self, IsValid(attacker) and attacker or self, pos + Vector(0, 0, 24), 220, 65)

	hook.Run("simfphys_OnDestroyed", self, attacker)

	self:Remove()
end

--[[---------------------------------------------------------------------------
	Хуки движка: стрельба / взрывы / столкновения / установка car_radio
---------------------------------------------------------------------------]]
local function queueCarRadioInstall(veh, hitEnt)
	if not IsValid(hitEnt) or hitEnt:GetClass() ~= "spawned_junk" or hitEnt.McINVTaken then return end
	if not hitEnt.Geteclass or hitEnt:Geteclass() ~= "car_radio" then return end
	if not McCD or not isfunction(McCD.InstallCarRadioOnVehicle) then return end

	local ct = CurTime()
	if (hitEnt._nextCarRadioTouch or 0) > ct then return end
	hitEnt._nextCarRadioTouch = ct + 0.5

	timer.Simple(0, function()
		if IsValid(veh) and IsValid(hitEnt) and not hitEnt.McINVTaken then
			local owner = isfunction(hitEnt.CPPIGetOwner) and hitEnt:CPPIGetOwner() or nil
			McCD.InstallCarRadioOnVehicle(veh, hitEnt, owner)
		end
	end)
end

function ENT:StartTouch(ent)
	queueCarRadioInstall(self, ent)
end

function ENT:OnTakeDamage(dmginfo)
	if not simfphys.DamageEnabled or self._destroyed then return end

	self:TakePhysicsDamage(dmginfo)

	local raw = dmginfo:GetDamage()
	if raw <= 0 then return end

	local hitPos = dmginfo:GetDamagePosition()
	local attacker = dmginfo:GetAttacker()
	local mul = tonumber(simfphys.DamageMul) or 6

	if dmginfo:IsExplosionDamage() then
		local scaled = raw * mul * 1.4
		self:ApplyDamage(scaled, DMG_BLAST, hitPos, attacker)
		self:HurtOccupants(math.Clamp(raw * 0.25, 2, 45), DMG_BLAST, attacker, dmginfo:GetInflictor())
	elseif dmginfo:IsBulletDamage() then
		-- Пули слабо царапают кузов, но при попадании в капот заметно портят мотор
		local nearEng = not hitPos:IsZero() and hitPos:DistToSqr(self:GetEnginePos()) <= (70 * 70)
		local scaled = raw * (nearEng and (mul * 0.45) or (mul * 0.18))
		self:ApplyDamage(scaled, DMG_BULLET, hitPos, attacker)
	else
		self:ApplyDamage(raw * (mul * 0.35), dmginfo:GetDamageType(), hitPos, attacker)
	end
end

function ENT:PhysicsCollide(data, physobj)
	if not simfphys.DamageEnabled or self._destroyed then return end

	local ct = CurTime()
	if data.DeltaTime < 0.18 or (self._nextColTick or 0) > ct then return end

	local hitEnt = data.HitEntity
	if IsValid(hitEnt) and hitEnt:GetClass() == "spawned_junk" then
		queueCarRadioInstall(self, hitEnt)
	end
	if IsValid(hitEnt) and (hitEnt:IsPlayer() or hitEnt:IsNPC() or hitEnt:GetClass() == "gmod_sent_vehicle_fphysics_wheel") then
		return
	end

	local speedDiff = (data.OurOldVelocity - data.TheirOldVelocity):Length()
	if speedDiff < 210 then return end

	self._nextColTick = ct + 0.15

	if speedDiff > 580 then
		self:EmitSound(IMPACT_SOUNDS_HEAVY[math.random(#IMPACT_SOUNDS_HEAVY)], 82, math.random(95, 105))
	else
		self:EmitSound(IMPACT_SOUNDS_LIGHT[math.random(#IMPACT_SOUNDS_LIGHT)], 75, math.random(95, 105))
	end

	local eff = EffectData()
	eff:SetOrigin(data.HitPos)
	eff:SetNormal(data.HitNormal)
	util.Effect("StunstickImpact", eff, true, true)

	if speedDiff < 310 then return end

	local mul = tonumber(simfphys.DamageMul) or 6
	local impactDmg = ((speedDiff - 290) * 0.085) * mul
	self:ApplyDamage(impactDmg, DMG_CRUSH, data.HitPos, IsValid(hitEnt) and hitEnt or game.GetWorld())

	if speedDiff > 520 then
		local pDmg = math.Clamp((speedDiff - 500) * 0.045, 2, 55)
		self:HurtOccupants(pDmg, DMG_VEHICLE, IsValid(hitEnt) and hitEnt or game.GetWorld(), self)
	end
end
