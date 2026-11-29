--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
local function isTracked(cls, ent)
	if cls == "spawned_junk" and ent.Geteclass then
		local ec = ent:Geteclass()
		return ec == "radio" or ec == "boombox"
	end
	return cls == "gmod_sent_vehicle_fphysics_base" or cls == "prop_vehicle_jeep" or cls == "prop_vehicle_jeep_old"
end

local carents = setmetatable({}, {
	__mode = "v"
})

for _, e in pairs(ents.GetAll()) do
	if isTracked(e:GetClass(), e) then
		table.insert(carents, e)
	end
end

hook.Add(SERVER and "OnEntityCreated" or "NetworkEntityCreated", "CarRadio_CarTracker", function(e)
	if isTracked(e:GetClass(), e) then
		table.insert(carents, e)
	end
end)

hook.Add("EntityRemoved", "CarRadio_CarTracker", function(e)
	if isTracked(e:GetClass(), e) then
		table.RemoveByValue(carents, e)
	end
end)

function wyozicr.GetCarEnts()
	return carents
end