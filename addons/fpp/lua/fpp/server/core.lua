--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	FPP: защита и владение (серверная часть)

	Защита: хуки физгана, грави-пушки, тулгана, свойств, управления (drive),
	редактирования переменных, использования и урона. Хук запрещает (false),
	только когда FPP.plyCanTouchEnt (server/ownability.lua) не разрешает;
	иначе он ничего не возвращает и решают остальные хуки и гейммод.
	Физган на игроках: true, если у админа есть право sAdmin phys_players,
	он может трогать цель по иммунитету и не выключил cl_pickupplayers.

	Владение: предмет без владельца получает его при спавне из меню Q
	(PlayerSpawned*), при записи в отмену и очистку (undo, cleanup - так
	владельца получают предметы инструментов) и при вставке дупликатором.
	Остальной код ставит владельца сам через ent:CPPISetOwner.

	Дупликатор: кроме списка Spawning1 и запрета оружия из настроек автора,
	вставить можно только то, что игрок может заспавнить обычным путём.
	Предмет без своей функции создания дупликатор делает сам, без проверок
	спавна, - иначе вставкой можно размножить деньги, товар и кассы.

	Отключение: предметы уходят резервному игроку (FPP_FallbackOwner) или
	ждут хозяина cleanupdisconnectedtime секунд и удаляются; вернувшийся
	игрок получает их обратно. Смена персонажа предметы не трогает: они на
	аккаунте (ваш ответ к 11.3: «При смени персонажа никакие предметы не исчезают»).
	Не удаляются: предметы карты, PermaProps и оружие в чужих руках - у них
	только снимается владелец.
---------------------------------------------------------------------------]]
FPP = FPP or {}
FPP.Protect = FPP.Protect or {}
FPP.Original = FPP.Original or {}

local function on(value)
	return value ~= nil and value ~= 0 and value ~= false
end

-- уведомления только с текстами автора (FPP.CheckTool, инструмент shareprops)
function FPP.Notify(ply, text, ok)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	if DarkRP and DarkRP.notify then
		DarkRP.notify(ply, ok and 0 or 1, 4, text)
		return
	end

	ply:ChatPrint(text)
end

--[[---------------------------------------------------------------------------
	Защита
---------------------------------------------------------------------------]]
function FPP.Protect.PhysgunPickup(ply, ent)
	if not IsValid(ply) or not IsValid(ent) then return end

	if ent:IsPlayer() then
		if FPP.canPickupPlayer(ply, ent) then return true end
		return
	end

	if not FPP.plyCanTouchEnt(ply, ent, "Physgun") then return false end
end

-- перезарядка физгана размораживает связанные предметы по одному
function FPP.Protect.CanPlayerUnfreeze(ply, ent)
	if not on(FPP.Settings.FPP_PHYSGUN1.reloadprotection) then return end
	if not IsValid(ent) then return end

	if not FPP.plyCanTouchEnt(ply, ent, "Physgun") then return false end
end

function FPP.Protect.GravGunPickupAllowed(ply, ent)
	if not IsValid(ent) then return end

	if not FPP.plyCanTouchEnt(ply, ent, "Gravgun") then return false end
end

function FPP.Protect.GravGunPunt(ply, ent)
	if on(FPP.Settings.FPP_GRAVGUN1.noshooting) then return false end
	if not IsValid(ent) then return end

	if not FPP.plyCanTouchEnt(ply, ent, "Gravgun") then return false end
end

-- trace - из хука CanTool, ent - из ent:CPPICanTool (sh_cppi.lua автора)
function FPP.Protect.CanTool(ply, trace, tool, ent)
	if not IsValid(ply) or not ply:IsPlayer() then return end

	tool = string.lower(tostring(tool or ""))

	if not FPP.CheckTool(ply, tool) then return false end

	if not IsValid(ent) and istable(trace) then
		ent = trace.Entity
	end

	if IsValid(ent) and not FPP.plyCanTouchEnt(ply, ent, "Toolgun") then return false end
end

function FPP.Protect.CanProperty(ply, property, ent)
	if not IsValid(ply) or not IsValid(ent) then return end

	if not FPP.plyCanTouchEnt(ply, ent, "Toolgun") then return false end
