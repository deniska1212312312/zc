--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	SitAnywhere — серверная логика посадки (шаг 15.9)

	Контракт с клиентской и общей частью (helpers.lua, ground_sit.lua, client/sit.lua):
	  - net "SitAnywhere" (C->S):
	      Int(4) == SitAnywhere.NET.SitWantedAng (0):
	          Float wantedAng, Vector startPos, Vector normal
	      Int(4) == SitAnywhere.NET.SitRequestExit (1):
	          выход из посадки (ply:ExitSit())
	  - concommand "sit":
	      быстрое нажатие ALT+E (< 0.25 с) либо взгляд вниз/на крутую плоскость;
	      вызывает hook.Run("HandleSit", ply, dists, trace) (используется в
	      ground_sit.lua для посадки на землю) или подбирает угол автоматически.
	  - Защита от эксплойтов:
	      запрет посадки в наручниках/тазере/морфе/рэгдолле, сквозь двери и стены,
	      на игроков/NPC/двери/предметы, защита сидений от Physgun/Toolgun/FPP
	      и безопасный возврат позиции через SitAnywhere.UnstuckPlayer.
---------------------------------------------------------------------------]]
SitAnywhere = SitAnywhere or {}

util.AddNetworkString("SitAnywhere")

local SEAT_MODEL = "models/nova/airboat_seat.mdl"
local SEAT_SCRIPT = "scripts/vehicles/prisoner_pod.txt"
local SIT_COOLDOWN = 0.6
local MAX_EYE_DIST_SQR = 5000
local MAX_PROP_SPEED_SQR = 150 * 150

-- Классы, на которые запрещено садиться на RP-сервере
local FORBIDDEN_PREFIXES = {
	"func_door",
	"prop_door",
	"item_",
	"weapon_",
	"spawned_",
	"mcinv_",
	"npc_",
}

local function isForbiddenTarget(ent)
	if not IsValid(ent) then return false end
	if ent:IsPlayer() or ent:IsNPC() or (ent.IsNextBot and ent:IsNextBot()) then
		return true
	end
	if ent:IsVehicle() or ent:IsWeapon() then
		return true
	end
	if ent.isDoor and ent:isDoor() then
		return true
	end

	local cls = string.lower(ent:GetClass() or "")
	if cls == "prop_ragdoll" or cls == "sit_holder" then
		return true
	end
	if SitAnywhere.ClassBlacklist and SitAnywhere.ClassBlacklist[cls] then
		return true
	end

	for i = 1, #FORBIDDEN_PREFIXES do
		if string.StartWith(cls, FORBIDDEN_PREFIXES[i]) then
			return true
		end
	end

	local phys = ent:GetPhysicsObject()
	if IsValid(phys) and ent:GetVelocity():LengthSqr() > MAX_PROP_SPEED_SQR then
		return true
	end

	return false
end

