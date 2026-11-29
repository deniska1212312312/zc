--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

--[[---------------------------------------------------------------------------
	Районный сейф (slawer_mayor_safe) - сервер

	Базовый бюджет до $5,000 хранится на центральном счёте ратуши; средства
	сверх $5,000 при улучшении «Локализация бюджета» (client/util.lua:80)
	составляют локальный бюджет сейфа.
	Администратор может вносить свои деньги в казну и снимать локальный бюджет
	(WithdrawSafe, CloseSafe, OpenSafeMenu, ToggleSafeAnim).
	Криминал (CFG.LockpickWhitelist) может взломать сейф отмычкой за
	CFG.LockpickTime секунд и украсть локальный бюджет под сирену сигнализации.
---------------------------------------------------------------------------]]
local DEFAULT_MODEL = "models/anthon/safebox.mdl"
local SAFE_RANGE = 150 * 150
local CENTRAL_PROTECTED = 5000
local WITHDRAW_COOLDOWN = 5
local ROBBERY_COOLDOWN = 600

function ENT:Initialize()
	local model = self:GetModel()

	if not model or model == "" or model == "models/error.mdl" then
		self:SetModel(DEFAULT_MODEL)
	end

	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetUseType(SIMPLE_USE)

	local phys = self:GetPhysicsObject()

	if IsValid(phys) then
		phys:Wake()
	end

	self.SafeOpen = false
end

function ENT:SetOpenState(open)
	open = open and true or false
	if self.SafeOpen == open then return end

	self.SafeOpen = open

	Slawer.Mayor:NetStart("ToggleSafeAnim", {
		ent = self:EntIndex(),
		open = open,
	})

	self:EmitSound(open and "doors/door_metal_thin_open1.wav" or "doors/door_metal_thin_close2.wav", 65, 100)
end

function ENT:StartAlarm()
	local duration = math.max(tonumber(Slawer.Mayor.CFG.AlarmDuration) or 20, 1)
	local tname = "Slawer.Mayor.SafeAlarm." .. self:EntIndex()

	self:EmitSound("ambient/alarms/alarm1.wav", 85, 100)

	timer.Create(tname, 4, math.max(1, math.floor(duration / 4)), function()
		if not IsValid(self) then
			timer.Remove(tname)
			return
		end

		self:EmitSound("ambient/alarms/alarm1.wav", 85, 100)
	end)

	timer.Create(tname .. ".Close", duration, 1, function()
		if IsValid(self) then
			self:StopSound("ambient/alarms/alarm1.wav")
			self:SetOpenState(false)
		end
	end)
end

function ENT:OnRemove()
	local idx = self:EntIndex()
	timer.Remove("Slawer.Mayor.SafeAlarm." .. idx)
	timer.Remove("Slawer.Mayor.SafeAlarm." .. idx .. ".Close")
	self:StopSound("ambient/alarms/alarm1.wav")
end

function ENT:Use(ply)
	if Slawer.Mayor.CFG.DisabledModules["funds"] then return end
	if not IsValid(ply) or not ply:IsPlayer() or not ply:IsFreeman() then return end
	if DarkRP and DarkRP.UseDelay and DarkRP.UseDelay(self, 1) then return end

	if not ply:isMayor() then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
		return
	end

	self:SetOpenState(true)

	Slawer.Mayor:NetStart("OpenSafeMenu", {
		ent = self:EntIndex(),
	}, ply)
end

local function validSafe(ply, idx)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:isMayor() or not ply:IsFreeman() then return nil end

	local ent = isnumber(idx) and Entity(math.floor(idx)) or nil
	if not IsValid(ent) or ent:GetClass() ~= "slawer_mayor_safe" then return nil end
	if ent:GetPos():DistToSqr(ply:GetPos()) > SAFE_RANGE then return nil end

	return ent
end

local function localBudget()
	return math.max(Slawer.Mayor:GetFunds() - CENTRAL_PROTECTED, 0)
end

Slawer.Mayor:NetReceive("CloseSafe", function(ply, tbl)
	if Slawer.Mayor.CFG.DisabledModules["funds"] or not istable(tbl) then return end

	local ent = validSafe(ply, tonumber(tbl.ent))
	if not ent then return end

	ent:SetOpenState(false)
end)