end

function FPP.Protect.CanDrive(ply, ent)
	if not IsValid(ply) or not IsValid(ent) then return end

	if not FPP.plyCanTouchEnt(ply, ent, "Physgun") then return false end
end

function FPP.Protect.CanEditVariable(ent, ply)
	if FPP.Protect.CanProperty(ply, "editentity", ent) == false then return false end
end

-- PlayerUse зовётся каждый тик, пока игрок держит E: без защиты - сразу выход
function FPP.Protect.PlayerUse(ply, ent)
	if not on(FPP.Settings.FPP_PLAYERUSE1.toggle) then return end
	if not IsValid(ply) or not IsValid(ent) then return end

	if not FPP.plyCanTouchEnt(ply, ent, "PlayerUse") then return false end
end

-- классы машин simfphys, чей урон обрабатывает сама физика/система повреждений авто
local VEHICLE_DAMAGE_CLASSES = {
	gmod_sent_vehicle_fphysics_base = true,
	gmod_sent_vehicle_fphysics_wheel = true,
	gmod_sent_vehicle_fphysics_gib = true,
}

-- true - урон не проходит. Игроков, NPC, некстботов и машины simfphys защита пропов не блокирует
function FPP.Protect.EntityTakeDamage(target, dmg)
	local settings = FPP.Settings.FPP_ENTITYDAMAGE1
	if not on(settings.toggle) then return end
	if not IsValid(target) or target:IsPlayer() or target:IsNPC() or target:IsNextBot() then return end

	local targetClass = string.lower(target:GetClass())
	if VEHICLE_DAMAGE_CLASSES[targetClass] and not (FPP.Blocked.entitydamage1 and FPP.Blocked.entitydamage1[targetClass]) then
		return
	end

	local attacker = dmg:GetAttacker()
	if not IsValid(attacker) then return end

	if attacker:IsPlayer() then
		if not FPP.plyCanTouchEnt(attacker, target, "EntityDamage") then return true end
		return
	end

	-- урон предметом (брошенный проп, машина) - по правам его владельца
	if not on(settings.protectpropdamage) then return end

	local owner = attacker.FPPOwner

	if IsValid(owner) and owner:IsPlayer() and not FPP.plyCanTouchEnt(owner, target, "EntityDamage") then
		return true
	end
end

hook.Add("PhysgunPickup", "FPP.Protect", function(ply, ent)
	return FPP.Protect.PhysgunPickup(ply, ent)
end)

hook.Add("CanPlayerUnfreeze", "FPP.Protect", function(ply, ent, phys)
	return FPP.Protect.CanPlayerUnfreeze(ply, ent, phys)
end)

hook.Add("GravGunPickupAllowed", "FPP.Protect", function(ply, ent)
	return FPP.Protect.GravGunPickupAllowed(ply, ent)
end)

hook.Add("GravGunPunt", "FPP.Protect", function(ply, ent)
	return FPP.Protect.GravGunPunt(ply, ent)
end)

hook.Add("CanTool", "FPP.Protect", function(ply, trace, mode)
	return FPP.Protect.CanTool(ply, trace, mode)
end)

hook.Add("CanProperty", "FPP.Protect", function(ply, property, ent)
	return FPP.Protect.CanProperty(ply, property, ent)
end)

hook.Add("CanDrive", "FPP.Protect", function(ply, ent)
	return FPP.Protect.CanDrive(ply, ent)
end)

hook.Add("CanEditVariable", "FPP.Protect", function(ent, ply)
	return FPP.Protect.CanEditVariable(ent, ply)
end)

hook.Add("PlayerUse", "FPP.Protect", function(ply, ent)
	return FPP.Protect.PlayerUse(ply, ent)
end)

hook.Add("EntityTakeDamage", "FPP.Protect", function(target, dmg)
	return FPP.Protect.EntityTakeDamage(target, dmg)
end)

