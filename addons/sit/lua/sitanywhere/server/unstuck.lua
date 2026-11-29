--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	SitAnywhere — безопасное возвращение игрока при вставании (шаг 15.9)

	Защищает от пролезания сквозь стены, двери и потолки при выходе из
	динамического посадочного места (prop_vehicle_prisoner_pod).
---------------------------------------------------------------------------]]
SitAnywhere = SitAnywhere or {}

local DEFAULT_MINS = Vector(-16, -16, 0)
local DEFAULT_MAXS = Vector(16, 16, 72)
local DUCK_MAXS = Vector(16, 16, 36)

local function playerHull(ply)
	if IsValid(ply) and ply.OBBMins and ply.OBBMaxs then
		local mins = ply:OBBMins()
		local maxs = ply:Crouching() and DUCK_MAXS or ply:OBBMaxs()
		if isvector(mins) and isvector(maxs) and maxs.z > mins.z then
			return mins, maxs
		end
	end

	return DEFAULT_MINS, DEFAULT_MAXS
end

-- Проверка, помещается ли хитбокс игрока в точке pos без пересечения со стенами/пропами
function SitAnywhere.IsPosFree(ply, pos, extraIgnore)
	if not isvector(pos) then return false end
	if util.IsInWorld and not util.IsInWorld(pos + Vector(0, 0, 16)) then
		return false
	end

	local mins, maxs = playerHull(ply)
	local filter = {ply}
	if IsValid(extraIgnore) then
		filter[#filter + 1] = extraIgnore
		local parent = extraIgnore:GetParent()
		if IsValid(parent) and parent:IsVehicle() then
			filter[#filter + 1] = parent
		end
	end

	local tr = util.TraceHull({
		start = pos,
		endpos = pos,
		mins = mins,
		maxs = maxs,
		mask = MASK_PLAYERSOLID,
		filter = filter,
	})

	return not tr.Hit and not tr.StartSolid and not tr.AllSolid
end

-- Проверка прямой видимости между старой точкой и точкой выхода (против телепорта за дверь/стену)
local function hasClearPath(fromPos, toPos, ply, seat)
	local filter = {ply}
	if IsValid(seat) then
		filter[#filter + 1] = seat
		local parent = seat:GetParent()
		if IsValid(parent) then
			filter[#filter + 1] = parent
		end
	end

	local tr = util.TraceLine({
		start = fromPos + Vector(0, 0, 32),
		endpos = toPos + Vector(0, 0, 32),
		mask = MASK_PLAYERSOLID,
		filter = filter,
	})

	return not tr.Hit
end

-- Поиск безопасной точки выхода рядом с сиденьем
function SitAnywhere.FindSafeExitPos(ply, seat)
	local seatPos = IsValid(seat) and seat:GetPos() or (IsValid(ply) and ply:GetPos() or Vector(0, 0, 0))
	local prevPos = IsValid(ply) and ply.SitPrevPos or nil

	-- 1. Приоритет — точка, откуда игрок сел, если сиденье не уехало далеко (например, на платформе)
	if isvector(prevPos) and prevPos:DistToSqr(seatPos) <= (180 * 180) then
		if SitAnywhere.IsPosFree(ply, prevPos, seat) and hasClearPath(seatPos, prevPos, ply, seat) then
			return prevPos
		end
	end

	-- 2. Направление вперёд от сиденья (куда смотрели колени игрока)
	if IsValid(seat) then
		local forwardDir = seat:GetRight() * -1
		local rightDir = seat:GetForward()
		local candidates = {
			seatPos + Vector(0, 0, 8),
			seatPos + forwardDir * 28 + Vector(0, 0, 4),
			seatPos + forwardDir * 42 + Vector(0, 0, 8),
			seatPos - forwardDir * 28 + Vector(0, 0, 8),
			seatPos + rightDir * 28 + Vector(0, 0, 8),
			seatPos - rightDir * 28 + Vector(0, 0, 8),
			seatPos + Vector(0, 0, 24),
			seatPos + Vector(0, 0, 44),
		}

		for i = 1, #candidates do
			local cand = candidates[i]
			if SitAnywhere.IsPosFree(ply, cand, seat) and hasClearPath(seatPos, cand, ply, seat) then
				return cand
			end
		end
	end

	-- 3. Кольцевой поиск вокруг сиденья на нескольких высотах
	local heights = {4, 20, 40, -12}
	local radii = {24, 40, 56}

	for h = 1, #heights do
		local dz = heights[h]
		for r = 1, #radii do
			local rad = radii[r]
			for deg = 0, 315, 45 do
				local a = math.rad(deg)
				local cand = seatPos + Vector(math.cos(a) * rad, math.sin(a) * rad, dz)
				if SitAnywhere.IsPosFree(ply, cand, seat) and hasClearPath(seatPos, cand, ply, seat) then
					return cand
				end
			end
		end
	end

	-- 4. Крайний резерв — исходная позиция посадки (если свободна) или над сиденьем
	if isvector(prevPos) and SitAnywhere.IsPosFree(ply, prevPos, seat) then
		return prevPos
	end

	return seatPos + Vector(0, 0, 12)
end

-- Перемещает игрока в безопасную точку при выходе из посадки
function SitAnywhere.UnstuckPlayer(ply, seat)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	local safePos = SitAnywhere.FindSafeExitPos(ply, seat)
	if isvector(safePos) then
		ply:SetPos(safePos)
		ply:SetLocalVelocity(Vector(0, 0, 0))
	end

	ply.SitPrevPos = nil
	ply.SitPrevAng = nil
end
