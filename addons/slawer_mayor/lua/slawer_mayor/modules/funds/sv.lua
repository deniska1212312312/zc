--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Казна района (бюджет ратуши), налоговые сборы и городские вложения - сервер

	Slawer.Mayor:SetFunds(n), Slawer.Mayor:AddFunds(n) - деньги казны (0..MaxFunds)
	Slawer.Mayor:SetMaxFunds(n) - лимит бюджета (улучшение #6 «Локализация бюджета»)
	UpdateTaxs   - изменение налогов gov / citizens / shops администратором у ПК
	Upgrade      - покупка улучшений 1..10 за счёт бюджета района
	SyncUpgrades / SyncTaxs - синхронизация уровней улучшений и налоговых ставок

	Эффекты улучшений (configuration.lua):
	  #1 Полицейские бронежилеты  - читает police/sv_loadout.lua
	  #2 Оптимизация логистики    - читает shared/makethings.lua
	  #3 Влияние (мэрия)          - открывает #4 «Налоги»
	  #4 Налоги                   - повышает лимит ставки налога (+2% за уровень)
	  #5 Влияние (район)          - OnUpgrade: Power = 30 + lvl * 20
	  #6 Локализация бюджета      - OnUpgrade: SetMaxFunds(10000 / 20000)
	  #7 Программа спонсирования  - периодические дотации муниципалитета в казну
	  #8 Программа трудоустройства - открывает муниципальные работы в MQS (configuration.lua:420)
	  #9 Программа субсидирования - компенсация налогового вычета с зарплаты из казны
	  #10 Обучение специалистов   - снижает потери и провалы во внештатных ситуациях (taxs/sv.lua)
---------------------------------------------------------------------------]]

local MAX_INT = 2147483647 -- GlobalInt: 32 бита со знаком
local TAX_COOLDOWN = 30
local SPONSOR_INTERVAL = 300
local SPONSOR_PER_WORKER = 25

Slawer.Mayor.Upgrades = Slawer.Mayor.Upgrades or {}

local function amount(n)
	n = tonumber(n)
	if not n or n ~= n or n == math.huge or n == -math.huge then return nil end

	return math.Round(n)
end

function Slawer.Mayor:SetMaxFunds(n)
	n = amount(n)
	if not n then return end

	SetGlobalInt("Slawer.Mayor:MaxFunds", math.Clamp(n, 0, MAX_INT))

	self:SetFunds(self:GetFunds())
end

function Slawer.Mayor:SetFunds(n)
	n = amount(n)
	if not n then return end

	SetGlobalInt("Slawer.Mayor:Funds", math.Clamp(n, 0, self:GetMaxFunds()))
end

function Slawer.Mayor:AddFunds(n)
	n = amount(n)
	if not n or n == 0 then return end

	self:SetFunds(self:GetFunds() + n)
end

function Slawer.Mayor:SyncUpgrades(target)
	self:NetStart("SyncUpgrades", self.Upgrades or {}, target)
end

-- бонусное повышение уровня городского вложения от победившей партии на выборах (slawer_elections)
function Slawer.Mayor:UpUpgrade(intID)
	intID = math.floor(tonumber(intID) or 0)
	local upg = self.CFG and self.CFG.Upgrades and self.CFG.Upgrades[intID]
	if not istable(upg) or not istable(upg.Levels) then return false end

	local cur = self:GetUpgradeLevel(intID)
	local maxLvl = self:GetUpgradeMaxLevel(intID)
	if cur >= maxLvl then return false end

	local nextLvl = cur + 1
	self.Upgrades[intID] = nextLvl

	if isfunction(upg.OnUpgrade) then
		upg.OnUpgrade(intID, nextLvl)
	end

	self:SyncUpgrades()

	return true
end

function Slawer.Mayor:SyncTaxs(target)
	self:NetStart("SyncTaxs", self.JobTaxs or {}, target)
end

function Slawer.Mayor:ResetAllCityState()
	self.Upgrades = {}
	self.Power = 30
	self.Proyob = 0
	self.Petition = 0
	self.Petitioner = {}

	self:SetMaxFunds(self.CFG.DefaultMaxFunds or 5000)

	for k in pairs(self.JobTaxs or {}) do
		self.JobTaxs[k] = 1
	end

	self:NetStart("AllReset")
	self:SyncUpgrades()
	self:SyncTaxs()
end

