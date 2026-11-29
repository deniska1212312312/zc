--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	PPP (Parakeet's Pill Pack) — режимы физического движения (шаг 15.9)

	Подключается на сервере из addons/ppp/lua/autorun/ppp_pack_core.lua:
	    if SERVER then include("ppp_include/drivemodes.lua") end

	Реализует регистрацию базовых физических контроллеров через
	pk_pills.registerDrive(name, { think = ..., key = ... }) для энтити
	pill_ent_phys (fly, hover, roll, swim, strider).
---------------------------------------------------------------------------]]
if not SERVER then return end
if not pk_pills or not pk_pills.registerDrive then return end

-- Вспомогательный расчёт горизонтального вектора движения от нажатий игрока
local function wishDirection(ply, ang, allowVertical)
	local moveAng = allowVertical and ang or Angle(0, ang.y, 0)
	local fwd = moveAng:Forward()
	local right = moveAng:Right()
	local dir = Vector(0, 0, 0)

	if ply:KeyDown(IN_FORWARD) then dir = dir + fwd end
	if ply:KeyDown(IN_BACK) then dir = dir - fwd end
	if ply:KeyDown(IN_MOVERIGHT) then dir = dir + right end
	if ply:KeyDown(IN_MOVELEFT) then dir = dir - right end

	if allowVertical then
		if ply:KeyDown(IN_JUMP) then dir = dir + Vector(0, 0, 1) end
		if ply:KeyDown(IN_DUCK) then dir = dir - Vector(0, 0, 1) end
	end

	if dir:LengthSqr() > 0.001 then
		dir:Normalize()
	end

	return dir
end

-- Плавный разворот физического тела к целевому углу
local function alignPhysicsAngles(phys, targetAng, turnScale)
	local curAng = phys:GetAngles()
	local diffP = math.AngleDifference(targetAng.p, curAng.p)
	local diffY = math.AngleDifference(targetAng.y, curAng.y)
	local diffR = math.AngleDifference(targetAng.r, curAng.r)

	local angVel = phys:GetAngleVelocity()
	local desired = Vector(diffR, diffP, diffY) * (turnScale or 6) - angVel * 0.8
	phys:AddAngleVelocity(desired * FrameTime() * 10)
end

-- 1. Полёт (fly)
pk_pills.registerDrive("fly", {
	think = function(ply, ent, options)
		if not IsValid(ply) or not IsValid(ent) then return end
		local phys = ent:GetPhysicsObject()
		if not IsValid(phys) then return end

		options = options or {}
		local speed = tonumber(options.speed) or 400
		if ply:KeyDown(IN_SPEED) and options.sprint then
			speed = tonumber(options.sprint) or (speed * 1.5)
		end

		phys:Wake()
		phys:EnableGravity(false)

		local aim = ply:EyeAngles()
		local dir = wishDirection(ply, aim, true)
		local targetVel = dir * speed
		local curVel = phys:GetVelocity()

		phys:ApplyForceCenter((targetVel - curVel) * phys:GetMass() * 6 * FrameTime())

		local targetAng = Angle(options.tilt and math.Clamp(aim.p, -45, 45) or 0, aim.y + (tonumber(options.rot) or 0), 0)
		alignPhysicsAngles(phys, targetAng, 8)
	end,
	key = function(ply, ent, options, key)
		-- Перехват клавиш не требуется; вертикальная тяга обрабатывается в think
	end,
})

-- 2. Парение над поверхностью (hover)
pk_pills.registerDrive("hover", {
	think = function(ply, ent, options)
		if not IsValid(ply) or not IsValid(ent) then return end
		local phys = ent:GetPhysicsObject()
		if not IsValid(phys) then return end

		options = options or {}
		local speed = tonumber(options.speed) or 320
		local hoverHeight = tonumber(options.height) or 64

		phys:Wake()
		local aim = ply:EyeAngles()
		local dir = wishDirection(ply, aim, false)

		local pos = ent:GetPos()
		local tr = util.TraceLine({
			start = pos,
			endpos = pos - Vector(0, 0, hoverHeight * 2),
			filter = {ent, ply},
			mask = MASK_SOLID,
		})

		local vz = phys:GetVelocity().z
		if tr.Hit then
			local dist = pos.z - tr.HitPos.z
			local diff = hoverHeight - dist
			vz = math.Clamp(diff * 6 - vz * 0.5, -300, 350)
		end

		local curVel = phys:GetVelocity()
		local targetVel = Vector(dir.x * speed, dir.y * speed, vz)
		phys:ApplyForceCenter((targetVel - curVel) * phys:GetMass() * 6 * FrameTime())

		alignPhysicsAngles(phys, Angle(0, aim.y, 0), 8)
	end,
	key = function(ply, ent, options, key)
		if key == IN_JUMP then
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then
				phys:ApplyForceCenter(Vector(0, 0, (tonumber(options and options.jump) or 220) * phys:GetMass()))
			end
		end
	end,
})

