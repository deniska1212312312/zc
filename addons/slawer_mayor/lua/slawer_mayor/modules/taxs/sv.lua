--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Внештатные ситуации района (Slawer.Situations, Mayor_Sit / MayourAnsw)
	и комендантский час (Slawer.Mayor.lockdown) - сервер

	Клиент: client/vgui/menu.lua (окно «Новое сообщение», MayourAnsw)
	Данные ситуаций: modules/taxs/sh.lua (Slawer.Situations[1..16])
	Улучшение #10 «Обучение специалистов» смягчает последствия бездействия
	и повышает шанс успешного урегулирования силами районных служб.
---------------------------------------------------------------------------]]

local LOCKDOWN_DURATION = 300
local SITUATION_INTERVAL = 420
local SITUATION_TIMEOUT = 180

--[[---------------------------------------------------------------------------
	Комендантский час
---------------------------------------------------------------------------]]
function Slawer.Mayor.StopLockdown()
	if not GetGlobalBool("DarkRP_LockDown") then return false end

	SetGlobalBool("DarkRP_LockDown", false)
	timer.Remove("Slawer.Mayor.Lockdown")

	DarkRP.notifyAll(0, 5, DarkRP.getPhrase("lockdown_ended"))

	return true
end

function Slawer.Mayor.lockdown()
	if GetGlobalBool("DarkRP_LockDown") then return false end

	SetGlobalBool("DarkRP_LockDown", true)

	for _, ply in ipairs(player.GetHumans()) do
		ply:EmitSound("npc/overwatch/cityvoice/f_confirmcivilstatus_1_spkr.wav", 65, 100)
	end

	DarkRP.notifyAll(0, 5, DarkRP.getPhrase("lockdown_started"))

	timer.Create("Slawer.Mayor.Lockdown", LOCKDOWN_DURATION, 1, function()
		Slawer.Mayor.StopLockdown()
	end)

	return true
end

if DarkRP and DarkRP.defineChatCommand then
	DarkRP.defineChatCommand("unlockdown", function(ply)
		if not IsValid(ply) or not ply:isMayor() or not ply:IsFreeman() then return "" end

		if Slawer.Mayor.StopLockdown() then
			DarkRP.log("other", ply, nil, "остановил комендантский час")
		end

		return ""
	end)
end

--[[---------------------------------------------------------------------------
	Внештатные ситуации администратора
---------------------------------------------------------------------------]]
local PASSIVE_PATTERNS = {
	"ничего не",
	"проигнориров",
	"самотек",
	"самотёк",
	"никаких мер",
	"оставить как есть",
}

local function isPassiveChoice(text)
	local low = utf8 and utf8.lower and utf8.lower(tostring(text or "")) or string.lower(tostring(text or ""))

	for _, pat in ipairs(PASSIVE_PATTERNS) do
		if string.find(low, pat, 1, true) then
			return true
		end
	end

	return false
end

local function activeMayor()
	if not TEAM_MAYOR then return nil end

	local list = team.GetPlayers(TEAM_MAYOR)

	return IsValid(list[1]) and list[1] or nil
end

local function onSituationExpired()
	if GetGlobalInt("Mayor_Sit") == 0 then return end

	SetGlobalInt("Mayor_Sit", 0)

	local specLvl = Slawer.Mayor:GetUpgradeLevel(10)
	local mayor = activeMayor()

	if specLvl > 0 and math.random(100) <= specLvl * 40 then
		if IsValid(mayor) then
			DarkRP.notify(mayor, 0, 5, "Районные специалисты самостоятельно урегулировали внештатную ситуацию.")
		end
		return
	end

	Slawer.Mayor.Proyob = (tonumber(Slawer.Mayor.Proyob) or 0) + 1
	Slawer.Mayor.Power = math.max((tonumber(Slawer.Mayor.Power) or 30) - 5, 0)

	if IsValid(mayor) then
		DarkRP.notify(mayor, 1, 5, "Вы проигнорировали внештатную ситуацию! Доверие жителей снизилось.")
	end
end