--[[---------------------------------------------------------------------------
	Заблокированные модели
	Пропы проверяются всегда, рэгдоллы, эффекты, машины, NPC и сущности -
	если не включено «Apply to props only». Отказ - молча.
---------------------------------------------------------------------------]]
local function blockedForAll(model)
	if on(FPP.Settings.FPP_BLOCKMODELSETTINGS1.propsonly) then return false end

	return FPP.IsBlockedModel(model)
end

hook.Add("PlayerSpawnProp", "FPP.BlockedModels", function(ply, model)
	if FPP.IsBlockedModel(model) then return false end
end)

hook.Add("PlayerSpawnRagdoll", "FPP.BlockedModels", function(ply, model)
	if blockedForAll(model) then return false end
end)

hook.Add("PlayerSpawnEffect", "FPP.BlockedModels", function(ply, model)
	if blockedForAll(model) then return false end
end)

hook.Add("PlayerSpawnVehicle", "FPP.BlockedModels", function(ply, model)
	if blockedForAll(model) then return false end
end)

--[[---------------------------------------------------------------------------
	Владение
---------------------------------------------------------------------------]]
-- владелец ставится только предмету, у которого его ещё нет
function FPP.SetOwnerIfNone(ply, ent)
	if not IsValid(ply) or not ply:IsPlayer() then return end
	if not IsEntity(ent) or not IsValid(ent) or ent:IsPlayer() then return end
	if ent.FPPOwner ~= nil then return end

	ent:CPPISetOwner(ply)
end

local setOwner = FPP.SetOwnerIfNone

hook.Add("PlayerSpawnedProp", "FPP.Owner", function(ply, model, ent)
	setOwner(ply, ent)
	FPP.AntiSpam.CreateEntity(ply, ent)
end)

hook.Add("PlayerSpawnedRagdoll", "FPP.Owner", function(ply, model, ent)
	setOwner(ply, ent)
	FPP.AntiSpam.CreateEntity(ply, ent)
end)

hook.Add("PlayerSpawnedEffect", "FPP.Owner", function(ply, model, ent)
	setOwner(ply, ent)
	FPP.AntiSpam.CreateEntity(ply, ent)
end)

hook.Add("PlayerSpawnedVehicle", "FPP.Owner", function(ply, ent)
	setOwner(ply, ent)
end)

hook.Add("PlayerSpawnedSWEP", "FPP.Owner", function(ply, ent)
	setOwner(ply, ent)
end)

-- модель NPC и сущности известна только после спавна
local function spawnedWithModel(ply, ent)
	setOwner(ply, ent)

	if IsValid(ent) and blockedForAll(ent:GetModel()) then
		ent:Remove()
	end
end

hook.Add("PlayerSpawnedNPC", "FPP.Owner", spawnedWithModel)
hook.Add("PlayerSpawnedSENT", "FPP.Owner", spawnedWithModel)

-- предметы инструментов: ply:AddCleanup и запись в отмену
FPP.Original.CleanupAdd = FPP.Original.CleanupAdd or cleanup.Add

function cleanup.Add(ply, kind, ent, ...)
	setOwner(ply, ent)

	return FPP.Original.CleanupAdd(ply, kind, ent, ...)
end

FPP.Original.UndoCreate = FPP.Original.UndoCreate or undo.Create
FPP.Original.UndoAddEntity = FPP.Original.UndoAddEntity or undo.AddEntity
FPP.Original.UndoSetPlayer = FPP.Original.UndoSetPlayer or undo.SetPlayer
FPP.Original.UndoFinish = FPP.Original.UndoFinish or undo.Finish

local currentUndo

function undo.Create(...)
	currentUndo = {ents = {}}

	return FPP.Original.UndoCreate(...)
end

