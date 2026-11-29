--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
if CLIENT then return end

sAdmin = sAdmin or {}

local NYN_ESP_NET = "nyn_adm_esp"
local OP_READY, OP_CODE, OP_REVOKE = 0, 1, 2
local REQ_COOLDOWN = 1.0

util.AddNetworkString(NYN_ESP_NET)

local NYN_SESP_PAYLOAD = [=[
sAdmin = sAdmin or {}
sAdmin.SESP = sAdmin.SESP or {}

local sesp = false
local show = {
	["spawned_junk"] = true,
	["spawned_ammo"] = true,
	["spawned_food"] = true,
	["spawned_storage"] = true,
	["planter_base"] = true,
	["workstation_drugs"] = true,
	["func_movelinear"] = true,
	["static_storage"] = true,
	["spawned_weapon"] = true,
	["spawned_money"] = true,
	["workstation_guns"] = true,
	["player"] = true,
	["gmod_sent_vehicle_fphysics_base"] = false,
}

local sespshow = {
	weps = true,
	money = true,
	misc = true,
	players = true,
	icons = true,
	showdetails = true,
	details = 700,
}

local defc = Color(192, 118, 68)
local shadow = Color(0, 0, 0, 100)
local iconm = Material("vgui/col-alpha", "smooth")
local classcls = {
	["player"] = Color(252, 221, 221),
	["spawned_weapon"] = Color(163, 50, 255),
	["spawned_money"] = Color(255, 166, 0),
	["spawned_junk"] = Color(214, 211, 46),
	["spawned_ammo"] = Color(0, 17, 255),
	["spawned_food"] = Color(175, 245, 94),
}

local classicn = {
	["player"] = MSD and MSD.Icons48 and MSD.Icons48.account,
	["spawned_weapon"] = MSD and MSD.Icons48 and MSD.Icons48.pistol,
	["spawned_money"] = MSD and MSD.Icons48 and MSD.Icons48.cash,
	["spawned_junk"] = MSD and MSD.Icons48 and MSD.Icons48.box,
	["spawned_ammo"] = MSD and MSD.Icons48 and MSD.Icons48.ammo,
	["spawned_food"] = MSD and MSD.Icons48 and MSD.Icons48.food,
}

local function setSESP(state)
	local lp = LocalPlayer()
	if not IsValid(lp) or not (sAdmin.hasPermission(lp, "silent") or lp:IsSuperAdmin()) then
		sesp = false
		hook.Remove("HUDPaint", "nyn_sA_SESP")
		return
	end

	sesp = state and true or false
	if not sesp then
		hook.Remove("HUDPaint", "nyn_sA_SESP")
		return
	end

	hook.Add("HUDPaint", "nyn_sA_SESP", function()
		local me = LocalPlayer()
		if not IsValid(me) or not (sAdmin.hasPermission(me, "silent") or me:IsSuperAdmin()) then
			sesp = false
			hook.Remove("HUDPaint", "nyn_sA_SESP")
			return
		end

		local maxDist = math.max(tonumber(sespshow.details) or 700, 1)
		local maxDistSqr = maxDist * maxDist

		for _, v in ipairs(ents.GetAll()) do
			if not IsValid(v) or v == me then continue end
			local cls = v:GetClass()
			if not show[cls] then continue end

			local dst = me:GetPos():DistToSqr(v:GetPos())
			local epos = v:GetPos():ToScreen()
			local cl = classcls[cls] or defc

			if not DarkRP.InRange(v, me, maxDist) then
				if sespshow.icons and classicn[cls] then
					surface.SetMaterial(classicn[cls])
					surface.SetDrawColor(color_black)
					surface.DrawTexturedRectRotated(epos.x + 1, epos.y + 1, 16, 16, 0)
				else
					surface.SetMaterial(iconm)
				end

				surface.SetDrawColor(cl)
				surface.DrawTexturedRectRotated(epos.x, epos.y, 16, 16, 0)
				continue
			end

			cl = MSD.ColorAlpha(cl, math.Clamp(255 - 255 * (dst / maxDistSqr), 0, 255))

			if sespshow.players and v:IsPlayer() then
				epos = v:GetShootPos():ToScreen()
				draw.SimpleTextOutlined(v.SteamName and v:SteamName() or v:Nick(), "MSDFont.24", epos.x, epos.y + 35, cl, 1, 1, 1, shadow)

				if not DarkRP.InRange(v, me, maxDist / 3) then continue end
				local spos = v:GetEyeTrace().HitPos:ToScreen()
				draw.SimpleTextOutlined(v:FullName(), "MSDFont.20", epos.x, epos.y + 60, cl, 1, 1, 1, shadow)
				draw.SimpleTextOutlined("H: " .. v:Health() .. " | " .. v:Armor() .. " S: " .. tostring(v:getDarkRPVar("karma") or "nil"), "MSDFont.16", epos.x, epos.y + 80, cl, 1, 1, 1, shadow)
				surface.SetDrawColor(cl)
				surface.DrawLine(epos.x, epos.y, spos.x, spos.y)
			elseif sespshow.weps and cls == "spawned_weapon" then
				draw.SimpleTextOutlined(tostring(v.Geteclass and v:Geteclass() or cls) .. " [" .. v:EntIndex() .. "]", "MSDFont.20", epos.x, epos.y, cl, 1, 1, 1, shadow)
			elseif sespshow.money and cls == "spawned_money" then
				draw.SimpleTextOutlined(tostring(v.Getamount and v:Getamount() or 0) .. "$ [" .. v:EntIndex() .. "]", "MSDFont.20", epos.x, epos.y, cl, 1, 1, 1, shadow)
			elseif sespshow.misc and show[cls] then
				draw.SimpleTextOutlined(tostring(v), "MSDFont.20", epos.x, epos.y, cl, 1, 1, 1, shadow)
			end
		end
	end)
end

function sAdmin.SESP.BuildPage(panel)
	if not IsValid(panel) or not IsValid(panel.Canvas) then return end
	panel.Canvas:Clear()

	panel.Slist = vgui.Create("MSDPanelList")
	panel.Slist:SetSize(panel.Canvas:GetWide() / 2 - 5, panel.Canvas:GetTall())
	panel.Slist:SetPos(panel.Canvas:GetWide() / 2 + 5, 0)
	panel.Slist:EnableVerticalScrollbar()
	panel.Slist:EnableHorizontal(true)
	panel.Slist:SetSpacing(2)
	panel.Slist.IgnoreVbar = true
	panel.Slist.Paint = function() end
	panel.Slist.Update = function()
		panel.Slist:Clear()
		MSD.Header(panel.Slist, "SESP Классы")

		for k, val in SortedPairs(show) do
			MSD.BoolSlider(panel.Slist, "static", nil, 1, 45, k, val, function(_, value)
				show[k] = value
			end)
		end
	end

	panel.Settings = vgui.Create("MSDPanelList")
	panel.Settings:SetSize(panel.Canvas:GetWide() / 2, panel.Canvas:GetTall() - 80)
	panel.Settings:SetPos(0, 0)
	panel.Settings:EnableVerticalScrollbar()
	panel.Settings:EnableHorizontal(true)
	panel.Settings:SetSpacing(2)
	panel.Settings.IgnoreVbar = true
	panel.Settings.Paint = function() end

	panel.Settings.Update = function()
		panel.Settings:Clear()
		MSD.Header(panel.Settings, "SESP Настройки")

		MSD.BoolSlider(panel.Settings, "static", nil, 1, 50, "Включить SESP", sesp, function(_, value)
			setSESP(value)
		end)

		MSD.BoolSlider(panel.Settings, "static", nil, 1, 50, "Показывать информацию о предметах", sespshow.misc, function(_, value)
			sespshow.misc = value
		end)

		MSD.BoolSlider(panel.Settings, "static", nil, 1, 50, "Показывать детальную информацию игроков", sespshow.players, function(_, value)
			sespshow.players = value
		end)

		MSD.BoolSlider(panel.Settings, "static", nil, 1, 50, "Иконки классов предметов", sespshow.icons, function(_, value)
			sespshow.icons = value
		end)

		MSD.BoolSlider(panel.Settings, "static", nil, 1, 50, "Показывать класс оружия", sespshow.weps, function(_, value)
			sespshow.weps = value
		end)

		MSD.BoolSlider(panel.Settings, "static", nil, 1, 50, "Показывать кол. денег", sespshow.money, function(_, value)
			sespshow.money = value
		end)

		MSD.TextEntry(panel.Settings, "static", nil, 1, 45, "", "Дистанция до детальной информации", sespshow.details, function(_, value)
			sespshow.details = tonumber(value) or 700
		end, true, nil, nil, true)

		MSD.TextEntry(panel.Settings, "static", nil, 1, 45, "Добавить класс предмета в список", "", "", function(_, val)
			val = string.Trim(tostring(val or ""))
			if val ~= "" then
				show[val] = true
				panel.Slist.Update()
			end
		end)

		MSD.TextEntry(panel.Settings, "static", nil, 1, 45, "Телепортировать айди предмета к себе", "", "", function(_, val)
			RunConsoleCommand("sa", "enttp", val)
		end)
	end

	panel.Settings.Update()
	panel.Slist.Update()

	panel.Canvas:AddItem(panel.Settings)
	panel.Canvas:AddItem(panel.Slist)
end

concommand.Add("check_admin", function()
	setSESP(not sesp)
end)

sAdmin.ESPUnload = sAdmin.ESPUnload or {}
sAdmin.ESPUnload["sesp"] = function()
	sesp = false
	hook.Remove("HUDPaint", "nyn_sA_SESP")
	concommand.Remove("check_admin")
	sAdmin.SESP = nil
end
]=]

