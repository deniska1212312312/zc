--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Компьютеры участка, станции FDNY и ратуши (slawer_mayor_computer),
	районный сейф (slawer_mayor_safe), принтер ратуши (mayor_printer) и
	петиция об отстранении районного администратора (mayor_demote / mayor_demote_self)

	В дампе нет серверной расстановки PermaProps: мониторы и оргтехника стоят
	клиентскими пропами (a_config_gmodla/lua/clprops/day_preset1.lua).
	Компьютеры создаются без отрисовки поверх мониторов на карте, сейф и
	принтер ставятся в кабинетах ратуши. Двигать и удалять их может только
	суперадмин.
---------------------------------------------------------------------------]]

local MODEL_PD = "models/unioncity2/props_unioncity/pd_deskscreen.mdl"
local MODEL_MAYOR = "models/unioncity3/props_interior/monitor.mdl"
local MODEL_SAFE = "models/anthon/safebox.mdl"
local MODEL_PRINTER = "models/props_electronics/printer-1.mdl"
local USE_RANGE = 250 * 250 -- квадрат: клиент закрывает компьютер дальше 200 юнитов
local NPC_RANGE = 300 * 300

local POSITIONS = {
	rp_southside_noire = {
		computers = {
			-- Полицейский участок NYPD
			{Vector(8289.96875, 8054.96875, 240), Angle(0, 180, 0), MODEL_PD},
			{Vector(8607, 8056, 240.125), Angle(0, 180, 0), MODEL_PD},
			{Vector(8210, 8678, 328), Angle(0, 90, 0), MODEL_PD},
			{Vector(8704, 8680, 328), Angle(0, 90, 0), MODEL_PD},
			-- Пожарная часть FDNY
			{Vector(-7474, 4992, 64.34375), Angle(0, 0, 0), MODEL_PD},
			-- Кабинет районного администратора (2 этаж ратуши)
			{Vector(3332.34375, 5020, 262.75), Angle(0, -90, 0), MODEL_MAYOR},
		},
		safes = {
			-- Районный сейф в кабинете администратора (2 этаж ратуши)
			{Vector(3280, 5094, 232), Angle(0, 0, 0), MODEL_SAFE},
		},
		printers = {
			-- Принтер снизу в правом кабинете ратуши от входа (MayorTip2)
			{Vector(2575, 4998, 43), Angle(0, -180, 0), MODEL_PRINTER},
		},
	},
}

-- rp_southside - та же карта под другим именем
POSITIONS.rp_southside = POSITIONS.rp_southside_noire

local STATIC_CLASSES = {
	slawer_mayor_computer = true,
	slawer_mayor_safe = true,
	mayor_printer = true,
}

local function freezeStatic(ent)
	local phys = ent:GetPhysicsObject()

	if IsValid(phys) then
		phys:EnableMotion(false)
	end
end

local function spawnMayorEntities()
	for class in pairs(STATIC_CLASSES) do
		for _, ent in ipairs(ents.FindByClass(class)) do
			if ent.SlawerStatic then ent:Remove() end
		end
	end

	local cfg = POSITIONS[game.GetMap()]
	if not cfg then return end

	for _, v in ipairs(cfg.computers or {}) do
		local ent = ents.Create("slawer_mayor_computer")

		if IsValid(ent) then
			ent:SetModel(v[3] or MODEL_PD)
			ent:SetPos(v[1])
			ent:SetAngles(v[2])
			ent.SlawerStatic = true
			ent:Spawn()
			ent:SetNoDraw(true)
			freezeStatic(ent)
		end
	end

	for _, v in ipairs(cfg.safes or {}) do
		local ent = ents.Create("slawer_mayor_safe")

		if IsValid(ent) then
			ent:SetModel(v[3] or MODEL_SAFE)
			ent:SetPos(v[1])
			ent:SetAngles(v[2])
			ent.SlawerStatic = true
			ent:Spawn()
			freezeStatic(ent)
		end
	end

	for _, v in ipairs(cfg.printers or {}) do
		local ent = ents.Create("mayor_printer")

		if IsValid(ent) then
			ent:SetModel(v[3] or MODEL_PRINTER)
			ent:SetPos(v[1])
			ent:SetAngles(v[2])
			ent.SlawerStatic = true
			ent:Spawn()
			freezeStatic(ent)
		end
	end
end

Slawer.Mayor.SpawnStaticEntities = spawnMayorEntities