function undo.AddEntity(ent, ...)
	if currentUndo and IsEntity(ent) then
		currentUndo.ents[#currentUndo.ents + 1] = ent
	end

	return FPP.Original.UndoAddEntity(ent, ...)
end

function undo.SetPlayer(ply, ...)
	if currentUndo then currentUndo.ply = ply end

	return FPP.Original.UndoSetPlayer(ply, ...)
end

function undo.Finish(...)
	local data = currentUndo
	currentUndo = nil

	if data and IsValid(data.ply) then
		for _, ent in ipairs(data.ents) do
			setOwner(data.ply, ent)
		end
	end

	return FPP.Original.UndoFinish(...)
end

--[[---------------------------------------------------------------------------
	Дупликатор
---------------------------------------------------------------------------]]
local function listEntry(listName, class)
	if list.GetEntry then return list.GetEntry(listName, class) end

	return list.Get(listName)[class]
end

-- можно ли заспавнить класс обычным путём (как в commands.lua basebox);
-- nil - обычного пути нет
local function canSpawnNormally(ply, class)
	local isAdmin = ply:IsAdmin()

	local swep = weapons.GetStored(class)

	if swep then
		local entry = listEntry("Weapon", class)
		if not entry then return nil end
		if (not entry.Spawnable and not isAdmin) or (entry.AdminOnly and not isAdmin) then return false end

		return gamemode.Call("PlayerSpawnSWEP", ply, class, entry) and true or false
	end

	if scripted_ents.GetStored(class) then
		if not isfunction(scripted_ents.GetMember(class, "SpawnFunction")) then return nil end
		if not scripted_ents.GetMember(class, "Spawnable") and not isAdmin then return false end
		if scripted_ents.GetMember(class, "AdminOnly") and not isAdmin then return false end
	else
		local entry = listEntry("SpawnableEntities", class)
		if not entry then return nil end
		if entry.AdminOnly and not isAdmin then return false end
	end

	return gamemode.Call("PlayerSpawnSENT", ply, class) and true or false
end

function FPP.CanDuplicate(ply, class)
	if not isstring(class) or class == "" then return false end

	class = string.lower(class)

	local settings = FPP.Settings.FPP_TOOLGUN1
	local admin = FPP.GetInfo(ply).admin

	if on(settings.duplicatorprotect) then
		local listed = FPP.Blocked.spawning1[class] == true
		local blocked = listed

		if on(settings.spawniswhitelist) then blocked = not listed end

		if blocked and not (admin and on(settings.spawnadmincanblocked)) then return false end
	end

	if on(settings.duplicatenoweapons) and (weapons.GetStored(class) or string.find(class, "weapon", 1, true))
		and not (admin and on(settings.spawnadmincanweapon)) then
		return false
	end

	if duplicator.FindEntityClass(class) then return true end

	local normal = canSpawnNormally(ply, class)
	if normal == nil then return ply:IsSuperAdmin() end

	return normal
end

-- счётчик вложенности: антиспам не считает пропы, вставленные дупликатором
FPP.DupeDepth = FPP.DupeDepth or 0

function FPP.WithDupe(fn, ...)
	FPP.DupeDepth = FPP.DupeDepth + 1

	local result = {pcall(fn, ...)}

	FPP.DupeDepth = math.max(FPP.DupeDepth - 1, 0)

	if not result[1] then error(result[2], 0) end

	return unpack(result, 2, table.maxn(result))
end

FPP.Original.CreateEntityFromTable = FPP.Original.CreateEntityFromTable or duplicator.CreateEntityFromTable

function duplicator.CreateEntityFromTable(ply, entTable, ...)
	local valid = IsValid(ply) and ply:IsPlayer()

	if valid and (not istable(entTable) or not FPP.CanDuplicate(ply, entTable.Class)) then
		return nil
	end

	local ent = FPP.WithDupe(FPP.Original.CreateEntityFromTable, ply, entTable, ...)

	if valid then setOwner(ply, ent) end

	return ent
end

--[[---------------------------------------------------------------------------
	Удаление предметов игрока
---------------------------------------------------------------------------]]
function FPP.OwnedEntities(ply)
	local list = {}

	for _, ent in ipairs(ents.GetAll()) do
		if ent.FPPOwner == ply and ent ~= ply then list[#list + 1] = ent end
	end

	return list
end

-- предметы карты, PermaProps и оружие в чужих руках не удаляются
local function keepOnCleanup(ent)
	if ent:IsPlayer() or ent.PermaProps then return true end
	if ent:CreatedByMap() or ent:MapCreationID() > 0 then return true end
	if ent:IsWeapon() and IsValid(ent:GetOwner()) then return true end

	return false
end

function FPP.RemoveOwnedEntity(ent)
	if not IsValid(ent) then return false end

	if keepOnCleanup(ent) then
		ent:CPPISetOwner(nil)
		return false
	end

	ent:Remove()

	return true
end

function FPP.RemoveEntities(list)
	local count = 0

	for _, ent in ipairs(list) do
		if FPP.RemoveOwnedEntity(ent) then count = count + 1 end
	end

	return count
end

-- предметы отключившихся: владелец не на сервере, SteamID известен
function FPP.DisconnectedEntities(sid)
	local list = {}

	for _, ent in ipairs(ents.GetAll()) do
		if ent.FPPOwnerID ~= nil and (sid == nil or ent.FPPOwnerID == sid) and not IsValid(ent.FPPOwner) then
			list[#list + 1] = ent
		end
	end

	return list
end

local function cleanupTimer(sid)
	return "FPP_Cleanup_" .. sid
end

hook.Add("PlayerDisconnected", "FPP.Disconnect", function(ply)
	ply.FPP_Ready = nil

	for _, v in ipairs(player.GetAll()) do
		if v ~= ply then
			if v.Buddies then v.Buddies[ply] = nil end
			if v.FPP_Fallback == ply then v.FPP_Fallback = nil end
		end
	end

	local owned = FPP.OwnedEntities(ply)
	if #owned == 0 then return end

	local fallback = ply.FPP_Fallback

	if IsValid(fallback) and fallback ~= ply and fallback:IsPlayer() then
		local name = ply.SteamName and ply:SteamName() or ply:Nick()

		for _, ent in ipairs(owned) do
			ent:CPPISetOwner(fallback)
			ent:SetNW2String("FPP_OriginalOwner", name)
		end

		return
	end

	local global = FPP.Settings.FPP_GLOBALSETTINGS1

	if on(global.freezedisconnected) then
		for _, ent in ipairs(owned) do
			for i = 0, ent:GetPhysicsObjectCount() - 1 do
				local phys = ent:GetPhysicsObjectNum(i)
				if IsValid(phys) then phys:EnableMotion(false) end
			end
		end
	end

	if on(global.cleanupdisconnected) and (on(global.cleanupadmin) or not FPP.GetInfo(ply).admin) then
		local sid = ply:SteamID()

		timer.Create(cleanupTimer(sid), math.max(tonumber(global.cleanupdisconnectedtime) or 0, 0), 1, function()
			FPP.RemoveEntities(FPP.DisconnectedEntities(sid))
		end)
	end
end)

-- вернувшийся игрок получает свои предметы обратно (у ботов один SteamID)
hook.Add("PlayerInitialSpawn", "FPP.Reconnect", function(ply)
	if ply:IsBot() then return end

	local sid = ply:SteamID()
	timer.Remove(cleanupTimer(sid))

	for _, ent in ipairs(FPP.DisconnectedEntities(sid)) do
		ent:CPPISetOwner(ply)
	end
end)

-- FPP_Cleanup disconnected | FPP_Cleanup <UserID>
concommand.Add("FPP_Cleanup", function(ply, _, args)
	if not FPP.HasPrivilege(ply, "FPP_Cleanup") then return end

	local what = args[1]

	if what == "disconnected" then
		local count = FPP.RemoveEntities(FPP.DisconnectedEntities())
		FPP.AdminLog(ply, "удалил предметы отключившихся игроков: " .. count)
		return
	end

	local target = Player(math.floor(tonumber(what) or -1))
	if not IsValid(target) then return end

	if IsValid(ply) and sAdmin and sAdmin.canTarget and not sAdmin.canTarget(ply, target) then return end

	local count = FPP.RemoveEntities(FPP.OwnedEntities(target))
	FPP.AdminLog(ply, "удалил предметы игрока: " .. count, target)
end)

-- резервный игрок: -1 - нет
concommand.Add("FPP_FallbackOwner", function(ply, _, args)
	if not IsValid(ply) then return end

	local uid = math.floor(tonumber(args[1]) or -1)

	if uid == -1 then
		ply.FPP_Fallback = nil
		return
	end

	local target = Player(uid)
	if not IsValid(target) or target == ply then return end

	ply.FPP_Fallback = target
end)