-- Может ли игрок сейчас начать посадку
local function canPlayerSit(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
	if ply:InVehicle() then return false end
	if ply:GetMoveType() == MOVETYPE_OBSERVER then return false end

	if ply.IsFreeman and not ply:IsFreeman() then return false end
	if ply:GetNWBool("SittingOnGround", false) or ply:GetNWBool("SitGroundSitting", false) or ply:GetNWBool("SitAnyG_", false) then
		return false
	end
	if IsValid(ply:GetNWEntity("RagdollEntity")) or ply:GetNWBool("Ragdolled", false) then
		return false
	end
	if pk_pills and pk_pills.getMappedEnt and IsValid(pk_pills.getMappedEnt(ply)) then
		return false
	end

	local now = CurTime()
	if (ply.SitAnyNextTime or 0) > now then return false end

	return true
end

-- Дополнительные серверные проверки геометрии посадки (против клипа сквозь двери/потолки)
local function isSafeSitSpot(ply, trace)
	if not trace or not trace.Hit or trace.HitSky then return false end
	if not SitAnywhere.ValidSitTrace(ply, trace) then return false end

	if not trace.HitWorld then
		if not IsValid(trace.Entity) or isForbiddenTarget(trace.Entity) then
			return false
		end
	end

	local surfaceAng = trace.HitNormal:Angle() + Angle(-270, 0, 0)
	if math.abs(math.NormalizeAngle(surfaceAng.p)) >= 15 then
		return false
	end

	-- Прямая проверка отсутствия закрытой двери/стены между глазами игрока и точкой посадки
	local los = util.TraceLine({
		start = ply:EyePos(),
		endpos = trace.HitPos + trace.HitNormal * 4,
		mask = MASK_SOLID,
		filter = {ply, trace.Entity},
	})
	if los.Hit and los.Fraction < 0.96 then
		return false
	end

	-- Проверка места для торса и головы над поверхностью сиденья
	local headCheck = util.TraceHull({
		start = trace.HitPos + Vector(0, 0, 14),
		endpos = trace.HitPos + Vector(0, 0, 42),
		mins = Vector(-10, -10, 0),
		maxs = Vector(10, 10, 12),
		mask = MASK_PLAYERSOLID,
		filter = {ply, trace.Entity},
	})
	if headCheck.Hit or headCheck.StartSolid then
		return false
	end

	return true
end

-- Создание скрытого посадочного места и размещение игрока
function SitAnywhere.CreateSeatAt(ply, pos, ang, parentEnt)
	local seat = ents.Create("prop_vehicle_prisoner_pod")
	if not IsValid(seat) then return nil end

	seat:SetModel(SEAT_MODEL)
	seat:SetKeyValue("vehiclescript", SEAT_SCRIPT)
	seat:SetKeyValue("limitview", "0")
	seat:SetPos(pos - Vector(0, 0, 2))
	seat:SetAngles(ang)
	seat:Spawn()
	seat:Activate()

	seat:SetMoveType(MOVETYPE_NONE)
	seat:SetNotSolid(true)
	seat:SetCollisionGroup(COLLISION_GROUP_WORLD)
	seat:SetNoDraw(true)
	seat:DrawShadow(false)

	local phys = seat:GetPhysicsObject()
	if IsValid(phys) then
		phys:Sleep()
		phys:EnableMotion(false)
		phys:EnableCollisions(false)
	end

	seat.playerdynseat = true
	seat:SetNWBool("playerdynseat", true)
	seat.DoNotDuplicate = true
	seat.PhysgunDisabled = true
	seat.m_tblToolsAllowed = {}

	if IsValid(parentEnt) and not parentEnt:IsWorld() then
		local cls = string.lower(parentEnt:GetClass() or "")
		if not (SitAnywhere.DoNotParent and SitAnywhere.DoNotParent[cls]) then
			seat:SetParent(parentEnt)
		end
		parentEnt:DeleteOnRemove(seat)
	end

	ply.SitPrevPos = ply:GetPos()
	ply.SitPrevAng = ply:EyeAngles()
	ply.SitAnyNextTime = CurTime() + SIT_COOLDOWN

	ply:SetAllowWeaponsInVehicle(false)
	ply:EnterVehicle(seat)

	if ply:GetVehicle() ~= seat then
		ply.SitPrevPos = nil
		ply.SitPrevAng = nil
		SafeRemoveEntity(seat)
		return nil
	end

	return seat
end

-- Посадка на поверхность по выбранному углу wantedAng (в градусах; wantedAng указывает в спинку)
local function sitWithWantedAng(ply, trace, wantedAng)
	if not canPlayerSit(ply) then return false end
	if not isSafeSitSpot(ply, trace) then return false end

	wantedAng = tonumber(wantedAng) or 0
	if wantedAng ~= wantedAng or math.abs(wantedAng) > 36000 then return false end
	wantedAng = math.NormalizeAngle(wantedAng)

	if not SitAnywhere.CheckValidAngForSit(trace.HitPos, trace.HitNormal:Angle(), wantedAng) then
		return false
	end

	-- airboat_seat.mdl при yaw = 0 смотрит вдоль +Y (+90), а колени игрока должны смотреть вдоль wantedAng + 180
	local seatAng = Angle(0, math.NormalizeAngle(wantedAng + 90), 0)
	local parentEnt = (not trace.HitWorld and IsValid(trace.Entity)) and trace.Entity or nil

	return IsValid(SitAnywhere.CreateSeatAt(ply, trace.HitPos, seatAng, parentEnt))
end

-- Подбор лучшего свободного направления посадки при быстром нажатии "sit"
local function pickAutoSitAng(ply, trace, dists, angSmallestHori)
	if isnumber(angSmallestHori) then
		local candidate = math.NormalizeAngle(angSmallestHori)
		if SitAnywhere.CheckValidAngForSit(trace.HitPos, trace.HitNormal:Angle(), candidate) then
			return candidate
		end
	end

	-- Предпочитаем сесть спиной туда, куда смотрел игрок (лицом обратно к своей прежней позиции)
	local eyeYaw = math.NormalizeAngle(ply:EyeAngles().y)
	if SitAnywhere.CheckValidAngForSit(trace.HitPos, trace.HitNormal:Angle(), eyeYaw) then
		return eyeYaw
	end

	if istable(dists) then
		for i = 1, #dists do
			local d = dists[i]
			if istable(d) and isnumber(d.ang) then
				local a = math.NormalizeAngle(d.ang + 180)
				if SitAnywhere.CheckValidAngForSit(trace.HitPos, trace.HitNormal:Angle(), a) then
					return a
				end
			end
		end
	end

	return nil
end

-- Очистка динамического сиденья и защита от застревания при любом выходе из транспорта
local function cleanupDynamicSeat(ply, veh)
	if not IsValid(veh) or not veh.IsSitAnywhereSeat or not veh:IsSitAnywhereSeat() then return end
	if veh.SitCleaningUp then return end
	veh.SitCleaningUp = true

	local parent = veh:GetParent()
	if IsValid(ply) and ply:Alive() and SitAnywhere.UnstuckPlayer then
		SitAnywhere.UnstuckPlayer(ply, veh)
	end

	if IsValid(parent) and parent:GetClass() == "sit_holder" then
		SafeRemoveEntity(parent)
	end
	SafeRemoveEntity(veh)
end

-- Обработка консольной команды sit (быстрое нажатие или посадка на землю через ground_sit.lua)
concommand.Add("sit", function(ply)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	-- Повторная команда во время сидения на земле или на сиденье — выход
	if ply:GetSitting() then
		local seat, holder = ply:GetSitting()
		ply:ExitVehicle()
		cleanupDynamicSeat(ply, seat)
		SafeRemoveEntity(holder)
		return
	end
	if ply:GetNWBool("SitGroundSitting", false) or ply:GetNWBool("SitAnyG_", false) then
		ply:SetNWBool("SitAnyG_", false)
		ply:ExitSit()
		return
	end

	if not canPlayerSit(ply) then return end

	local trace = ply:GetEyeTrace()
	if not trace then return end

	local dists, _, angSmallestHori = SitAnywhere.GetAreaProfile(trace.HitPos + Vector(0, 0, 0.1), 24, false)
	dists = dists or {}

	-- Сначала даём обработать посадку на землю (ground_sit.lua слушает "HandleSit")
	if hook.Run("HandleSit", ply, dists, trace) == true then
		ply.SitAnyNextTime = CurTime() + SIT_COOLDOWN
		return
	end

	if #dists == 0 or not isSafeSitSpot(ply, trace) then return end

	local bestAng = pickAutoSitAng(ply, trace, dists, angSmallestHori)
	if not bestAng then return end

	sitWithWantedAng(ply, trace, bestAng)
end)

-- Сетевой обработчик SitAnywhere (выбор угла стрелкой или запрос выхода)
net.Receive("SitAnywhere", function(_, ply)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	local cmd = net.ReadInt(4)

	if cmd == SitAnywhere.NET.SitRequestExit then
		if (ply.SitAnyExitDelay or 0) > CurTime() then return end
		ply.SitAnyExitDelay = CurTime() + 0.25

		if ply:GetSitting() then
			local seat, holder = ply:GetSitting()
			ply:ExitVehicle()
			cleanupDynamicSeat(ply, seat)
			SafeRemoveEntity(holder)
		elseif ply.ExitSit then
			if ply:GetNWBool("SitAnyG_", false) then
				ply:SetNWBool("SitAnyG_", false)
			end
			ply:ExitSit()
		end
		return
	end

	if cmd == SitAnywhere.NET.SitWantedAng then
		local wantedAng = net.ReadFloat()
		local clientStart = net.ReadVector()
		local clientNormal = net.ReadVector()

		if not canPlayerSit(ply) then return end
		if not isvector(clientStart) or not isvector(clientNormal) then return end

		local eyePos = ply:EyePos()
		if clientStart:DistToSqr(eyePos) > (64 * 64) then return end

		local dir = clientNormal:GetNormalized()
		if dir:LengthSqr() < 0.5 then
			dir = ply:GetAimVector()
		end

		-- Пересчитываем трассу строго на сервере от реальной позиции глаз игрока
		local trace = util.TraceLine({
			start = eyePos,
			endpos = eyePos + dir * 80,
			filter = ply,
		})

		if not trace.Hit or trace.HitPos:DistToSqr(eyePos) > MAX_EYE_DIST_SQR then return end

		sitWithWantedAng(ply, trace, wantedAng)
	end
end)

hook.Add("PlayerLeaveVehicle", "SitAnywhere_LeaveVehicle", function(ply, veh)
	cleanupDynamicSeat(ply, veh)
end)

hook.Add("EntityRemoved", "SitAnywhere_SeatRemoved", function(ent)
	if not IsValid(ent) or not ent.IsSitAnywhereSeat or not ent:IsSitAnywhereSeat() then return end
	if ent.SitCleaningUp then return end

	local driver = ent.GetDriver and ent:GetDriver() or nil
	if IsValid(driver) then
		driver:ExitVehicle()
		cleanupDynamicSeat(driver, ent)
	end
end)

hook.Add("CanExitVehicle", "SitAnywhere_CanExitVehicle", function(veh, ply)
	if IsValid(veh) and veh.IsSitAnywhereSeat and veh:IsSitAnywhereSeat() then
		if IsValid(ply) and ply.IsFreeman and not ply:IsFreeman() then
			return false
		end
		return true
	end
end)

hook.Add("PlayerDeath", "SitAnywhere_PlayerDeath", function(ply)
	if not IsValid(ply) then return end
	local seat, holder = ply:GetSitting()
	if IsValid(seat) then
		seat.SitCleaningUp = true
		SafeRemoveEntity(holder)
		SafeRemoveEntity(seat)
	end
	ply.SitPrevPos = nil
	ply.SitPrevAng = nil
end)

hook.Add("PlayerDisconnected", "SitAnywhere_PlayerDisconnected", function(ply)
	if not IsValid(ply) then return end
	local seat, holder = ply:GetSitting()
	if IsValid(seat) then
		seat.SitCleaningUp = true
		SafeRemoveEntity(holder)
		SafeRemoveEntity(seat)
	end
end)

-- Защита временных сидений от Physgun, Toolgun и контекстных свойств
hook.Add("PhysgunPickup", "SitAnywhere_BlockPhysgun", function(_, ent)
	if IsValid(ent) and ent.IsSitAnywhereSeat and ent:IsSitAnywhereSeat() then
		return false
	end
end)

hook.Add("CanTool", "SitAnywhere_BlockTool", function(_, tr)
	local ent = tr and tr.Entity
	if IsValid(ent) and ent.IsSitAnywhereSeat and ent:IsSitAnywhereSeat() then
		return false
	end
end)

hook.Add("CanProperty", "SitAnywhere_BlockProperty", function(_, _, ent)
	if IsValid(ent) and ent.IsSitAnywhereSeat and ent:IsSitAnywhereSeat() then
		return false
	end
end)
