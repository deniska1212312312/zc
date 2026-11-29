--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	FPP: антиспам (серверная часть)

	Настройки FPP_ANTISPAM1 из меню автора:
	- antispawninprop: проп, заспавненный внутри игрока или другого пропа,
	  удаляется;
	- bigpropantispam, bigpropwait, bigpropsize: большой проп (объём больше
	  10^bigpropsize) можно ставить не чаще раза в bigpropwait секунд;
	- smallpropdowngradecount, smallpropghostlimit, smallpropdenylimit:
	  у игрока есть счёт спавна: +1 за проп, минус smallpropdowngradecount
	  в секунду. Выше ghostlimit проп становится «призраком» (полупрозрачный,
	  заморожен, сквозь него проходят) до первого поднятия физганом или
	  грави-пушкой, выше denylimit - удаляется;
	- duplicatorlimit: столько вставок дупликатором подряд, дальше вставка
	  не проходит, пока счёт не упадёт (0.5 в секунду).
	Считаются пропы, рэгдоллы и эффекты, о которых гейммод сообщает хуками
	PlayerSpawnedProp/Ragdoll/Effect (меню Q, MakeProp); проп, убранный
	антиспамом, тоже прибавляет к счёту. Предметы, вставленные дупликатором,
	в счёт спавна не идут - у вставок свой счёт. Касается всех, включая
	админов. Отказ - молча.
---------------------------------------------------------------------------]]
FPP = FPP or {}
FPP.AntiSpam = FPP.AntiSpam or {}
FPP.Original = FPP.Original or {}

-- самое медленное падение счёта спавна (если в меню выставлен 0)
local MIN_DOWNGRADE = 0.1
-- падение счёта вставок дупликатором в секунду
local DUPE_DOWNGRADE = 0.5
-- прозрачность призрака
local GHOST_ALPHA = 150
-- насколько глубоко (доля размера) проп должен зайти в другой
local INSIDE_MARGIN = 0.1

local function on(value)
	return value ~= nil and value ~= 0 and value ~= false
end

local function num(value)
	return tonumber(value) or 0
end

--[[---------------------------------------------------------------------------
	Призраки
---------------------------------------------------------------------------]]
function FPP.AntiSpam.Ghost(ent)
	if not IsValid(ent) or ent.FPP_Ghost then return end

	local color = ent:GetColor()
	local ghost = {
		group = ent:GetCollisionGroup(),
		alpha = color.a,
		mode = ent:GetRenderMode(),
		motion = {},
	}

	for i = 0, ent:GetPhysicsObjectCount() - 1 do
		local phys = ent:GetPhysicsObjectNum(i)

		if IsValid(phys) then
			ghost.motion[i] = phys:IsMotionEnabled()
			phys:EnableMotion(false)
		end
	end

	ent.FPP_Ghost = ghost

	ent:SetCollisionGroup(COLLISION_GROUP_WORLD)
	ent:SetRenderMode(RENDERMODE_TRANSALPHA)
	ent:SetColor(Color(color.r, color.g, color.b, math.min(color.a, GHOST_ALPHA)))
end

-- цвет, выставленный за это время инструментом, сохраняется
function FPP.AntiSpam.UnGhost(ent)
	if not IsValid(ent) then return end

	local ghost = ent.FPP_Ghost
	if not ghost then return end

	ent.FPP_Ghost = nil

	if ent:GetCollisionGroup() == COLLISION_GROUP_WORLD then
		ent:SetCollisionGroup(ghost.group)
	end

	if ent:GetRenderMode() == RENDERMODE_TRANSALPHA then
		ent:SetRenderMode(ghost.mode)
	end

	local color = ent:GetColor()
	ent:SetColor(Color(color.r, color.g, color.b, ghost.alpha))

	for i, enabled in pairs(ghost.motion) do
		local phys = ent:GetPhysicsObjectNum(i)

		if enabled and IsValid(phys) then
			phys:EnableMotion(true)
			phys:Wake()
		end
	end
end

hook.Add("OnPhysgunPickup", "FPP.AntiSpam", function(ply, ent)
	FPP.AntiSpam.UnGhost(ent)
end)

hook.Add("GravGunOnPickedUp", "FPP.AntiSpam", function(ply, ent)
	FPP.AntiSpam.UnGhost(ent)
end)

--[[---------------------------------------------------------------------------
	Проп внутри игрока или другого пропа
	Сравниваются центры: центр одного внутри коробки другого (с отступом
	INSIDE_MARGIN). Поставленные вплотную пропы так не считаются.
---------------------------------------------------------------------------]]
local PASSABLE_GROUP = {
	[COLLISION_GROUP_WORLD] = true,
	[COLLISION_GROUP_DEBRIS] = true,
	[COLLISION_GROUP_DEBRIS_TRIGGER] = true,
	[COLLISION_GROUP_IN_VEHICLE] = true,
}