function Slawer.Mayor:TriggerSituation(id)
	if not istable(Slawer.Situations) or #Slawer.Situations == 0 then return false end
	if GetGlobalInt("Mayor_Sit") ~= 0 then return false end

	local mayor = activeMayor()
	if not IsValid(mayor) then return false end

	id = tonumber(id) or math.random(1, #Slawer.Situations)
	if not Slawer.Situations[id] then return false end

	SetGlobalInt("Mayor_Sit", id)

	timer.Create("Slawer.Mayor.SitTimeout", SITUATION_TIMEOUT, 1, onSituationExpired)

	DarkRP.notify(mayor, 0, 6, "На рабочий компьютер ратуши поступило сообщение о внештатной ситуации!")

	return true, id
end

timer.Create("Slawer.Mayor.Situations", SITUATION_INTERVAL, 0, function()
	if Slawer.Mayor.CFG.DisabledModules["taxs"] then return end

	Slawer.Mayor:TriggerSituation()
end)

net.Receive("MayourAnsw", function(_, ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:isMayor() then return end
	if ply.NextMayorSitAnsw and ply.NextMayorSitAnsw > CurTime() then return end
	ply.NextMayorSitAnsw = CurTime() + 0.5

	local ans = net.ReadUInt(4)
	local sitId = GetGlobalInt("Mayor_Sit")
	local sit = sitId > 0 and Slawer.Situations and Slawer.Situations[sitId]
	if not istable(sit) or not istable(sit.answ) then return end

	local choiceText = sit.answ[ans]
	if not isstring(choiceText) then return end

	if not Slawer.Mayor:MayorAtComputer(ply) then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
		return
	end

	local rawCost = tonumber(sit.cost and sit.cost[ans]) or tonumber(string.match(choiceText, "%(%-(%d+)%$%)")) or 0
	local cost = math.max(math.Round(rawCost), 0)

	-- Улучшение #10 «Обучение специалистов» снижает затраты на экстренное реагирование (10% / 20%)
	local specLvl = Slawer.Mayor:GetUpgradeLevel(10)

	if cost > 0 and specLvl > 0 then
		cost = math.max(math.Round(cost * (1 - math.min(specLvl * 0.1, 0.3))), 0)
	end

	if cost > 0 and Slawer.Mayor:GetFunds() < cost then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NotEnoughFunds"))
		return
	end

	if cost > 0 then
		Slawer.Mayor:AddFunds(-cost)
	end

	SetGlobalInt("Mayor_Sit", 0)
	timer.Remove("Slawer.Mayor.SitTimeout")

	if istable(sit.func) and isfunction(sit.func[ans]) then
		sit.func[ans]()
	elseif string.find(choiceText, "чрезвычайные полномочия", 1, true) then
		Slawer.Mayor.lockdown()
	end

	local resultText
	local consequenceText

	if isPassiveChoice(choiceText) and cost == 0 then
		if specLvl > 0 then
			resultText = "Специалисты районных служб локализовали проблему в штатном режиме без выделения дополнительного бюджета."
			consequenceText = "Ситуация стабилизирована"
		else
			Slawer.Mayor.Proyob = (tonumber(Slawer.Mayor.Proyob) or 0) + 1
			Slawer.Mayor.Power = math.max((tonumber(Slawer.Mayor.Power) or 30) - 5, 0)
			resultText = "Бездействие районной администрации вызвало недовольство жителей и осложнило обстановку на местах."
			consequenceText = "Потеря влияния в районе"
		end
	else
		Slawer.Mayor.Power = (tonumber(Slawer.Mayor.Power) or 30) + (cost > 0 and 4 or 2)
		resultText = "Ваше распоряжение передано профильным службам района. Принятые меры позволили оперативно урегулировать ситуацию."
		consequenceText = cost > 0 and string.format("Выделено $%s (+Влияние)", string.Comma(cost)) or "Распоряжение исполнено (+Влияние)"
	end

	net.Start("MayourAnsw")
		net.WriteString(resultText)
		net.WriteString(consequenceText)
	net.Send(ply)

	DarkRP.log("other", ply, nil, string.format("решил ситуацию #%d вариантом #%d («%s», $%d)", sitId, ans, choiceText, cost))
end)