-- 3. Качение сферических объектов (roll)
pk_pills.registerDrive("roll", {
	think = function(ply, ent, options)
		if not IsValid(ply) or not IsValid(ent) then return end
		local phys = ent:GetPhysicsObject()
		if not IsValid(phys) then return end

		options = options or {}
		local power = tonumber(options.power) or tonumber(options.speed) or 600
		local aim = ply:EyeAngles()
		local dir = wishDirection(ply, aim, false)

		if dir:LengthSqr() > 0 then
			phys:Wake()
			phys:ApplyForceCenter(dir * power * phys:GetMass() * FrameTime() * 4)
		end
	end,
	key = function(ply, ent, options, key)
		if key ~= IN_JUMP then return end

		local phys = ent:GetPhysicsObject()
		if not IsValid(phys) then return end

		local jumpPower = tonumber(options and options.jump) or 280
		if jumpPower <= 0 then return end

		local pos = ent:GetPos()
		local radius = ent:BoundingRadius()
		local tr = util.TraceLine({
			start = pos,
			endpos = pos - Vector(0, 0, radius + 16),
			filter = {ent, ply},
			mask = MASK_SOLID,
		})

		if tr.Hit then
			phys:Wake()
			phys:ApplyForceCenter(Vector(0, 0, jumpPower * phys:GetMass()))
		end
	end,
})

-- 4. Плавание под водой (swim)
pk_pills.registerDrive("swim", {
	think = function(ply, ent, options)
		if not IsValid(ply) or not IsValid(ent) then return end
		local phys = ent:GetPhysicsObject()
		if not IsValid(phys) then return end

		options = options or {}
		local speed = tonumber(options.speed) or 300
		local aim = ply:EyeAngles()

		if ent:WaterLevel() >= 2 then
			phys:Wake()
			phys:EnableGravity(false)
			local dir = wishDirection(ply, aim, true)
			local curVel = phys:GetVelocity()
			phys:ApplyForceCenter((dir * speed - curVel) * phys:GetMass() * 6 * FrameTime())
			alignPhysicsAngles(phys, Angle(math.Clamp(aim.p, -60, 60), aim.y, 0), 7)
		else
			phys:EnableGravity(true)
		end
	end,
	key = function(ply, ent, options, key)
	end,
})

-- 5. Шагающий высокий объект (strider)
pk_pills.registerDrive("strider", {
	think = function(ply, ent, options)
		if not IsValid(ply) or not IsValid(ent) then return end
		local phys = ent:GetPhysicsObject()
		if not IsValid(phys) then return end

		options = options or {}
		local speed = tonumber(options.speed) or 260
		local height = tonumber(options.height) or 350

		phys:Wake()
		local aim = ply:EyeAngles()
		local dir = wishDirection(ply, aim, false)

		local pos = ent:GetPos()
		local tr = util.TraceLine({
			start = pos,
			endpos = pos - Vector(0, 0, height + 120),
			filter = {ent, ply},
			mask = MASK_SOLID,
		})

		local curVel = phys:GetVelocity()
		local targetZ = curVel.z
		if tr.Hit then
			local desiredZ = tr.HitPos.z + height
			targetZ = math.Clamp((desiredZ - pos.z) * 5, -250, 250)
		end

		local targetVel = Vector(dir.x * speed, dir.y * speed, targetZ)
		phys:ApplyForceCenter((targetVel - curVel) * phys:GetMass() * 6 * FrameTime())
		alignPhysicsAngles(phys, Angle(0, aim.y, 0), 6)
	end,
	key = function(ply, ent, options, key)
	end,
})
