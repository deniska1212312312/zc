--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
-- Приёмник закрытых клиентских модулей персонала (см. sv_esp.lua).
-- Файл не содержит логики отрисовки ESP: сжатый код отправляется сервером только уполномоченному персоналу.

sAdmin = sAdmin or {}

local NYN_ESP_NET = "nyn_adm_esp"
local OP_READY, OP_CODE, OP_REVOKE = 0, 1, 2

sAdmin.ESPLoaded = sAdmin.ESPLoaded or {}
sAdmin.ESPUnload = sAdmin.ESPUnload or {}

function sAdmin.ESPRequest()
	net.Start(NYN_ESP_NET)
		net.WriteUInt(OP_READY, 2)
	net.SendToServer()
end

net.Receive(NYN_ESP_NET, function()
	local op = net.ReadUInt(2)

	if op == OP_CODE then
		for _ = 1, net.ReadUInt(8) do
			local name = net.ReadString()
			local byteLen = net.ReadUInt(32)
			local src = byteLen > 0 and byteLen <= 65536 and util.Decompress(net.ReadData(byteLen)) or nil

			if isstring(src) and src ~= "" then
				local fn = CompileString(src, "nyn_sa_" .. name, false)
				if isfunction(fn) then
					fn()
					sAdmin.ESPLoaded[name] = true
				else
					MsgC(Color(255, 8, 0), "[sAdmin] ESP compile error (" .. name .. "): " .. tostring(fn) .. "\n")
				end
			end
		end
	elseif op == OP_REVOKE then
		for _ = 1, net.ReadUInt(8) do
			local name = net.ReadString()
			if isfunction(sAdmin.ESPUnload[name]) then
				sAdmin.ESPUnload[name]()
			end
			sAdmin.ESPUnload[name] = nil
			sAdmin.ESPLoaded[name] = nil
		end
	end
end)

hook.Add("InitPostEntity", "nyn_sA_ESPRequest", sAdmin.ESPRequest)
if IsValid(LocalPlayer()) then
	sAdmin.ESPRequest()
end