local function insideBox(pos, ent)
	local lp = ent:WorldToLocal(pos)
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	local size = maxs - mins
	local mx, my, mz = size.x * INSIDE_MARGIN, size.y * INSIDE_MARGIN, size.z * INSIDE_MARGIN

	return lp.x > mins.x + mx and lp.x < maxs.x - mx
		and lp.y > mins.y + my and lp.y < maxs.y - my
		and lp.z > mins.z + mz and lp.z < maxs.z - mz
end

local function blocksSpawn(ent, other)
	if other == ent or not IsValid(other) then return false end

	if other:IsPlayer() then
		return other:Alive() and not other:InVehicle()
	end

	if other:GetMoveType() ~= MOVETYPE_VPHYSICS or other:IsWeapon() then return false end
	if other:GetSolid() == SOLID_NONE or PASSABLE_GROUP[other:GetCollisionGroup()] then return false end
	if other:GetParent() == ent or ent:GetParent() == other then return false end

	return true
end

local function spawnedInside(ent)
	local mins, maxs = ent:WorldSpaceAABB()
	local center = ent:WorldSpaceCenter()

	for _, other in ipairs(ents.FindInBox(mins, maxs)) do
		if blocksSpawn(ent, other) and (insideBox(other:WorldSpaceCenter(), ent) or insideBox(center, other)) then
			return true
		end
	end

	return false
end

--[[---------------------------------------------------------------------------
	Спавн
---------------------------------------------------------------------------]]
local function isBig(ent, settings)
	local phys = ent:GetPhysicsObject()
	if not IsValid(phys) then return false end

	local volume = phys:GetVolume()

	return isnumber(volume) and volume > 10 ^ num(settings.bigpropsize)
end

-- текущий счёт спавна игрока с учётом падения за прошедшее время
local function spawnScore(ply, now, settings)
	local rate = math.max(num(settings.smallpropdowngradecount), MIN_DOWNGRADE)
	local last = ply.FPP_SpamTime or now

	return math.max((ply.FPP_Spam or 0) - (now - last) * rate, 0)
end

-- зовётся из хуков PlayerSpawned* (server/core.lua) после выдачи владельца
function FPP.AntiSpam.CreateEntity(ply, ent)
	if not IsValid(ply) or not ply:IsPlayer() or not IsValid(ent) then return end

	local settings = FPP.Settings.FPP_ANTISPAM1
	if not on(settings.toggle) or (FPP.DupeDepth or 0) > 0 then return end

	if on(settings.antispawninprop) and spawnedInside(ent) then
		ent:Remove()
		return
	end

	local now = CurTime()

	if on(settings.bigpropantispam) and isBig(ent, settings) then
		local last = ply.FPP_LastBigProp
		ply.FPP_LastBigProp = now

		if last and now - last < num(settings.bigpropwait) then
			ent:Remove()
			return
		end
	end

	local score = spawnScore(ply, now, settings) + 1
	ply.FPP_Spam = score
	ply.FPP_SpamTime = now

	if score > num(settings.smallpropdenylimit) then
		ent:Remove()
		return
	end

	if score > num(settings.smallpropghostlimit) then
		FPP.AntiSpam.Ghost(ent)
	end
end

--[[---------------------------------------------------------------------------
	Дупликатор
	Вставка без игрока (сохранение карты basebox) не считается.
---------------------------------------------------------------------------]]
function FPP.AntiSpam.DuplicatorAllowed(ply)
	local settings = FPP.Settings.FPP_ANTISPAM1
	if not on(settings.toggle) then return true end

	local now = CurTime()
	local last = ply.FPP_DupeSpamTime or now
	local score = math.max((ply.FPP_DupeSpam or 0) - (now - last) * DUPE_DOWNGRADE, 0)

	ply.FPP_DupeSpamTime = now

	if score >= num(settings.duplicatorlimit) then
		ply.FPP_DupeSpam = score
		return false
	end

	ply.FPP_DupeSpam = score + 1

	return true
end

FPP.Original.DupePaste = FPP.Original.DupePaste or duplicator.Paste

function duplicator.Paste(ply, entities, constraints, ...)
	if IsValid(ply) and ply:IsPlayer() and not FPP.AntiSpam.DuplicatorAllowed(ply) then
		return {}, {}
	end

	return FPP.WithDupe(FPP.Original.DupePaste, ply, entities, constraints, ...)
end
