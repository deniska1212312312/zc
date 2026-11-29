--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Спавнер машин simfphys и дубликатор - сервер

	Регистрирует сетевые строки визуальных NPC-пассажиров (shared.lua /
	cl_init.lua), команду спавна из Q-меню (simfphys_spawnvehicle, доступ
	проверяет GM:PlayerSpawnVehicle через simfphys.SpawnVehicle) и модификатор
	дубликатора VehicleMemDupe.
---------------------------------------------------------------------------]]

util.AddNetworkString("simfphys_addclpass")
util.AddNetworkString("simfphys_removeclpass")

local SPAWN_COOLDOWN = 0.5
local SPAWN_LIFT = Vector(0, 0, 25)

concommand.Add("simfphys_spawnvehicle", function(ply, _, args)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	local ct = CurTime()
	if (ply.NextSimfphysSpawn or 0) > ct then return end
	ply.NextSimfphysSpawn = ct + SPAWN_COOLDOWN

	local vname = args and args[1]
	if not isstring(vname) or vname == "" then return end

	local vehicleList = list.Get("simfphys_vehicles")
	local vehicle = vehicleList and vehicleList[vname]
	if not istable(vehicle) then return end

	local tr = ply:GetEyeTraceNoCursor()
	local pos = tr.HitPos + SPAWN_LIFT + (isvector(vehicle.SpawnOffset) and vehicle.SpawnOffset or vector_origin)
	local ang = ply:EyeAngles()
	ang.p = 0
	ang.r = 0
	ang.y = ang.y + 180 + (tonumber(vehicle.SpawnAngleOffset) or 0)

	local ent = simfphys.SpawnVehicle(ply, pos, ang, vehicle.Model, vehicle.Class, vname, vehicle)
	if not IsValid(ent) then return end

	undo.Create("simfphys_vehicle")
		undo.SetPlayer(ply)
		undo.AddEntity(ent)
		undo.SetCustomUndoText("Undone " .. tostring(vehicle.Name or vname))
	undo.Finish("Vehicle (" .. tostring(vehicle.Name or vname) .. ")")

	ply:AddCleanup("vehicles", ent)
end)

-- Восстановление параметров машины при вставке дубликатором (берём канонический конфиг по классу)
duplicator.RegisterEntityModifier("VehicleMemDupe", function(ply, ent, data)
	if not IsValid(ent) or not simfphys.IsCar(ent) then return end

	local vname = ent.GetSpawn_List and ent:GetSpawn_List() or ""
	local vtable = vname ~= "" and list.Get("simfphys_vehicles")[vname] or nil

	if istable(vtable) and istable(vtable.Members) then
		ent.VehicleName = vname
		ent.VehicleTable = vtable
		table.Merge(ent, vtable.Members)
	elseif istable(data) then
		for k, v in pairs(data) do
			if not isfunction(v) and ent[k] == nil then
				ent[k] = v
			end
		end
	end

	if IsValid(ply) then
		ent.EntityOwner = ply
	end
end)