Slawer.Mayor:NetReceive("WithdrawSafe", function(ply, tbl)
	if Slawer.Mayor.CFG.DisabledModules["funds"] or not istable(tbl) then return end

	local ent = validSafe(ply, tonumber(tbl.ent))
	if not ent then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	if not ent.SafeOpen then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("SafeMustBeOpen"))
		return
	end

	local now = CurTime()

	if ply.NextSafeWithdraw and ply.NextSafeWithdraw > now then
		DarkRP.notify(ply, 1, 4, string.format(Slawer.Mayor:L("WaitUntilNextWithdraw"), math.ceil(ply.NextSafeWithdraw - now)))
		return
	end

	local amt = tonumber(tbl.amount)
	if not amt or amt ~= amt or amt == math.huge or amt == -math.huge then return end
	amt = math.floor(amt)
	if amt <= 0 then return end

	if tbl.deposit then
		if not ply:canAfford(amt) then
			DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("AnErrorHasOccured"))
			return
		end

		if Slawer.Mayor:GetFunds() + amt > Slawer.Mayor:GetMaxFunds() then
			DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("CantDepositThatMuch"))
			return
		end

		ply.NextSafeWithdraw = now + WITHDRAW_COOLDOWN
		ply:addMoney(-amt)
		Slawer.Mayor:AddFunds(amt)

		DarkRP.notify(ply, 0, 4, Slawer.Mayor:L("SuccessfullyDeposited"))
		DarkRP.log("money", ply, nil, "внёс в районный сейф $" .. amt, nil, amt, ent)
	else
		local avail = localBudget()

		if amt > avail then
			DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NotEnoughFunds"))
			return
		end

		ply.NextSafeWithdraw = now + WITHDRAW_COOLDOWN
		Slawer.Mayor:AddFunds(-amt)
		ply:addMoney(amt)

		DarkRP.notify(ply, 0, 4, Slawer.Mayor:L("SuccessfullyWithdrew"))
		DarkRP.log("money", ply, nil, "снял из локального бюджета сейфа $" .. amt, nil, amt, ent)
	end
end)

--[[---------------------------------------------------------------------------
	Взлом сейфа отмычкой
---------------------------------------------------------------------------]]
local function countPolice()
	if DarkRP and DarkRP.GetPolice then
		return #DarkRP.GetPolice()
	end

	local n = 0

	for _, v in ipairs(player.GetHumans()) do
		if v:isCP() then n = n + 1 end
	end

	return n
end

hook.Add("canLockpick", "Slawer.Mayor.SafeLockpick", function(ply, ent)
	if not IsValid(ent) or ent:GetClass() ~= "slawer_mayor_safe" then return end
	if Slawer.Mayor.CFG.DisabledModules["funds"] then return false end
	if not IsValid(ply) or not ply:IsPlayer() or ply:isMayor() or ply:isCP() or ply:isEMS() then return false end

	local whitelist = Slawer.Mayor.CFG.LockpickWhitelist

	if istable(whitelist) and next(whitelist) ~= nil then
		local jobName = team.GetName(ply:Team())

		if not whitelist[jobName] then
			DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
			return false
		end
	end

	local minCops = tonumber(Slawer.Mayor.CFG.MinCopsToLockpick) or 0

	if countPolice() < minCops then
		DarkRP.notify(ply, 1, 4, "Недостаточно сотрудников полиции на смене!")
		return false
	end

	if ent.NextRobbery and ent.NextRobbery > CurTime() then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("PleaseWait"))
		return false
	end

	if localBudget() <= 0 then
		DarkRP.notify(ply, 1, 4, "Локальный бюджет в сейфе пуст!")
		return false
	end

	return true
end)

hook.Add("onLockpickCompleted", "Slawer.Mayor.SafeLockpick", function(ply, succeeded, ent)
	if not succeeded or not IsValid(ent) or ent:GetClass() ~= "slawer_mayor_safe" then return end
	if not IsValid(ply) or not ply:IsPlayer() then return end

	local stolen = localBudget()
	ent.NextRobbery = CurTime() + ROBBERY_COOLDOWN
	ent:SetOpenState(true)
	ent:StartAlarm()

	if stolen > 0 then
		Slawer.Mayor:AddFunds(-stolen)

		local pos = ent:GetPos() + ent:GetForward() * 24 + Vector(0, 0, 16)
		local bag = DarkRP and DarkRP.createMoneyBag and DarkRP.createMoneyBag(pos, stolen, ply)

		if not IsValid(bag) then
			ply:addMoney(stolen)
		end
	end

	if ply.wanted then
		ply:wanted(nil, "Ограбление районного сейфа")
	end

	for _, v in ipairs(player.GetHumans()) do
		if v:isCP() or v:isMayor() then
			DarkRP.notify(v, 1, 6, "Сработала сигнализация! Взломан районный сейф в ратуше!")
		end
	end

	DarkRP.log("money", ply, nil, "взломал районный сейф на $" .. stolen, nil, stolen, ent)
end)
