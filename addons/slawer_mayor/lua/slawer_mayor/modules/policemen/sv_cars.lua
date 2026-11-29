--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Компьютер участка, вкладка "Автотранспорт" - сервер (клиент - cl.lua рядом)

	GetCarOwners {plate} - поиск владельца автомобиля по госномеру в базе
	данных N.L.R. (McCD.LookupPlate, mc_cardealer/sv_db.lua).
	Ответ - GetCarOwners {searching, seardelay} для анимации полосы поиска;
	при найденном номере дополняется полями {carname, number, name, sname,
	plypassid} либо {carname, number, owner}.
	Доступно полицейскому у компьютера участка (Slawer.Mayor:PoliceAtComputer).
---------------------------------------------------------------------------]]

local SEARCH_DELAY = 5
local MAX_PLATE_LEN = 24

local function canUse(ply)
	return McCD and isfunction(McCD.LookupPlate) and Slawer.Mayor:PoliceAtComputer(ply)
end

Slawer.Mayor:NetReceive("GetCarOwners", function(ply, data)
	if not istable(data) or not canUse(ply) then return end

	local reply = {searching = CurTime(), seardelay = SEARCH_DELAY}
	local rawPlate = (isstring(data.plate) or isnumber(data.plate))
		and string.Trim(string.sub(tostring(data.plate), 1, MAX_PLATE_LEN))
		or ""

	if rawPlate ~= "" then
		local found = McCD.LookupPlate(rawPlate)
		if istable(found) then
			reply.carname = found.carname
			reply.number = found.number
			if found.name then
				reply.name = found.name
				reply.sname = found.sname or ""
				reply.plypassid = tostring(found.plypassid or "—")
			else
				reply.owner = tostring(found.owner or "Неизвестно")
			end
		end
	end

	Slawer.Mayor:NetStart("GetCarOwners", reply, ply)
end)
