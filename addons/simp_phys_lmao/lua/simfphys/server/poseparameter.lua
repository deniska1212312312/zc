--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Данные колёс для poseparameter и синхронизация пассажиров - сервер
	(клиент: client/poseparameter.lua)

	Клиент запрашивает simfphys_request_ppdata (Entity машина), когда машина
	впервые инициализируется на клиенте. Сервер отвечает simfphys_send_ppdata
	(Entity машина, Bool CustomWheels, и для моделей без CustomWheels четыре
	тройки Entity колесо + Float poseposition + Float ход подвески) и заодно
	досылает активных NPC-пассажиров этой машины (simfphys_addclpass).
---------------------------------------------------------------------------]]

util.AddNetworkString("simfphys_request_ppdata")
util.AddNetworkString("simfphys_send_ppdata")

local REQ_COOLDOWN = 0.25

net.Receive("simfphys_request_ppdata", function(_, ply)
	if not IsValid(ply) then return end

	local ent = net.ReadEntity()
	if not simfphys.IsCar(ent) or not ent._simInitialized then return end

	local ct = CurTime()
	ply._simPPReq = ply._simPPReq or {}
	local idx = ent:EntIndex()
	if (ply._simPPReq[idx] or 0) > ct then return end
	ply._simPPReq[idx] = ct + REQ_COOLDOWN

	local custom = tobool(ent.CustomWheels)

	net.Start("simfphys_send_ppdata")
		net.WriteEntity(ent)
		net.WriteBool(custom)

		if not custom then
			local w = ent.Wheels or {}
			local travelF = tonumber(ent.FrontSuspensionTravel) or 10
			local travelR = tonumber(ent.RearSuspensionTravel) or 10

			for i = 1, 4 do
				local wheel = w[i]
				local valid = IsValid(wheel)
				local travel = (i <= 2) and travelF or travelR

				net.WriteEntity(valid and wheel or NULL)
				net.WriteFloat(valid and (tonumber(wheel.poseposition) or 0.5) or 0.5)
				net.WriteFloat(travel)
			end
		end
	net.Send(ply)

	-- Досылка текущих NPC-пассажиров (такси/автобус) вошедшему клиенту
	if istable(ent.npcinfo) then
		for _, data in pairs(ent.npcinfo) do
			if istable(data) then
				net.Start("simfphys_addclpass")
					net.WriteEntity(ent)
					net.WriteTable(data)
				net.Send(ply)
			end
		end
	end
end)
