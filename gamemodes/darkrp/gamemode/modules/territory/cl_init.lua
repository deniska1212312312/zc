--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
CURRENT_TERRITORY = nil

local TR = Territories

timer.Create("terrtitoryThink", 1, 0, function()
	if not (IsValid(LocalPlayer()) and LocalPlayer():Alive()) then return end

	if CURRENT_TERRITORY then
		if not CURRENT_TERRITORY:IsInside(LocalPlayer()) then
			net.SendSingleMessage("territoryExit")
			if CURRENT_TERRITORY.onExitCL then
				CURRENT_TERRITORY.onExitCL(CURRENT_TERRITORY)
			end
			CURRENT_TERRITORY = nil
		end
	else
		for _, territory in pairs(Territories.list) do
			if territory:IsInside(LocalPlayer()) then
				CURRENT_TERRITORY = territory
				net.Start("territoryEnter")
				net.WriteString(territory.name)
				net.SendToServer()
				if territory.onEnterCL then
					territory.onEnterCL(territory)
				end
				break
			end
		end
	end
end)

--[[---------------------------------------------------------------------------
	Живая синхронизация территорий с сервером
---------------------------------------------------------------------------]]
hook.Add("TerritoryReplaced", "nyn_TerritoryRefs", function(old, new)
	if CURRENT_TERRITORY == old then
		CURRENT_TERRITORY = new
	end
end)

hook.Add("TerritoryRemoved", "nyn_TerritoryRefs", function(ter)
	if CURRENT_TERRITORY == ter then
		net.SendSingleMessage("territoryExit")
		CURRENT_TERRITORY = nil
	end
end)

local function nyn_readBlob()
	local len = net.ReadUInt(32)
	if len <= 0 or len > 1048576 then return nil end
	return net.ReadData(len)
end

local nyn_syncChunks = {}

net.Receive("nyn_ter_sync", function()
	local idx = net.ReadUInt(16)
	local total = net.ReadUInt(16)
	if not idx or not total or idx < 1 or total < 1 or total > 64 or idx > total then
		nyn_syncChunks = {}
		return
	end

	local part = nyn_readBlob()
	if not part then
		nyn_syncChunks = {}
		return
	end
	nyn_syncChunks[idx] = part

	if idx < total then return end

	for k = 1, total do
		if not nyn_syncChunks[k] then
			nyn_syncChunks = {}
			return
		end
	end

	local data = TR.Unpack(table.concat(nyn_syncChunks, "", 1, total))
	nyn_syncChunks = {}

	if not istable(data) then
		ErrorNoHalt("[RPOCULUS Territory] Ошибка распаковки списка территорий\n")
		return
	end

	local list = istable(data.territories) and data.territories or {}

	for id, ter in pairs(list) do
		TR.Build(tostring(id), ter)
	end

	for id in pairs(TR.list) do
		if not list[id] then
			TR.Remove(id)
		end
	end

	TR.FuncList = istable(data.funcs) and data.funcs or {}
	TR.Synced = true

	hook.Run("TerritoriesUpdated")
end)

net.Receive("nyn_ter_one", function()
	local id = net.ReadString()
	if id == "" then return end

	if net.ReadBool() then
		local raw = nyn_readBlob()
		local data = raw and TR.Unpack(raw)
		if istable(data) then
			TR.Build(id, data)
		end
	else
		TR.Remove(id)
	end

	hook.Run("TerritoriesUpdated", id)
end)

net.Receive("nyn_ter_funcs", function()
	local raw = nyn_readBlob()
	local funcs = raw and TR.Unpack(raw)
	TR.FuncList = istable(funcs) and funcs or {}
	hook.Run("TerritoriesUpdated")
end)

local function nyn_requestSync()
	net.Start("nyn_ter_sync")
	net.SendToServer()
end

hook.Add("InitPostEntity", "nyn_TerritorySync", nyn_requestSync)

if IsValid(LocalPlayer()) then
	nyn_requestSync()
end
