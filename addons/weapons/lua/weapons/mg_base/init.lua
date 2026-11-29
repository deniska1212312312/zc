--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	База оружия mg_base - сервер (шаг 12 + шаг 15.9)

	1. Обвесы и кастомизация (шаг 12):
	   - net mgbase_customize (C->S): вход/выход из режима осмотра обвесов;
	   - net mgbase_customize_att (C->S): установка/снятие обвеса с проверкой
	     SWEP:AllowedToAttach и списанием предметов из инвентаря.

	2. Оружейные команды C-меню / F2 и сбор гильз (шаг 15.9):
	   - concommand "flashlight" + хук PlayerSwitchFlashlight: переключение
	     оружейного тактического фонаря (SetFlashlight) при наличии обвеса;
	   - concommand "lasertoggle": переключение ЛЦУ (SetLaserIsOn);
	   - concommand "unloadgun": разрядка активного оружия с таймингами
	     SWEP.Unloader (возврат магазина через ply:AddMag и перевод слота
	     в "att_ammo" для UseMags, либо возврат патронов в INV_AMMO и сброс
	     барабана/гильз для UseINV);
	   - concommand "mw_lookupcases": сбор стреляных гильз из MW_CASES рядом
	     с игроком в INV_JUNK (с учётом порций uses и свободного веса карманов)
	     и синхронизация клиентам через mgbase_cases_sync.
---------------------------------------------------------------------------]]
AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
AddCSLuaFile("weapons/mg_base/modules/client/cl_new_customizemenu.lua")

include("shared.lua")

util.AddNetworkString("mgbase_anim")
util.AddNetworkString("mgbase_tpanim")
util.AddNetworkString("mgbase_customize")
util.AddNetworkString("mgbase_customize_att")
util.AddNetworkString("mgbase_customize_att_cl")
util.AddNetworkString("mgbase_customize_att_precache")
util.AddNetworkString("mgbase_cases_sync")
util.AddNetworkString("DrawProgressBar")
util.AddNetworkString("RemovePropgressBar")

local TOGGLE_DELAY = 0.25 -- секунд между открытием и закрытием режима обвесов
local ATTACH_DELAY = 0.2 -- секунд между обвесами
local CMD_DELAY = 0.25 -- защита от спама консольными командами оружия
local CASES_PICKUP_DIST = 75 -- радиус сбора гильз (на клиенте кнопка показывается на 60 юнитах)
local CASES_TTL = 1800 -- время жизни гильз на земле (30 минут, как у криминалистики /it)

local customization = GetConVar("mgbase_sv_customization")

-- оружие mg_base в руках живого игрока
local function heldWeapon(ply, weapon)
	return IsValid(ply) and ply:Alive() and IsValid(weapon) and weapon.IsMWwp == true and weapon:GetOwner() == ply and ply:GetActiveWeapon() == weapon
end

