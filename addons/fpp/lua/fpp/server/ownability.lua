--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	FPP: права касания (серверная часть)

	FPP.plyCanTouchEnt(ply, ent, вид) - может ли игрок трогать предмет:
	Physgun, Gravgun, Toolgun, PlayerUse или EntityDamage. Сервер считает
	права при каждой проверке заново; клиенту уходит копия для подсказок.

	Порядок проверки (по настройкам из меню автора):
	1. Игрок: физганом - только с правом sAdmin phys_players, по иммунитету
	   и если не выключено «Включить поднятие игроков» (cl_pickupplayers);
	   тулганом и грави-пушкой - никому.
	2. PermaProps: физганом нельзя никому, тулганом - только суперадмину
	   (как в хуках инструмента permaprops).
	3. Защита этого вида выключена (toggle) - можно.
	4. Класс в списке блокировки (при белом списке - не в нём): можно, только
	   если разрешено всем (canblocked) или админам (admincanblocked).
	5. Свой предмет - можно.
	6. Предмет мира (без владельца): worldprops или админ с adminworldprops.
	7. Чужой предмет, в том числе отключившегося игрока: можно, если владелец
	   поделился им (инструмент shareprops), игрок у владельца в друзьях по
	   этому виду (меню Buddies) или это админ при adminall.
	8. checkconstrained: предмет, связанный констрейнтами, можно трогать,
	   только если можно трогать все предметы связки.
	Личные настройки игрока (FPP_PrivateSettings_*) только запрещают.
	Админ - привилегия CAMI FPP_TouchOtherPlayersProps.

	Клиенту (net FPP_TouchabilityData) уходят записи: номер предмета (UInt 32),
	номер владельца (UInt 32, 0 - нет), биты прав (UInt 5) и причины по 4 бита
	на вид (UInt 20), после каждой записи бит «последняя». Без записи клиент
	автора считает, что трогать нельзя, поэтому записи уходят для всех
	игроков и предметов с моделью. Пересчёт идёт в Think с ограничением
	времени на тик, уходят только изменившиеся записи.
---------------------------------------------------------------------------]]
FPP = FPP or {}
FPP.TouchQueues = FPP.TouchQueues or {}
FPP.TouchPending = FPP.TouchPending or {}
-- удалённый предмет до конца кадра ещё IsValid, и его констрейнты ещё на
-- месте: связанные с ним предметы пересчитываются, когда он уже исчез
FPP.TouchAfterRemove = FPP.TouchAfterRemove or {}

-- виды касания в порядке битов клиента автора
local TYPE_LIST = {}
local TYPES = {}

for i, name in ipairs({"Physgun", "Gravgun", "Toolgun", "PlayerUse", "EntityDamage"}) do
	local t = {
		name = name,
		bit = 2 ^ (i - 1),
		mult = 16 ^ (i - 1),
		kind = "FPP_" .. string.upper(name) .. "1",
		list = string.lower(name) .. "1",
		buddy = string.lower(name),
		share = "Share" .. name .. "1",
	}

	TYPE_LIST[i] = t
	TYPES[name] = t
end

local ALL_BITS = 31

-- причины - номера из клиента автора
local REASON_OWNER = 1
local REASON_WORLD = 2
local REASON_DISCONNECTED = 3
local REASON_BLOCKED = 4
local REASON_CONSTRAINED = 5
local REASON_BUDDY = 6
local REASON_SHARED = 7
local REASON_PLAYER = 8

local PRIVATE = {"OwnProps", "WorldProps", "OtherPlayerProps", "BlockedProps"}

-- время на пересчёт за тик, минимум записей за тик, записей в сообщении
local BUDGET = 0.002
local MIN_PER_TICK = 20
local MAX_RECORDS = 1500

-- не уходят клиенту: служебные сущности игрока
local SKIP_CLASS = {
	viewmodel = true,
	predicted_viewmodel = true,
	gmod_hands = true,
	physgun_beam = true,
}