hook.Add("InitPostEntity", "Slawer.Mayor.Funds", function()
	if Slawer.Mayor.FundsLoaded then return end
	Slawer.Mayor.FundsLoaded = true

	Slawer.Mayor:SetMaxFunds(Slawer.Mayor.CFG.DefaultMaxFunds or 0)
	Slawer.Mayor:SetFunds(Slawer.Mayor.CFG.DefaultFunds or 0)
end)

hook.Add("DarkRP.PlayerLoaded", "Slawer.Mayor.SyncState", function(ply)
	if not IsValid(ply) then return end

	Slawer.Mayor:SyncUpgrades(ply)
	Slawer.Mayor:SyncTaxs(ply)
end)

--[[---------------------------------------------------------------------------
	Покупка улучшений района (Upgrade)
---------------------------------------------------------------------------]]
Slawer.Mayor:NetReceive("Upgrade", function(ply, tbl)
	if Slawer.Mayor.CFG.DisabledModules["funds"] or not istable(tbl) then return end

	if not Slawer.Mayor:MayorAtComputer(ply) then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	local id = math.floor(tonumber(tbl.id) or 0)
	local upg = Slawer.Mayor.CFG.Upgrades[id]
	if not istable(upg) or not istable(upg.Levels) then return end

	local curLevel = Slawer.Mayor:GetUpgradeLevel(id)
	local maxLevel = Slawer.Mayor:GetUpgradeMaxLevel(id)

	if curLevel >= maxLevel then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("UpgradesAlreadyMax"))
		return
	end

	if isfunction(upg.Check) and not upg.Check(ply, upg, id) then
		DarkRP.notify(ply, 1, 4, upg.CheckMsg or Slawer.Mayor:L("NoAccess"))
		return
	end

	local nextLvl = curLevel + 1
	local step = upg.Levels[nextLvl]
	local price = istable(step) and amount(step.Price) or nil
	if not price or price < 0 then return end

	if Slawer.Mayor:GetFunds() < price then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NotEnoughFunds"))
		return
	end

	Slawer.Mayor:AddFunds(-price)
	Slawer.Mayor.Upgrades[id] = nextLvl

	if isfunction(upg.OnUpgrade) then
		upg.OnUpgrade(id, nextLvl)
	end

	Slawer.Mayor:SyncUpgrades()
	DarkRP.notify(ply, 0, 4, Slawer.Mayor:L("UpgradeSuccessfullyBought"))
	DarkRP.log("money", ply, nil, string.format("вложился в улучшение «%s» (ур. %d) за $%d", tostring(upg.Name), nextLvl, price), nil, price)
end)

--[[---------------------------------------------------------------------------
	Обновление налоговых ставок (UpdateTaxs)
---------------------------------------------------------------------------]]
Slawer.Mayor:NetReceive("UpdateTaxs", function(ply, tbl)
	if Slawer.Mayor.CFG.DisabledModules["funds"] or Slawer.Mayor.CFG.DisabledModules["taxs"] then return end
	if not istable(tbl) then return end

	if not Slawer.Mayor:MayorAtComputer(ply) then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	local now = CurTime()

	if Slawer.Mayor.NextTaxUpdate and Slawer.Mayor.NextTaxUpdate > now then
		DarkRP.notify(ply, 1, 4, string.format(Slawer.Mayor:L("TaxsRecentlyUpdated"), math.ceil(Slawer.Mayor.NextTaxUpdate - now)))
		return
	end

	local maxTax = (tonumber(Slawer.Mayor.CFG.MaxTax) or 3) + Slawer.Mayor:GetUpgradeLevel(4) * 2
	local blacklist = Slawer.Mayor.CFG.TaxesBlacklist or {}
	local changed = false

	for cat in pairs(Slawer.Mayor.JobTaxs) do
		if not blacklist[cat] and tbl[cat] ~= nil then
			local rate = amount(tbl[cat])

			if rate then
				rate = math.Clamp(rate, 0, maxTax)

				if Slawer.Mayor.JobTaxs[cat] ~= rate then
					Slawer.Mayor.JobTaxs[cat] = rate
					changed = true
				end
			end
		end
	end

	if not changed then return end

	Slawer.Mayor.NextTaxUpdate = now + TAX_COOLDOWN
	Slawer.Mayor:SyncTaxs()

	DarkRP.notify(ply, 0, 4, Slawer.Mayor:L("TaxSuccessfullyUpdated"))
	DarkRP.log("other", ply, nil, string.format("обновил налоги: gov=%d%%, citizens=%d%%, shops=%d%%",
		Slawer.Mayor.JobTaxs.gov or 0,
		Slawer.Mayor.JobTaxs.citizens or 0,
		Slawer.Mayor.JobTaxs.shops or 0
	))
end)