-- игрок свободен (не в наручниках, не оглушён, не в транспорте)
local function isFreeOperand(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
	if ply:InVehicle() then return false end
	if ply.IsFreeman and not ply:IsFreeman() then return false end
	return true
end

net.Receive("mgbase_customize", function(_, ply)
	if DarkRP.NetDelay(ply, TOGGLE_DELAY) then return end

	local weapon = ply:GetActiveWeapon()
	if not heldWeapon(ply, weapon) then return end

	if weapon:GetIsCustomizing() then
		weapon:SetIsCustomizing(false)
		return
	end

	if not customization:GetBool() or not weapon:CanCustomize() then return end

	weapon:SetIsCustomizing(true)
end)

net.Receive("mgbase_customize_att", function(_, ply)
	local slot = net.ReadInt(8)
	local index = net.ReadInt(8)
	local weapon = net.ReadEntity()

	if DarkRP.NetDelay(ply, ATTACH_DELAY) then return end
	if not customization:GetBool() or not heldWeapon(ply, weapon) or not weapon:GetIsCustomizing() then return end

	local list = istable(weapon.Customization) and weapon.Customization[slot]
	local att = istable(list) and list[index]
	if not isstring(att) or not istable(MW_ATTS[att]) then return end

	-- меню клиента такие обвесы не показывает
	if DarkRP.RestrictedAT and DarkRP.RestrictedAT[att] then return end

	local current = weapon:GetAttachmentInUseForSlot(slot)
	if not istable(current) then return end

	local category = MW_ATTS[att].Category

	if current.ClassName == att then
		-- снять: стоящий обвес нажимается, только если его разрешает меню клиента
		local default = list[1]
		if default == att or not isstring(default) or not istable(MW_ATTS[default]) then return end
		if not weapon:IsAttachmentAllowed(MW_ATTS[att]) or not weapon:AllowedToAttach(index, att, category, false) then return end

		att, index = default, 1
	elseif not weapon:IsAttachmentAllowed(MW_ATTS[att]) then
		return
	end

	-- проверки меню клиента (по категории), затем покупка автора (по слоту)
	if not weapon:AllowedToAttach(index, att, category, false) then return end
	if not weapon:AllowedToAttach(index, att, slot, true) then return end

	weapon:CreateAttachmentEntity(att)
end)

--[[---------------------------------------------------------------------------
	Синхронизация точек стреляных гильз MW_CASES клиентам
---------------------------------------------------------------------------]]
local function broadcastCasesDelta(changedIds)
	if not istable(changedIds) or #changedIds == 0 then return end
	MW_CASES = MW_CASES or {}

	local count = math.min(#changedIds, 512)
	net.Start("mgbase_cases_sync")
		net.WriteUInt(count, 12)
		for i = 1, count do
			local id = changedIds[i]
			local entry = MW_CASES[id]
			net.WriteUInt(id, 16)

			if istable(entry) and isvector(entry.pos) and istable(entry.cases) and next(entry.cases) ~= nil then
				net.WriteBool(true)
				net.WriteVector(entry.pos)

				local pairsList = {}
				for cls, num in pairs(entry.cases) do
					local n = math.floor(tonumber(num) or 0)
					if isstring(cls) and cls ~= "" and n > 0 and #pairsList < 32 then
						pairsList[#pairsList + 1] = {cls = cls, num = math.min(n, 65535)}
					end
				end

				net.WriteUInt(#pairsList, 6)
				for j = 1, #pairsList do
					net.WriteString(pairsList[j].cls)
					net.WriteUInt(pairsList[j].num, 16)
				end
			else
				net.WriteBool(false)
			end
		end
	net.Broadcast()
end

--[[---------------------------------------------------------------------------
	Тактический фонарь и лазерный целеуказатель (flashlight / lasertoggle)
---------------------------------------------------------------------------]]
local function toggleWeaponFlashlight(ply, weapon)
	if not heldWeapon(ply, weapon) then return false end
	if weapon:GetIsHolstering() or weapon:IsDrawing() then return false end
	if not weapon:GetFlashlightAttachment() then return false end

	if ply:FlashlightIsOn() then
		ply:Flashlight(false)
	end

	weapon:SetFlashlight(not weapon:GetFlashlight())
	ply:EmitSound("items/flashlight1.wav", 55, 105, 0.45)
	return true
end

concommand.Add("flashlight", function(ply)
	if not isFreeOperand(ply) then return end
	if (ply.MWNextLightCmd or 0) > CurTime() then return end
	ply.MWNextLightCmd = CurTime() + CMD_DELAY

	local weapon = ply:GetActiveWeapon()
	toggleWeaponFlashlight(ply, weapon)
end)

hook.Add("PlayerSwitchFlashlight", "MW19_WeaponFlashlight", function(ply, enabled)
	if not enabled or not isFreeOperand(ply) then return end

	local weapon = ply:GetActiveWeapon()
	if heldWeapon(ply, weapon) and weapon:GetFlashlightAttachment() then
		if (ply.MWNextLightCmd or 0) <= CurTime() then
			ply.MWNextLightCmd = CurTime() + CMD_DELAY
			toggleWeaponFlashlight(ply, weapon)
		end
		-- Блокируем стандартный налобный фонарик HL2, чтобы он не гасил луч обвеса (att_laser.lua:65)
		return false
	end
end)

concommand.Add("lasertoggle", function(ply)
	if not isFreeOperand(ply) then return end
	if (ply.MWNextLaserCmd or 0) > CurTime() then return end
	ply.MWNextLaserCmd = CurTime() + CMD_DELAY

	local weapon = ply:GetActiveWeapon()
	if not heldWeapon(ply, weapon) then return end
	if weapon:GetIsHolstering() or weapon:IsDrawing() then return end

	local laserAtt = weapon:GetLaser()
	if not laserAtt or not istable(laserAtt.Laser) or not laserAtt.Laser.Attachment then return end

	weapon:SetLaserIsOn(not weapon:GetLaserIsOn())
	ply:EmitSound("weapons/pistol/pistol_empty.wav", 55, 135, 0.35)
end)

--[[---------------------------------------------------------------------------
	Разрядка оружия (unloadgun)
---------------------------------------------------------------------------]]
-- Предварительное объявление функции выдачи порционных предметов INV_JUNK (гильз/пуль)
local giveCasingsToPlayer

-- Определение текущего класса магазина и слота "att_ammo" для оружия с UseMags
local function resolveCurrentMagInfo(weapon)
	local magClass = isstring(weapon.DefaultMag) and weapon.UseMags[weapon.DefaultMag] and weapon.DefaultMag or nil
	local magSlot = nil
	local fallbackClass = nil
	local fallbackIdx = math.huge

	for cls, mgs in pairs(weapon.UseMags) do
		if istable(mgs) then
			local slot = tonumber(mgs[1])
			local attIdx = tonumber(mgs[2])
			if slot and weapon.Customization and istable(weapon.Customization[slot]) then
				if weapon.Customization[slot][1] == "att_ammo" then
					magSlot = magSlot or slot
				end
				if not magClass and weapon.GetAttachmentInUseForSlot then
					local inUse = weapon:GetAttachmentInUseForSlot(slot)
					local targetAtt = attIdx and weapon.Customization[slot][attIdx]
					if istable(inUse) and targetAtt and inUse.ClassName == targetAtt then
						magClass = cls
						magSlot = slot
					end
				end
			end
			if attIdx and attIdx < fallbackIdx then
				fallbackIdx = attIdx
				fallbackClass = cls
			end
		elseif isbool(mgs) and mgs and not fallbackClass then
			fallbackClass = cls
		end
	end

	if not magSlot and istable(weapon.Customization) then
		for slot, list in pairs(weapon.Customization) do
			if istable(list) and list[1] == "att_ammo" then
				magSlot = slot
				break
			end
		end
	end

	return magClass or fallbackClass, magSlot
end

-- Возврат россыпных патронов (револьверы, дробовики, патрон в патроннике) в INV_AMMO
local function returnLooseAmmoToPlayer(ply, ammoClass, count, nodrop)
	count = math.max(math.floor(tonumber(count) or 0), 0)
	if count <= 0 or not isstring(ammoClass) then return false end

	local data = DarkRP and DarkRP.Ammo and DarkRP.Ammo[ammoClass]
	if not istable(data) then return false end

	local maxBox = math.max(math.floor(tonumber(data.ammo) or count), 1)
	local remaining = count
	local invList = istable(ply.inv) and ply.inv[INV_AMMO]

	-- 1. Досыпаем в уже початые пачки того же калибра и статуса nodrop
	if istable(invList) then
		for i = 1, #invList do
			if remaining <= 0 then break end
			local item = invList[i]
			if istable(item) and item.class == ammoClass and (not item.nodrop == not nodrop) then
				local cur = istable(item.dt) and math.floor(tonumber(item.dt.Ammo) or 0) or 0
				if cur > 0 and cur < maxBox then
					local add = math.min(maxBox - cur, remaining)
					item.dt.Ammo = cur + add
					if data.bul then
						item.weight = (data.weight or 0) + math.Round(item.dt.Ammo * data.bul, 2)
					end
					remaining = remaining - add
				end
			end
		end
	end

	-- 2. Остаток складываем новыми пачками/магазинами через штатный ply:AddMag
	while remaining > 0 and ply.AddMag do
		local packCount = math.min(remaining, maxBox)
		if not ply:AddMag(ammoClass, packCount, nodrop) then
			break
		end
		remaining = remaining - packCount
	end

	if ply.UpdateInventory then
		ply:UpdateInventory()
	end

	return remaining < count
end

-- Извлечение патрона из патронника без дюпа пустого магазина (досыпка в неполный магазин или пулей в INV_JUNK)
local SHELL_TO_BULLET_JUNK = {
	cases_buckshot = "buckshot_row",
}

local function returnChamberedRoundSafe(ply, weapon, count, giveJunkFn)
	count = math.max(math.floor(tonumber(count) or 0), 0)
	if count <= 0 or not istable(ply.inv) then return false end

	local remaining = count
	local invAmmo = ply.inv[INV_AMMO]

	-- 1. Пытаемся вложить патрон обратно в любой уже имеющийся неполный магазин этого оружия
	if istable(invAmmo) and istable(weapon.UseMags) then
		for i = 1, #invAmmo do
			if remaining <= 0 then break end
			local item = invAmmo[i]
			if istable(item) and weapon.UseMags[item.class] then
				local data = DarkRP and DarkRP.Ammo and DarkRP.Ammo[item.class]
				local maxMag = istable(data) and math.floor(tonumber(data.ammo) or 0) or 0
				local cur = istable(item.dt) and math.floor(tonumber(item.dt.Ammo) or 0) or 0
				if maxMag > 0 and cur < maxMag then
					local add = math.min(maxMag - cur, remaining)
					item.dt.Ammo = cur + add
					if istable(data) and data.bul then
						item.weight = (data.weight or 0) + math.Round(item.dt.Ammo * data.bul, 2)
					end
					remaining = remaining - add
				end
			end
		end
	end

	-- 2. Если свободного места в магазинах нет, выдаём сам патрон/пулю в INV_JUNK (без создания бесплатного магазина!)
	if remaining > 0 and isfunction(giveJunkFn) and isstring(weapon.ShellsId) then
		local bulletClass = SHELL_TO_BULLET_JUNK[weapon.ShellsId] or string.gsub(weapon.ShellsId, "^cases", "bullets")
		if DarkRP and DarkRP.Junk and DarkRP.Junk[bulletClass] then
			local got = giveJunkFn(ply, bulletClass, remaining)
			remaining = remaining - got
		end
	end

	if remaining < count and ply.UpdateInventory then
		ply:UpdateInventory()
	end

	return remaining < count
end

-- Выбор анимации разрядки и её параметров из SWEP.Unloader
local function getUnloaderTiming(weapon)
	local unloader = istable(weapon.Unloader) and weapon.Unloader or {}
	local anim = isstring(unloader.anim) and unloader.anim or nil

	if anim and (not istable(weapon.Animations) or weapon.Animations[anim] == nil) then
		anim = nil
	end
	if not anim and istable(weapon.Animations) then
		if weapon.Animations["Reload_Empty"] ~= nil then
			anim = "Reload_Empty"
		elseif weapon.Animations["Reload"] ~= nil then
			anim = "Reload"
		end
	end

	local magRemove = math.Clamp(tonumber(unloader.mag_remove) or 0.8, 0.1, 4.0)
	local skipCycle = tonumber(unloader.skip_cycle)
	if skipCycle and (skipCycle <= 0 or skipCycle >= 1) then
		skipCycle = nil
	end

	return anim, magRemove, skipCycle
end

concommand.Add("unloadgun", function(ply)
	if not isFreeOperand(ply) then return end
	if (ply.MWNextUnloadCmd or 0) > CurTime() then return end
	ply.MWNextUnloadCmd = CurTime() + 0.4

	local weapon = ply:GetActiveWeapon()
	if not heldWeapon(ply, weapon) then return end
	if weapon.UnloadingGun then return end
	if weapon:GetIsReloading() or weapon:IsDrawing() or weapon:GetIsHolstering() or weapon:GetIsCustomizing() then return end
	if CurTime() <= weapon:GetNextPrimaryFire() then return end

	local isMagWeapon = istable(weapon.UseMags)
	local isInvWeapon = not isMagWeapon and istable(weapon.UseINV)
	if not isMagWeapon and not isInvWeapon then return end

	local hasEmptySlot = weapon.HasAttachment and weapon:HasAttachment("att_ammo") or false
	local clip = math.max(weapon:Clip1(), 0)
	local pendingCases = (weapon.EjectOnReload and tonumber(weapon.EjectCaseNum) or 0)

	if isMagWeapon then
		if hasEmptySlot and clip <= 0 then return end
	else
		if clip <= 0 and pendingCases <= 0 then return end
	end

	local anim, magRemoveDelay, skipCycle = getUnloaderTiming(weapon)
	local totalAnimLen = (anim and weapon.GetAnimLength and weapon:GetAnimLength(anim)) or (magRemoveDelay + 0.6)
	local postDelay = 0.35
	if skipCycle and totalAnimLen > 0 then
		postDelay = math.Clamp((1 - skipCycle) * totalAnimLen, 0.2, 2.5)
	end

	weapon.UnloadingGun = true
	weapon:SetNextPrimaryFire(CurTime() + magRemoveDelay + postDelay)

	if anim and weapon.PlayViewModelAnimation then
		weapon:PlayViewModelAnimation(anim, false, 0, true)
	end
	if weapon.HoldTypes and weapon.HoldTypes[weapon.HoldType] and weapon.PlayerGesture then
		weapon:PlayerGesture(GESTURE_SLOT_ATTACK_AND_RELOAD, weapon.HoldTypes[weapon.HoldType].Reload)
	end

	timer.Simple(magRemoveDelay, function()
		if not IsValid(weapon) then return end

		if not heldWeapon(ply, weapon) or not isFreeOperand(ply) or weapon:GetIsHolstering() then
			weapon.UnloadingGun = nil
			return
		end

		local curClip = math.max(weapon:Clip1(), 0)

		if isMagWeapon then
			local magClass, magSlot = resolveCurrentMagInfo(weapon)
			local noMagNow = weapon.HasAttachment and weapon:HasAttachment("att_ammo") or false

			if not noMagNow and magClass then
				local magData = DarkRP and DarkRP.Ammo and DarkRP.Ammo[magClass]
				local maxMag = (istable(magData) and tonumber(magData.ammo)) or curClip
				local toMag = math.min(curClip, math.max(maxMag, 0))

				if ply.AddMag then
					ply:AddMag(magClass, toMag, weapon.nodropmag)
				end

				local leftover = math.max(curClip - toMag, 0)
				weapon:SetClip1(leftover)
				weapon.DefaultMag = nil
				weapon.nodropmag = leftover > 0 and weapon.nodropmag or nil

				if magSlot and weapon.Attach then
					weapon:Attach(magSlot, 1, true)
					net.Start("mgbase_customize_att_cl", false)
						net.WriteEntity(weapon)
						net.WriteInt(magSlot, 8)
						net.WriteInt(1, 8)
						net.WriteBool(true)
					net.Broadcast()
				end
			elseif curClip > 0 then
				-- Магазин уже снят ("att_ammo"), передёргиваем затвор и извлекаем патрон из патронника без дюпа магазина
				returnChamberedRoundSafe(ply, weapon, curClip, giveCasingsToPlayer)
				weapon:SetClip1(0)
				weapon.nodropmag = nil
			end
		else
			-- Оружие с поштучным заряжанием (револьверы, переломки, помповые дробовики)
			if weapon.EjectOnReload and weapon.EjectCaseNum and weapon.EjectCaseNum > 0 then
				if weapon.EjectDataCases and weapon.ShellsId then
					weapon:EjectDataCases(weapon.ShellsId, weapon.EjectCaseNum)
					if weapon.lastEjectId then
						broadcastCasesDelta({weapon.lastEjectId})
					end
				end
				weapon.EjectCaseNum = 0
			end

			if curClip > 0 then
				local ammoClass = (isstring(weapon.DefaultMag) and weapon.UseINV[weapon.DefaultMag] and weapon.DefaultMag)
					or (isstring(weapon.AmmoId) and weapon.UseINV[weapon.AmmoId] and weapon.AmmoId)
					or next(weapon.UseINV)

				if ammoClass then
					returnLooseAmmoToPlayer(ply, ammoClass, curClip, weapon.nodropmag)
				end
				weapon:SetClip1(0)
			end

			weapon.DefaultMag = nil
			weapon.nodropmag = nil
		end

		if weapon.RevolveRounds and weapon.ResetRevolv then
			weapon:ResetRevolv(weapon:Clip1())
		end

		if anim and skipCycle and weapon.PlayViewModelAnimation then
			weapon:PlayViewModelAnimation(anim, false, skipCycle, true)
		end

		timer.Simple(postDelay, function()
			if IsValid(weapon) then
				weapon.UnloadingGun = nil
			end
		end)
	end)
end)

--[[---------------------------------------------------------------------------
	Сбор стреляных гильз с земли (mw_lookupcases) и очистка старых точек
---------------------------------------------------------------------------]]
-- Добавление count гильз класса caseClass в INV_JUNK с учётом порций uses и свободного веса
giveCasingsToPlayer = function(ply, caseClass, count, asBag)
	count = math.max(math.floor(tonumber(count) or 0), 0)
	if count <= 0 or not isstring(caseClass) then return 0 end

	local data = DarkRP and DarkRP.Junk and DarkRP.Junk[caseClass]
	if not istable(data) or not istable(ply.inv) or not ply.HaveSpace then return 0 end

	local maxUses = math.max(math.floor(tonumber(data.uses) or 100), 1)
	local unitWeight = math.max(tonumber(data.weight) or 0.004, 0)
	local conWeight = math.max(tonumber(data.conwht) or 0, 0)

	local picked = 0
	local remaining = count
	local junkList = ply.inv[INV_JUNK]
	if not istable(junkList) then return 0 end

	-- 1. Досыпаем в неполные пакетики/коробки гильз того же калибра в карманах
	for i = 1, #junkList do
		if remaining <= 0 then break end
		local item = junkList[i]
		if istable(item) and item.class == caseClass and istable(item.dt) then
			local curUses = math.floor(tonumber(item.dt.uses) or 0)
			if curUses > 0 and curUses < maxUses then
				local canFitUses = maxUses - curUses
				local take = math.min(canFitUses, remaining)

				if unitWeight > 0 and not ply:HaveSpace(take * unitWeight) then
					local freeKg = math.max((ply:GetDefaultSpace() or 0) - ply:GetInvSpace(), 0)
					take = math.min(take, math.floor((freeKg + 1e-6) / unitWeight))
				end

				if take > 0 then
					item.dt.uses = curUses + take
					item.weight = item.dt.uses * unitWeight + conWeight
					remaining = remaining - take
					picked = picked + take
				else
					break
				end
			end
		end
	end

	-- 2. Создаём новые пакетики/коробки под оставшиеся гильзы
	while remaining > 0 and McINV and McINV.AddCustomItem do
		local take = math.min(remaining, maxUses)

		if unitWeight > 0 and not ply:HaveSpace(take * unitWeight + conWeight) then
			local freeKg = math.max((ply:GetDefaultSpace() or 0) - ply:GetInvSpace() - conWeight, 0)
			take = math.min(take, math.floor((freeKg + 1e-6) / unitWeight))
		end

		if take <= 0 then break end

		local newItem = McINV.AddCustomItem(nil, INV_JUNK, caseClass, data)
		if not istable(newItem) then break end

		newItem.dt = newItem.dt or {eclass = caseClass}
		newItem.dt.uses = take
		newItem.weight = take * unitWeight + conWeight

		if asBag then
			newItem.casingBag = true
			newItem.model = "models/meth2/meth_ziplock_small.mdl"
			newItem.name = "Пакетик (" .. tostring(data.name or "Гильзы") .. ")"
		end

		if not ply:AddItem(INV_JUNK, newItem) then
			break
		end

		remaining = remaining - take
		picked = picked + take
	end

	if picked > 0 and ply.UpdateInventory then
		ply:UpdateInventory()
	end

	return picked
end

local activeCasePickups = {}

local function cancelCasePickup(ply)
	local st = activeCasePickups[ply]
	if not st then return end
	activeCasePickups[ply] = nil

	if IsValid(ply) then
		if net.SendSingleMessage then
			net.SendSingleMessage("RemovePropgressBar", ply)
		end
		if DarkRP and DarkRP.StopAnimation then
			DarkRP.StopAnimation(ply)
		end
	end
end

local function finishCasePickup(ply, originPos)
	if not isFreeOperand(ply) or not istable(MW_CASES) then return end

	local maxDistSqr = CASES_PICKUP_DIST * CASES_PICKUP_DIST
	if ply:GetPos():DistToSqr(originPos) > maxDistSqr then return end

	local changedIds = {}
	local totalPicked = 0
	local fullBlocked = false

	for id, entry in pairs(MW_CASES) do
		if istable(entry) and isvector(entry.pos) and istable(entry.cases) and entry.pos:DistToSqr(ply:GetPos()) <= maxDistSqr then
			local entryChanged = false

			for caseClass, num in pairs(entry.cases) do
				local count = math.floor(tonumber(num) or 0)
				if count > 0 then
					local got = giveCasingsToPlayer(ply, caseClass, count, true)
					if got > 0 then
						totalPicked = totalPicked + got
						entryChanged = true
						if got >= count then
							entry.cases[caseClass] = nil
						else
							entry.cases[caseClass] = count - got
							fullBlocked = true
						end
					else
						fullBlocked = true
					end
				else
					entry.cases[caseClass] = nil
				end
			end

			if next(entry.cases) == nil then
				MW_CASES[id] = nil
				entryChanged = true
			end

			if entryChanged then
				changedIds[#changedIds + 1] = id
			end
		end
	end

	if #changedIds > 0 then
		broadcastCasesDelta(changedIds)
	end

	if totalPicked > 0 then
		ply:EmitSound("items/ammopickup.wav", 55, 112, 0.5)
		if DarkRP and DarkRP.notify then
			DarkRP.notify(ply, 0, 3, "Упаковано гильз в пакетик: " .. tostring(totalPicked) .. " шт.")
		end
	elseif fullBlocked and DarkRP and DarkRP.notify then
		DarkRP.notify(ply, 1, 3, "В карманах недостаточно места для сбора гильз.")
	end
end

timer.Create("MW19_CasePickupThink", 0.1, 0, function()
	local CT = CurTime()
	local maxDistSqr = CASES_PICKUP_DIST * CASES_PICKUP_DIST

	for ply, st in pairs(activeCasePickups) do
		if not IsValid(ply) or not isFreeOperand(ply) or ply:GetPos():DistToSqr(st.pos) > maxDistSqr then
			cancelCasePickup(ply)
		elseif CT >= st.finish then
			activeCasePickups[ply] = nil
			finishCasePickup(ply, st.pos)
		end
	end
end)

concommand.Add("mw_lookupcases", function(ply)
	if not isFreeOperand(ply) then return end
	if activeCasePickups[ply] then return end
	if DarkRP.NetDelay(ply, 0.5) then return end
	if not istable(MW_CASES) then return end

	local plyPos = ply:GetPos()
	local maxDistSqr = CASES_PICKUP_DIST * CASES_PICKUP_DIST
	local totalCount = 0
	local minUnitWeight = math.huge

	for _, entry in pairs(MW_CASES) do
		if istable(entry) and isvector(entry.pos) and istable(entry.cases) and entry.pos:DistToSqr(plyPos) <= maxDistSqr then
			for caseClass, num in pairs(entry.cases) do
				local c = math.floor(tonumber(num) or 0)
				if c > 0 then
					totalCount = totalCount + c
					local jdata = DarkRP and DarkRP.Junk and DarkRP.Junk[caseClass]
					local w = istable(jdata) and tonumber(jdata.weight) or 0.004
					if w < minUnitWeight then minUnitWeight = w end
				end
			end
		end
	end

	if totalCount <= 0 then return end

	if ply.HaveSpace and minUnitWeight < math.huge and not ply:HaveSpace(minUnitWeight) then
		if DarkRP and DarkRP.notify then
			DarkRP.notify(ply, 1, 3, "В карманах недостаточно места для сбора гильз.")
		end
		return
	end

	-- Скорость сбора напрямую зависит от количества гильз
	local duration = math.Clamp(0.8 + totalCount * 0.25, 1.0, 12.0)
	if MCR and isfunction(MCR.HasTatoo) and MCR.HasTatoo(ply, "a3") then
		duration = math.max(duration * 0.7, 0.7)
	end

	activeCasePickups[ply] = {
		pos = plyPos,
		finish = CurTime() + duration,
	}

	net.Start("DrawProgressBar")
		net.WriteFloat(duration)
	net.Send(ply)

	ply:EmitSound("locker-equip-001.wav", 55, 105, 0.5)
	if DarkRP and DarkRP.ForceAnimation then
		DarkRP.ForceAnimation(ply, "pickup", math.min(duration, 1.5))
	end
end)

-- Фоновая очистка старых точек стреляных гильз (старше 30 минут)
timer.Create("MW19_CasesCleanup", 300, 0, function()
	if not istable(MW_CASES) then return end

	local now = CurTime()
	local expired = {}

	for id, entry in pairs(MW_CASES) do
		if not istable(entry) or not istable(entry.cases) or next(entry.cases) == nil or (now - (tonumber(entry.last) or 0)) > CASES_TTL then
			MW_CASES[id] = nil
			expired[#expired + 1] = id
		end
	end

	if #expired > 0 then
		broadcastCasesDelta(expired)
	end
end)