-- живой, не в наручниках, не арестован и рядом с любым рабочим компьютером
function Slawer.Mayor:AtComputer(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or not ply:IsFreeman() then return false end

	local pos = ply:GetPos()

	for _, ent in ipairs(ents.FindByClass("slawer_mayor_computer")) do
		if ent:GetPos():DistToSqr(pos) <= USE_RANGE then return true, ent end
	end

	return false
end

-- полицейский рядом с компьютером
function Slawer.Mayor:PoliceAtComputer(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:isCP() then return false end

	return self:AtComputer(ply)
end

-- районный администратор рядом с компьютером
function Slawer.Mayor:MayorAtComputer(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:isMayor() then return false end

	return self:AtComputer(ply)
end

-- сотрудник полиции, FDNY или районный администратор рядом с компьютером
function Slawer.Mayor:GovAtComputer(ply)
	if not IsValid(ply) or not ply:IsPlayer() then return false end
	if not (ply:isCP() or ply:isEMS() or ply:isMayor()) then return false end

	return self:AtComputer(ply)
end

hook.Add("InitPostEntity", "Slawer.Mayor.Computers", spawnMayorEntities)
hook.Add("PostCleanupMap", "Slawer.Mayor.Computers", spawnMayorEntities)

local function protected(ply, ent)
	if IsValid(ent) and ent.SlawerStatic and not (IsValid(ply) and ply:IsSuperAdmin()) then return false end
end

hook.Add("PhysgunPickup", "Slawer.Mayor.Computers", protected)
hook.Add("CanPlayerUnfreeze", "Slawer.Mayor.Computers", protected)
hook.Add("CanDrive", "Slawer.Mayor.Computers", protected)

hook.Add("CanProperty", "Slawer.Mayor.Computers", function(ply, property, ent)
	return protected(ply, ent)
end)

hook.Add("CanTool", "Slawer.Mayor.Computers", function(ply, tr)
	return protected(ply, tr and tr.Entity)
end)

--[[---------------------------------------------------------------------------
	Отставка районного администратора и петиция жителей (диалоги NPC ратуши и улиц)
---------------------------------------------------------------------------]]
local function defaultCharTeam(ply)
	local char = ply:getDarkRPVar("character")
	local def = MCR and MCR.DefTeams and char and MCR.DefTeams[char]

	return def or TEAM_CITIZEN or 1
end

local function nearAnyNPC(ply)
	local pos = ply:GetPos()
	local onMap = false

	for _, npc in ipairs(ents.FindByClass("mcs_npc")) do
		onMap = true

		if npc:GetPos():DistToSqr(pos) <= NPC_RANGE then
			return true
		end
	end

	return not onMap
end

local function currentMayor()
	if not TEAM_MAYOR then return nil end

	local list = team.GetPlayers(TEAM_MAYOR)

	return IsValid(list[1]) and list[1] or nil
end

local function requiredSignatures()
	local power = tonumber(Slawer.Mayor.Power) or 30
	local proyob = tonumber(Slawer.Mayor.Proyob) or 0
	local effective = math.max(power - proyob * 10, 10)

	return math.max(2, math.ceil(effective / 10))
end

function Slawer.Mayor:DemoteMayor(mayor, reason)
	if not IsValid(mayor) or not mayor:isMayor() then return false end

	mayor:ChangeTeam(defaultCharTeam(mayor), true)
	mayor:SetSelfDarkRPVar("salary", 0)

	if mayor.TeamBan and TEAM_MAYOR then
		mayor:TeamBan(TEAM_MAYOR, 1800, false)
	end

	self.Petition = 0
	self.Petitioner = {}
	self.Proyob = 0

	if reason and reason ~= "" then
		DarkRP.notifyAll(0, 5, reason)
	end

	return true
end

-- добровольный уход с должности через секретаря ратуши
concommand.Add("mayor_demote_self", function(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:isMayor() or not ply:IsFreeman() then return end
	if DarkRP.NetDelay and DarkRP.NetDelay(ply, 2) then return end
	if not nearAnyNPC(ply) then return end

	Slawer.Mayor:DemoteMayor(ply, "Районный администратор сложил полномочия!")
	DarkRP.log("other", ply, nil, "добровольно покинул пост районного администратора")
end)

-- подпись жителя под петицией за отстранение районного администратора
concommand.Add("mayor_demote", function(ply)
	if not IsValid(ply) or not ply:IsPlayer() or ply.DarkRPUnInitialized or not ply:IsFreeman() then return end
	if ply:isMayor() then return end
	if DarkRP.NetDelay and DarkRP.NetDelay(ply, 2) then return end
	if not nearAnyNPC(ply) then return end

	local mayor = currentMayor()
	if not mayor then return end

	Slawer.Mayor.Petitioner = Slawer.Mayor.Petitioner or {}

	local sid = ply:SteamID()

	if Slawer.Mayor.Petitioner[sid] then
		DarkRP.notify(ply, 1, 4, "Вы уже оставляли подпись под петицией!")
		return
	end

	Slawer.Mayor.Petitioner[sid] = true
	Slawer.Mayor.Petition = (tonumber(Slawer.Mayor.Petition) or 0) + 1

	local need = requiredSignatures()

	DarkRP.log("other", ply, mayor, string.format("подписал петицию за отстранение (%d/%d)", Slawer.Mayor.Petition, need))

	if Slawer.Mayor.Petition >= need then
		Slawer.Mayor:DemoteMayor(mayor, "Районный администратор отстранён от должности по петиции жителей!")
	else
		DarkRP.notify(ply, 0, 4, string.format("Подпись учтена (%d из %d).", Slawer.Mayor.Petition, need))
	end
end)