--[[---------------------------------------------------------------------------
	Налог на зарплату, задержка выплат в комендантский час и субсидирование (#9)
---------------------------------------------------------------------------]]
hook.Add("playerGetSalary", "Slawer.Mayor.SalaryTax", function(ply, salary)
	if not IsValid(ply) then return end

	if GetGlobalBool("DarkRP_LockDown") then
		return true, DarkRP.getPhrase("tax_lockdown"), 0
	end

	if Slawer.Mayor.CFG.DisabledModules["taxs"] then return end
	if ply:getDarkRPVar("Arrested") or ply:getDarkRPVar("jailed") then return end

	salary = amount(salary) or 0
	if salary <= 0 then return end

	local job = DarkRP and DarkRP.Teams and DarkRP.Teams[ply:Team()]
	local stype = (istable(job) and isstring(job.stype) and job.stype) or "citizens"
	local blacklist = Slawer.Mayor.CFG.TaxesBlacklist or {}

	if blacklist[stype] or blacklist[team.GetName(ply:Team())] then
		return
	end

	local rate = tonumber(Slawer.Mayor.JobTaxs and Slawer.Mayor.JobTaxs[stype]) or 0
	if rate <= 0 then return end

	local tax = math.Clamp(math.Round(salary * rate / 100), 0, salary)
	if tax <= 0 then return end

	-- Улучшение #9 «Программа субсидирования»: возврат налогового вычета гражданам за счёт бюджета района
	if Slawer.Mayor:GetUpgradeLevel(9) > 0 then
		local curFunds = Slawer.Mayor:GetFunds()
		local subsidy = math.min(tax, curFunds)

		if subsidy > 0 then
			Slawer.Mayor:AddFunds(-subsidy)
		end

		local unsubsidized = tax - subsidy

		return false, nil, math.max(salary - unsubsidized, 0)
	end

	Slawer.Mayor:AddFunds(tax)

	return false, nil, math.max(salary - tax, 0)
end)

--[[---------------------------------------------------------------------------
	Улучшение #7 «Программа спонсирования»: муниципальные дотации за работающих
---------------------------------------------------------------------------]]
local function applySponsorshipGrant()
	if Slawer.Mayor.CFG.DisabledModules["funds"] then return end
	if not TEAM_MAYOR or #team.GetPlayers(TEAM_MAYOR) == 0 then return end

	local lvl = Slawer.Mayor:GetUpgradeLevel(7)
	if lvl <= 0 then return end

	local employed = 0

	for _, ply in ipairs(player.GetHumans()) do
		local sal = tonumber(ply:getDarkRPVar("salary")) or 0

		if sal > 10 and not ply:isMayor() then
			employed = employed + 1
		end
	end

	if employed > 0 then
		Slawer.Mayor:AddFunds(employed * lvl * SPONSOR_PER_WORKER)
	end
end

Slawer.Mayor.ApplySponsorshipGrant = applySponsorshipGrant

timer.Create("Slawer.Mayor.Sponsorship", SPONSOR_INTERVAL, 0, applySponsorshipGrant)

--[[---------------------------------------------------------------------------
	Уход администратора с поста: сброс петиций, ситуации, КЧ и AllResetWhenNoMayor
---------------------------------------------------------------------------]]
local function checkNoMayorLeft()
	if TEAM_MAYOR and #team.GetPlayers(TEAM_MAYOR) > 0 then return end

	Slawer.Mayor.Petition = 0
	Slawer.Mayor.Petitioner = {}
	Slawer.Mayor.Proyob = 0
	SetGlobalInt("Mayor_Sit", 0)
	timer.Remove("Slawer.Mayor.SitTimeout")

	if Slawer.Mayor.StopLockdown then
		Slawer.Mayor.StopLockdown()
	end

	if Slawer.Mayor.CFG.AllResetWhenNoMayor then
		Slawer.Mayor:ResetAllCityState()
	end
end

hook.Add("OnPlayerChangedTeam", "Slawer.Mayor.MayorLeft", function(ply, oldTeam, newTeam)
	if TEAM_MAYOR and oldTeam == TEAM_MAYOR and newTeam ~= TEAM_MAYOR then
		checkNoMayorLeft()
	end
end)

hook.Add("PlayerDisconnected", "Slawer.Mayor.MayorDisconnected", function(ply)
	if IsValid(ply) and ply:isMayor() then
		timer.Simple(0, checkNoMayorLeft)
	end
end)