local function on(value)
	return value ~= nil and value ~= 0 and value ~= false
end

--[[---------------------------------------------------------------------------
	Сведения об игроке: права и личные настройки
---------------------------------------------------------------------------]]
function FPP.RefreshInfo(ply)
	local info = {
		admin = FPP.HasPrivilege(ply, "FPP_TouchOtherPlayersProps"),
		superadmin = ply:IsSuperAdmin(),
		pickup = ply:GetInfoNum("cl_pickupplayers", 1) ~= 0,
		private = {},
		time = CurTime(),
	}

	if sAdmin and sAdmin.hasPermission then
		local superUsers = sAdmin.config and sAdmin.config.super_users

		info.physPlayers = sAdmin.hasPermission(ply, "phys_players") and true or false
		info.immunity = tonumber(sAdmin.hasPermission(ply, "immunity")) or 0
		info.superUser = istable(superUsers) and superUsers[ply:SteamID64()] and true or false
	else
		info.physPlayers = ply:IsAdmin()
		info.immunity = 0
		info.superUser = false
	end

	for _, name in ipairs(PRIVATE) do
		info.private[name] = ply:GetInfoNum("FPP_PrivateSettings_" .. name, 0) ~= 0
	end

	ply.FPP_Info = info

	return info
end

-- сведения не старше maxAge секунд
function FPP.GetInfo(ply, maxAge)
	local info = ply.FPP_Info
	if info and CurTime() - info.time < (maxAge or 1) then return info end

	return FPP.RefreshInfo(ply)
end

local function flag(value)
	return value and 1 or 0
end

local function infoKey(info)
	local p = info.private

	return table.concat({
		flag(info.admin), flag(info.superadmin), flag(info.physPlayers), flag(info.pickup),
		flag(info.superUser), info.immunity,
		flag(p.OwnProps), flag(p.WorldProps), flag(p.OtherPlayerProps), flag(p.BlockedProps),
	}, ":")
end

-- физган на игроке
function FPP.canPickupPlayer(ply, target, info)
	if not IsValid(ply) or not ply:IsPlayer() then return false end
	if not IsValid(target) or not target:IsPlayer() or target == ply then return false end

	info = info or FPP.GetInfo(ply)
	if not info.physPlayers or not info.pickup then return false end

	if sAdmin and sAdmin.canTarget then
		return sAdmin.canTarget(ply, target) and true or false
	end

	return true
end

--[[---------------------------------------------------------------------------
	Расчёт прав
---------------------------------------------------------------------------]]
function FPP.entGetOwner(ent)
	return ent.FPPOwner
end

local function makeContext(ent)
	local owner = ent.FPPOwner
	local ownerValid = IsValid(owner)
	local ownerPlayer = ownerValid and owner:IsPlayer() and owner or nil
	local ownerID = ent.FPPOwnerID

	local ctx = {
		ent = ent,
		isPlayer = ent:IsPlayer(),
		class = string.lower(ent:GetClass()),
		owner = ownerPlayer,
		ownerIndex = ownerValid and owner:EntIndex() or 0,
		world = ownerPlayer == nil and ownerID == nil,
		perma = ent.PermaProps == true,
		allowed = ent.AllowedPlayers,
	}

	if ctx.world then
		ctx.reason = REASON_WORLD
	elseif ownerPlayer == nil then
		ctx.reason = REASON_DISCONNECTED
	else
		ctx.reason = REASON_OWNER
	end

	return ctx
end

local function isAllowedPlayer(list, ply)
	if not istable(list) then return false end

	for _, v in ipairs(list) do
		if v == ply then return true end
	end

	return false
end

-- сущности автомобилей simfphys: обычные игроки не поднимают даже свою машину физганом/тулганом
local SIMFPHYS_CLASSES = {
	gmod_sent_vehicle_fphysics_base = true,
	gmod_sent_vehicle_fphysics_wheel = true,
	gmod_sent_vehicle_fphysics_gib = true,
	fire_ladder = true,
}