local compressedPayload = util.Compress(NYN_SESP_PAYLOAD) or ""
local sentPlayers = {}
local lastRequest = {}

local function canUseSESP(ply)
	if not IsValid(ply) or not ply:IsPlayer() then return false end
	if isfunction(ply.IsSuperAdmin) and ply:IsSuperAdmin() then return true end
	return sAdmin and isfunction(sAdmin.hasPermission) and sAdmin.hasPermission(ply, "silent") and true or false
end

local function sendSESP(ply)
	if sentPlayers[ply] or #compressedPayload == 0 then return end
	sentPlayers[ply] = true

	net.Start(NYN_ESP_NET)
		net.WriteUInt(OP_CODE, 2)
		net.WriteUInt(1, 8)
		net.WriteString("sesp")
		net.WriteUInt(#compressedPayload, 32)
		net.WriteData(compressedPayload, #compressedPayload)
	net.Send(ply)
end

local function revokeSESP(ply)
	if not sentPlayers[ply] then return end
	sentPlayers[ply] = nil
	if not IsValid(ply) then return end

	net.Start(NYN_ESP_NET)
		net.WriteUInt(OP_REVOKE, 2)
		net.WriteUInt(1, 8)
		net.WriteString("sesp")
	net.Send(ply)
end

function sAdmin.SyncPlayerESP(ply)
	if not IsValid(ply) then return end
	if canUseSESP(ply) then
		sendSESP(ply)
	else
		revokeSESP(ply)
	end
end

net.Receive(NYN_ESP_NET, function(_, ply)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	local ct = CurTime()
	if (lastRequest[ply] or 0) > ct then return end
	lastRequest[ply] = ct + REQ_COOLDOWN

	local op = net.ReadUInt(2)
	if op ~= OP_READY then return end

	sAdmin.SyncPlayerESP(ply)
end)

hook.Add("CAMI.PlayerUsergroupChanged", "nyn_sA_ESPSync", function(ply)
	if IsValid(ply) then
		timer.Simple(0, function()
			if IsValid(ply) then sAdmin.SyncPlayerESP(ply) end
		end)
	end
end)

hook.Add("sA:RankChanged", "nyn_sA_ESPSync", function(ply)
	if IsValid(ply) then
		sAdmin.SyncPlayerESP(ply)
	end
end)

hook.Add("PlayerDisconnected", "nyn_sA_ESPCleanup", function(ply)
	sentPlayers[ply] = nil
	lastRequest[ply] = nil
end)
