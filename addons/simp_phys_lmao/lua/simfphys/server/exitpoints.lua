--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Выход из машин simfphys - сервер

	Глобальная функция ExitUsingMyTraces(seat, ent, base, returnPos) нужна и
	выходу игроков (PlayerLeaveVehicle), и высадке NPC-пассажиров в
	shared.lua автора (ENT:RemoveCLPass передаёт четвёртым аргументом true и
	ждёт Vector точки высадки).

	Учитываются поля спавнлистов сборки:
	  ExitPoint  - локальная точка выхода (автобусы, скорая, фургоны SWAT);
	  ExitIgnore - места {[0] = true, [1] = true}, которые выходят через двери
	               кабины, а не через общий ExitPoint кузова;
	  ExitCheck / pod.exitcheck - радиус проверки свободного места вокруг авто.
---------------------------------------------------------------------------]]

local HULL_MINS = Vector(-16, -16, 0)
local HULL_MAXS = Vector(16, 16, 72)
local DEFAULT_RADIUS = 68

local function buildFilter(seat, ent, base)
	local filter = {seat, ent, base}

	if IsValid(base) then
		if istable(base.Wheels) then
			for i = 1, #base.Wheels do
				if IsValid(base.Wheels[i]) then
					filter[#filter + 1] = base.Wheels[i]
				end
			end
		end

		if istable(base.pSeat) then
			for i = 1, #base.pSeat do
				if IsValid(base.pSeat[i]) then
					filter[#filter + 1] = base.pSeat[i]
				end
			end
		end

		local driverSeat = base.GetDriverSeat and base:GetDriverSeat()
		if IsValid(driverSeat) then
			filter[#filter + 1] = driverSeat
		end
	end

	return filter
end

local function isSpotFree(origin, target, filter)
	local line = util.TraceLine({
		start = origin,
		endpos = target + Vector(0, 0, 36),
		filter = filter,
		mask = MASK_PLAYERSOLID,
	})

	if line.Hit then return false end

	local hull = util.TraceHull({
		start = target + Vector(0, 0, 2),
		endpos = target + Vector(0, 0, 2),
		mins = HULL_MINS,
		maxs = HULL_MAXS,
		filter = filter,
		mask = MASK_PLAYERSOLID,
	})

	if hull.Hit or hull.StartSolid then return false end

	local ground = util.TraceHull({
		start = target + Vector(0, 0, 18),
		endpos = target - Vector(0, 0, 48),
		mins = HULL_MINS,
		maxs = HULL_MAXS,
		filter = filter,
		mask = MASK_PLAYERSOLID,
	})

	if ground.Hit and not ground.StartSolid then
		return ground.HitPos
	end

	return target
end

local function getSeatIndex0(seat, base)
	if not IsValid(seat) or not IsValid(base) then return 0 end

	if base.GetDriverSeat and seat == base:GetDriverSeat() then
		return 0
	end

	local podIdx = seat.GetNW2Int and seat:GetNW2Int("pPodIndex", 0) or 0
	if podIdx > 0 then
		return podIdx - 1
	end

	if istable(base.pSeat) then
		for i = 1, #base.pSeat do
			if base.pSeat[i] == seat then return i end
		end
	end

	return 0
end

function ExitUsingMyTraces(seat, ent, base, returnPos)
	if not IsValid(base) then
		local fallback = IsValid(seat) and seat:GetPos() or (IsValid(ent) and ent:GetPos() or Vector(0, 0, 0))
		if returnPos then return fallback end
		if IsValid(ent) then ent:SetPos(fallback) end
		return fallback
	end

	if not IsValid(seat) then seat = base end

	local filter = buildFilter(seat, ent, base)
	local center = base:LocalToWorld(base:OBBCenter())
	local seatPos = seat:GetPos()
	local seatIdx0 = getSeatIndex0(seat, base)

	-- Кастомная точка выхода кузова (задние двери скорой/БТР, двери автобуса)
	if isvector(base.ExitPoint) and not (istable(base.ExitIgnore) and base.ExitIgnore[seatIdx0]) then
		local customPos = base:LocalToWorld(base.ExitPoint)
		local free = isSpotFree(center, customPos, filter)
		if free then
			if returnPos then return free end
			if IsValid(ent) then
				ent:SetPos(free)
				if ent:IsPlayer() then
					local face = (free - center):Angle()
					ent:SetEyeAngles(Angle(0, face.y, 0))
				end
			end
			return free
		end
	end

	-- Attachment-точки выхода, если заданы в конфиге машины
	if istable(base.ExitPoints) then
		for i = 1, #base.ExitPoints do
			local attId = base:LookupAttachment(tostring(base.ExitPoints[i]))
			local att = attId and attId > 0 and base:GetAttachment(attId)
			if att and att.Pos then
				local free = isSpotFree(seatPos + Vector(0, 0, 20), att.Pos, filter)
				if free then
					if returnPos then return free end
					if IsValid(ent) then
						ent:SetPos(free)
						if ent:IsPlayer() then
							local face = (free - center):Angle()
							ent:SetEyeAngles(Angle(0, face.y, 0))
						end
					end
					return free
				end
			end
		end
	end

	-- Радиальный поиск свободного места со стороны сиденья
	local radius = tonumber(seat.exitcheck or base.ExitCheck) or DEFAULT_RADIUS
	local localSeat = base:WorldToLocal(seatPos)
	local preferLeft = localSeat.y >= 0
	local baseYaw = base:GetAngles().y

	local offsets = preferLeft
		and {90, 60, 120, -90, -60, -120, 150, -150, 180, 0}
		or {-90, -60, -120, 90, 60, 120, -150, 150, 180, 0}

	local origin = seatPos + Vector(0, 0, 24)

	for i = 1, #offsets do
		local dir = Angle(0, baseYaw + offsets[i], 0):Forward()
		local candidate = Vector(seatPos.x + dir.x * radius, seatPos.y + dir.y * radius, seatPos.z)
		local free = isSpotFree(origin, candidate, filter)

		if free then
			if returnPos then return free end
			if IsValid(ent) then
				ent:SetPos(free)
				if ent:IsPlayer() then
					local face = (free - center):Angle()
					ent:SetEyeAngles(Angle(0, face.y, 0))
				end
			end
			return free
		end
	end

	-- Запасной выход: на крышу машины или прямо у сиденья
	local roof = base:LocalToWorld(Vector(0, 0, base:OBBMaxs().z + 8))
	local roofHull = util.TraceHull({
		start = roof,
		endpos = roof,
		mins = HULL_MINS,
		maxs = HULL_MAXS,
		filter = filter,
		mask = MASK_PLAYERSOLID,
	})

	local finalPos = (not roofHull.Hit and not roofHull.StartSolid) and roof or (seatPos + Vector(0, 0, 16))

	if returnPos then return finalPos end

	if IsValid(ent) then
		ent:SetPos(finalPos)
		if ent:IsPlayer() then
			local face = (finalPos - center):Angle()
			ent:SetEyeAngles(Angle(0, face.y, 0))
		end
	end

	return finalPos
end

hook.Add("PlayerLeaveVehicle", "simfphys_VehicleExit", function(ply, veh)
	if not IsValid(ply) or not IsValid(veh) then return end

	ply.blockcontrols = nil

	-- При пересадке между местами внутри одной машины не выкидываем наружу
	if ply._simSwitchingSeat then return end

	local base = veh.SPHYSBaseEnt or veh:GetParent()
	if not simfphys.IsCar(base) then return end

	ExitUsingMyTraces(veh, ply, base, false)
end)