local function isSimfphysPart(ctx)
	if SIMFPHYS_CLASSES[ctx.class] then return true end
	local ent = ctx.ent
	if ent.fphysSeat then return true end
	local parent = ent:GetParent()
	if IsValid(parent) and SIMFPHYS_CLASSES[string.lower(parent:GetClass())] then return true end

	return false
end

-- права одного вида без учёта связок констрейнтами
local function baseTouch(ply, info, ctx, t)
	if ctx.isPlayer then
		if t.name == "Physgun" then return FPP.canPickupPlayer(ply, ctx.ent, info), REASON_PLAYER end

		return t.name == "PlayerUse" or t.name == "EntityDamage", REASON_PLAYER
	end

	if ctx.perma then
		if t.name == "Physgun" then return false, REASON_WORLD end
		if t.name == "Toolgun" then return info.superadmin, REASON_WORLD end
	end

	if isSimfphysPart(ctx) then
		if t.name == "PlayerUse" or t.name == "EntityDamage" then
			return true, ctx.reason
		end
		if t.name == "Gravgun" then
			return false, REASON_BLOCKED
		end
		-- Физган и тулган по машинам доступны только администрации (FPP_TouchOtherPlayersProps)
		if not info.admin then
			return false, REASON_BLOCKED
		end
	end

	local settings = FPP.Settings[t.kind]
	if not on(settings.toggle) then return true, ctx.reason end

	local list = FPP.Blocked[t.list]
	local listed = list ~= nil and list[ctx.class] == true

	if listed ~= on(settings.iswhitelist) then
		local can = on(settings.canblocked) or (info.admin and on(settings.admincanblocked))

		return can and not info.private.BlockedProps, REASON_BLOCKED
	end

	if ctx.owner == ply then
		return not info.private.OwnProps, REASON_OWNER
	end

	if ctx.world then
		local can = on(settings.worldprops) or (info.admin and on(settings.adminworldprops))

		return can and not info.private.WorldProps, REASON_WORLD
	end

	if info.private.OtherPlayerProps then return false, ctx.reason end

	if ctx.ent[t.share] or isAllowedPlayer(ctx.allowed, ply) then return true, REASON_SHARED end

	local owner = ctx.owner
	local buddy = owner and owner.Buddies and owner.Buddies[ply]

	if buddy and buddy[t.buddy] then return true, REASON_BUDDY end

	if info.admin and on(settings.adminall) then return true, ctx.reason end

	return false, ctx.reason
end

-- виды, для которых включена проверка связок (битовая маска)
local function constrainedMask()
	local mask = 0

	for _, t in ipairs(TYPE_LIST) do
		if on(FPP.Settings[t.kind].checkconstrained) then mask = mask + t.bit end
	end

	return mask
end

-- память одного расчёта: внутри тика предметы и права не меняются
local function newMemo()
	return {ctx = {}, base = {}, group = {}, groupBits = {}, info = {}, check = constrainedMask()}
end

local function contextOf(ent, memo)
	local ctx = memo.ctx[ent]

	if not ctx then
		ctx = makeContext(ent)
		memo.ctx[ent] = ctx
	end

	return ctx
end

local function baseAll(ply, info, ent, memo)
	local per = memo.base[ply]

	if not per then
		per = {}
		memo.base[ply] = per
	end

	local saved = per[ent]
	if saved then return saved[1], saved[2] end

	local ctx = contextOf(ent, memo)
	local bits, reasons = 0, 0

	for i = 1, #TYPE_LIST do
		local t = TYPE_LIST[i]
		local can, reason = baseTouch(ply, info, ctx, t)

		if can then bits = bits + t.bit end
		reasons = reasons + reason * t.mult
	end

	per[ent] = {bits, reasons}

	return bits, reasons
end

-- связка констрейнтами (false - предмет ни с чем не связан)
local function groupOf(ent, memo)
	local group = memo.group[ent]
	if group ~= nil then return group end

	group = false

	if not ent:IsPlayer() and constraint.HasConstraints(ent) then
		local members = {}

		for _, e in pairs(constraint.GetAllConstrainedEntities(ent) or {}) do
			if IsValid(e) then members[#members + 1] = e end
		end

		if #members > 1 then
			group = {members = members}

			for _, e in ipairs(members) do
				memo.group[e] = group
			end
		end
	end

	memo.group[ent] = group

	return group
end

-- общие права на всю связку
local function groupBits(ply, info, group, memo)
	local per = memo.groupBits[ply]

	if not per then
		per = {}
		memo.groupBits[ply] = per
	end

	local bits = per[group]
	if bits then return bits end

	bits = ALL_BITS

	for _, e in ipairs(group.members) do
		bits = bit.band(bits, (baseAll(ply, info, e, memo)))
		if bits == 0 then break end
	end

	per[group] = bits

	return bits
end

local function evaluate(ply, info, ent, memo)
	local bits, reasons = baseAll(ply, info, ent, memo)
	local check = memo.check

	if check == 0 or bit.band(bits, check) == 0 then return bits, reasons end

	local group = groupOf(ent, memo)
	if not group then return bits, reasons end

	local allowed = groupBits(ply, info, group, memo)

	for _, t in ipairs(TYPE_LIST) do
		if bit.band(check, t.bit) ~= 0 and bit.band(bits, t.bit) ~= 0 and bit.band(allowed, t.bit) == 0 then
			local old = math.floor(reasons / t.mult) % 16

			bits = bits - t.bit
			reasons = reasons + (REASON_CONSTRAINED - old) * t.mult
		end
	end

	return bits, reasons
end

-- без вида возвращает биты всех видов и причины, как в FPP
function FPP.plyCanTouchEnt(ply, ent, touchType)
	if not IsValid(ply) or not ply:IsPlayer() then return true end
	if not IsValid(ent) then return false end

	local info = FPP.GetInfo(ply)

	if touchType == nil then
		return evaluate(ply, info, ent, newMemo())
	end

	local t = TYPES[touchType]
	if not t then return false end

	local can, reason = baseTouch(ply, info, makeContext(ent), t)

	if not can or ent:IsPlayer() or not on(FPP.Settings[t.kind].checkconstrained) then return can, reason end
	if not constraint.HasConstraints(ent) then return can, reason end

	for _, e in pairs(constraint.GetAllConstrainedEntities(ent) or {}) do
		if e ~= ent and IsValid(e) and not baseTouch(ply, info, makeContext(e), t) then
			return false, REASON_CONSTRAINED
		end
	end

	return can, reason
end

--[[---------------------------------------------------------------------------
	Очередь пересчёта и отправка клиентам
	FPP.recalculateCanTouch(игроки) - всё заново для этих игроков,
	FPP.recalculateCanTouch(игроки, предметы) - эти предметы и их связки
	(в следующем Think: констрейнт к этому времени уже заполнен).
---------------------------------------------------------------------------]]
local function sendable(ent)
	if not IsValid(ent) or ent:EntIndex() <= 0 then return false end
	if ent:IsPlayer() then return true end
	if SKIP_CLASS[ent:GetClass()] then return false end
	if ent:IsWeapon() and IsValid(ent:GetOwner()) then return false end

	local model = ent:GetModel()

	return isstring(model) and model ~= ""
end

local function queueOf(ply)
	local q = FPP.TouchQueues[ply]

	if not q then
		q = {set = {}, list = {}, head = 1, tail = 0}
		FPP.TouchQueues[ply] = q
	end

	return q
end

local function enqueue(ply, ent)
	local q = queueOf(ply)
	if q.set[ent] then return end

	q.set[ent] = true
	q.tail = q.tail + 1
	q.list[q.tail] = ent
end

-- сначала отдельные предметы, потом полный пересчёт
local function nextEntity(q)
	if q.head <= q.tail then
		local ent = q.list[q.head]

		q.list[q.head] = nil
		q.head = q.head + 1
		q.set[ent] = nil

		return ent
	end

	q.head, q.tail = 1, 0

	local full = q.full

	if full then
		local ent = full.list[full.pos]

		if ent ~= nil then
			full.pos = full.pos + 1
			return ent
		end

		q.full = nil
	end
end

local function hasWork(q)
	return q.head <= q.tail or q.full ~= nil
end

local function mergeTargets(old, who)
	if old == true or who == true then return true end

	local result = old or {}

	for ply in pairs(who) do
		result[ply] = true
	end

	return result
end

function FPP.recalculateCanTouch(players, entities)
	if not istable(players) then return end

	if entities == nil then
		local snapshot

		for _, ply in pairs(players) do
			if IsValid(ply) and ply.FPP_Ready then
				snapshot = snapshot or ents.GetAll()
				queueOf(ply).full = {list = snapshot, pos = 1}
			end
		end

		return
	end

	if not istable(entities) then return end

	local who = true

	if #players < player.GetCount() then
		who = {}

		for _, ply in pairs(players) do
			if IsValid(ply) then who[ply] = true end
		end

		if next(who) == nil then return end
	end

	local pending = FPP.TouchPending

	for _, ent in pairs(entities) do
		if IsEntity(ent) and IsValid(ent) then
			pending[ent] = mergeTargets(pending[ent], who)
		end
	end
end

-- концы констрейнта (у констрейнтов constraint.lua есть Type и Ent1..Ent6)
local function constraintEnds(ent)
	if not isstring(ent.Type) then return nil end

	local list

	for i = 1, 6 do
		local e = ent["Ent" .. i]

		if IsEntity(e) and IsValid(e) then
			list = list or {}
			list[#list + 1] = e
		end
	end

	return list
end

local function enqueueFor(ent, who, ready)
	if not sendable(ent) then return end

	if who == true then
		for _, ply in ipairs(ready) do
			enqueue(ply, ent)
		end

		return
	end

	for ply in pairs(who) do
		if IsValid(ply) and ply.FPP_Ready then enqueue(ply, ent) end
	end
end

-- отложенные предметы -> очереди игроков, вместе со всей связкой
local function flushPending(memo)
	local pending = FPP.TouchPending

	FPP.TouchPending = {}

	local ready = FPP.ReadyPlayers()
	if #ready == 0 then return end

	local byEnt, byGroup = {}, {}

	local function add(ent, who)
		if not IsValid(ent) then return end

		local group = memo.check ~= 0 and groupOf(ent, memo)

		if group then
			byGroup[group] = mergeTargets(byGroup[group], who)
		else
			byEnt[ent] = mergeTargets(byEnt[ent], who)
		end
	end

	for ent, who in pairs(pending) do
		if IsValid(ent) then
			add(ent, who)

			local ends = constraintEnds(ent)

			if ends then
				for _, e in ipairs(ends) do
					add(e, who)
				end
			end
		end
	end

	for ent, who in pairs(byEnt) do
		enqueueFor(ent, who, ready)
	end

	for group, who in pairs(byGroup) do
		for _, ent in ipairs(group.members) do
			enqueueFor(ent, who, ready)
		end
	end
end

local function processEntity(ply, ent, memo, out)
	if not sendable(ent) then return end

	local info = memo.info[ply]

	if not info then
		info = FPP.GetInfo(ply)
		memo.info[ply] = info
	end

	local bits, reasons = evaluate(ply, info, ent, memo)
	local ownerIndex = contextOf(ent, memo).ownerIndex
	local idx = ent:EntIndex()
	local code = (ownerIndex * 32 + bits) * 1048576 + reasons

	local sent = ply.FPP_Sent

	if not sent then
		sent = {}
		ply.FPP_Sent = sent
	end

	if sent[idx] == code then return end
	sent[idx] = code

	local o = out[ply]

	if not o then
		o = {count = 0}
		out[ply] = o
	end

	local base = o.count * 4

	o.count = o.count + 1
	o[base + 1] = idx
	o[base + 2] = ownerIndex
	o[base + 3] = bits
	o[base + 4] = reasons
end

local function sendRecords(ply, o)
	local first = 1

	while first <= o.count do
		local last = math.min(first + MAX_RECORDS - 1, o.count)

		net.Start("FPP_TouchabilityData")
			for r = first, last do
				local base = (r - 1) * 4

				net.WriteUInt(o[base + 1], 32)
				net.WriteUInt(o[base + 2], 32)
				net.WriteUInt(o[base + 3], 5)
				net.WriteUInt(o[base + 4], 20)
				net.WriteBit(r == last)
			end
		net.Send(ply)

		first = last + 1
	end
end

local rotation = 0

local function flushRemoved()
	for removed, list in pairs(FPP.TouchAfterRemove) do
		if not IsValid(removed) then
			FPP.TouchAfterRemove[removed] = nil

			for _, e in ipairs(list) do
				if IsValid(e) then FPP.TouchPending[e] = true end
			end
		end
	end
end

local function processTouch()
	if next(FPP.TouchAfterRemove) ~= nil then flushRemoved() end

	local memo

	if next(FPP.TouchPending) ~= nil then
		memo = newMemo()
		flushPending(memo)
	end

	local players = {}

	for ply, q in pairs(FPP.TouchQueues) do
		if not IsValid(ply) or not ply.FPP_Ready then
			FPP.TouchQueues[ply] = nil
		elseif hasWork(q) then
			players[#players + 1] = ply
		end
	end

	local count = #players
	if count == 0 then return end

	table.sort(players, function(a, b) return a:EntIndex() < b:EntIndex() end)
	rotation = rotation % count + 1
	memo = memo or newMemo()

	local out = {}
	local start = SysTime()
	local done = 0
	local active = count

	-- по одному предмету каждому игроку по кругу, пока есть время
	while active > 0 do
		active = 0

		for n = 0, count - 1 do
			local ply = players[(rotation + n - 1) % count + 1]
			local ent = nextEntity(FPP.TouchQueues[ply])

			if ent ~= nil then
				active = active + 1
				processEntity(ply, ent, memo, out)
				done = done + 1

				if done >= MIN_PER_TICK and SysTime() - start > BUDGET then
					active = 0
					break
				end
			end
		end
	end

	for ply, o in pairs(out) do
		if IsValid(ply) then sendRecords(ply, o) end
	end
end

hook.Add("Think", "FPP.TouchData", processTouch)

hook.Add("OnEntityCreated", "FPP.TouchData", function(ent)
	FPP.TouchPending[ent] = true
end)

-- номер удалённого предмета займёт новый: клиенту уйдёт новая запись
hook.Add("EntityRemoved", "FPP.TouchData", function(ent)
	local idx = ent:EntIndex()

	if idx > 0 then
		for _, ply in ipairs(player.GetAll()) do
			if ply.FPP_Sent then ply.FPP_Sent[idx] = nil end
		end
	end

	FPP.TouchPending[ent] = nil

	-- концы констрейнта и предметы ушедшего игрока - после удаления
	local after = constraintEnds(ent)

	if ent:IsPlayer() then
		FPP.TouchQueues[ent] = nil

		after = after or {}

		for _, e in ipairs(FPP.OwnedEntities(ent)) do
			after[#after + 1] = e
		end
	end

	if after and #after > 0 then FPP.TouchAfterRemove[ent] = after end
end)

hook.Add("PlayerDroppedWeapon", "FPP.TouchData", function(ply, wep)
	if IsValid(wep) then FPP.TouchPending[wep] = true end
end)

--[[---------------------------------------------------------------------------
	Готовность клиента и изменение прав
---------------------------------------------------------------------------]]
hook.Add("DarkRP.PlayerLoaded", "FPP.PlayerReady", function(ply)
	if not IsValid(ply) or ply.FPP_Ready then return end

	ply.FPP_Ready = true
	ply.FPP_Sent = {}
	ply.FPP_InfoKey = infoKey(FPP.RefreshInfo(ply))

	FPP.SendSettings({ply})
	FPP.recalculateCanTouch({ply})

	-- остальные клиенты пришлют FPP_SetBuddy, если новый игрок у них в друзьях
	local filter = RecipientFilter()
	local others = 0

	for _, v in ipairs(FPP.ReadyPlayers()) do
		if v ~= ply then
			filter:AddPlayer(v)
			others = others + 1
		end
	end

	if others > 0 then
		umsg.Start("FPP_CheckBuddy", filter)
			umsg.Entity(ply)
		umsg.End()
	end

	FPP.recalculateCanTouch(player.GetAll(), {ply})
end)

local function checkInfo(ply)
	if not IsValid(ply) then return end

	local key = infoKey(FPP.RefreshInfo(ply))
	if key == ply.FPP_InfoKey then return end

	ply.FPP_InfoKey = key

	if not ply.FPP_Ready then return end

	FPP.recalculateCanTouch({ply})
	FPP.recalculateCanTouch(player.GetAll(), {ply})
end

-- права в sAdmin меняются и без смены группы: проверка раз в 5 секунд
timer.Create("FPP.WatchInfo", 5, 0, function()
	for _, ply in ipairs(FPP.ReadyPlayers()) do
		checkInfo(ply)
	end
end)

hook.Add("CAMI.PlayerUsergroupChanged", "FPP.TouchData", function(ply)
	timer.Simple(0, function() checkInfo(ply) end)
end)

-- меню автора меняет квар и сразу шлёт команду: квар доходит не мгновенно
concommand.Add("_FPP_RefreshPrivatePlayerSettings", function(ply)
	if not IsValid(ply) then return end

	timer.Create("FPP_Private_" .. ply:UserID(), 0.5, 1, function()
		checkInfo(ply)
	end)
end)

hook.Add("PlayerDisconnected", "FPP.TouchData", function(ply)
	FPP.TouchQueues[ply] = nil
	timer.Remove("FPP_Private_" .. ply:UserID())
	timer.Remove("FPP_Buddy_" .. ply:UserID())
end)

--[[---------------------------------------------------------------------------
	Друзья (меню Buddies автора)
	FPP_SetBuddy <UserID> <physgun> <gravgun> <toolgun> <playeruse> <entitydamage>
	Клиент шлёт команды пачкой при входе: пересчёт собирается за 0.2 секунды.
---------------------------------------------------------------------------]]
local function sameFlags(a, b)
	if a == nil or b == nil then return a == b end

	for _, t in ipairs(TYPE_LIST) do
		if a[t.buddy] ~= b[t.buddy] then return false end
	end

	return true
end

concommand.Add("FPP_SetBuddy", function(ply, _, args)
	if not IsValid(ply) then return end

	local target = Player(math.floor(tonumber(args[1]) or -1))
	if not IsValid(target) or target == ply then return end

	local flags = {}
	local any = false

	for i, t in ipairs(TYPE_LIST) do
		local value = tonumber(args[i + 1]) == 1

		flags[t.buddy] = value
		any = any or value
	end

	if not any then flags = nil end

	ply.Buddies = ply.Buddies or {}
	if sameFlags(ply.Buddies[target], flags) then return end

	ply.Buddies[target] = flags

	ply.FPP_BuddyTargets = ply.FPP_BuddyTargets or {}
	ply.FPP_BuddyTargets[target] = true

	timer.Create("FPP_Buddy_" .. ply:UserID(), 0.2, 1, function()
		if not IsValid(ply) then return end

		local targets = {}

		for v in pairs(ply.FPP_BuddyTargets or {}) do
			if IsValid(v) then targets[#targets + 1] = v end
		end

		ply.FPP_BuddyTargets = nil

		if #targets == 0 then return end

		local owned = FPP.OwnedEntities(ply)

		if #owned > 0 then FPP.recalculateCanTouch(targets, owned) end
	end)
end)

--[[---------------------------------------------------------------------------
	Общий доступ (меню инструмента shareprops автора)
	FPP_ShareProp <номер предмета> <SharePhysgun1 ... ShareToolgun1 | UserID> <0|1>
---------------------------------------------------------------------------]]
local SHARE_KEYS = {}

for _, t in ipairs(TYPE_LIST) do
	SHARE_KEYS[t.share] = true
end

concommand.Add("FPP_ShareProp", function(ply, _, args)
	if not IsValid(ply) then return end

	local ent = Entity(math.floor(tonumber(args[1]) or -1))
	if not IsValid(ent) or ent:IsPlayer() or ent.FPPOwner ~= ply then return end

	local what = args[2]
	local value = tonumber(args[3]) == 1

	if SHARE_KEYS[what] then
		ent[what] = value or nil
	else
		local target = Player(math.floor(tonumber(what) or -1))
		if not IsValid(target) or target == ply then return end

		local list = {}

		for _, v in ipairs(ent.AllowedPlayers or {}) do
			if IsValid(v) and v ~= target then list[#list + 1] = v end
		end

		if value then list[#list + 1] = target end

		ent.AllowedPlayers = #list > 0 and list or nil
	end

	FPP.recalculateCanTouch(player.GetAll(), {ent})
end)

--[[---------------------------------------------------------------------------
	Ограничения инструментов: та же проверка, что у клиента автора
	(fpp/client/ownability.lua), без изменений
---------------------------------------------------------------------------]]
function FPP.CheckTool(ply, tool)
	local ignoreGeneralRestrictTool = false
	local SteamID = ply:SteamID()
	FPP.RestrictedToolsPlayers = FPP.RestrictedToolsPlayers or {}

	--Player specific
	if FPP.RestrictedToolsPlayers[tool] and FPP.RestrictedToolsPlayers[tool][SteamID] ~= nil then
		if FPP.RestrictedToolsPlayers[tool][SteamID] == false then
			FPP.Notify(ply, "Toolgun restricted for you!", false)

			return false
		elseif FPP.RestrictedToolsPlayers[tool][SteamID] == true then
			ignoreGeneralRestrictTool = true --If someone is allowed, then he's allowed even though he's not admin, so don't check for further restrictions
		end
	end

	if not ignoreGeneralRestrictTool then
		local Group = FPP.Groups[FPP.GroupMembers[SteamID]] or FPP.Groups[ply:GetUserGroup()] or FPP.Groups.default -- What group is the player in. If not in a special group, then he's in default group
		local CanGroup = true

		-- If the tool is on the BLACKLIST or
		if Group and ((Group.allowdefault and table.HasValue(Group.tools, tool)) or (not Group.allowdefault and not table.HasValue(Group.tools, tool))) then
			-- If the tool is NOT on the WHITELIST
			CanGroup = false
		end

		if FPP.RestrictedTools[tool] then
			if tonumber(FPP.RestrictedTools[tool].admin) == 1 and not ply:IsSuperAdmin() then
				return false
			elseif tonumber(FPP.RestrictedTools[tool].admin) == 2 and not ply:IsSuperAdmin() then
				return false
			elseif (tonumber(FPP.RestrictedTools[tool].admin) == 1 and ply:IsSuperAdmin()) or (tonumber(FPP.RestrictedTools[tool].admin) == 2 and ply:IsSuperAdmin()) then
				CanGroup = true -- If the person is not in the BUT has admin access, he should be able to use the tool
			end

			if FPP.RestrictedTools[tool]["team"] and #FPP.RestrictedTools[tool]["team"] > 0 and not table.HasValue(FPP.RestrictedTools[tool]["team"], ply:Team()) then return false end
		end

		if not CanGroup then return false end
	end

	return true
end
