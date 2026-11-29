--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Выборы районного администратора (Slawer.Elections) - сервер
	Клиентская анкета: client/vgui/registration.lua, диалог секретаря ратуши:
	mc_simple_npcs/lua/mcs_npcs/sh_npcspawn.lua:790 (MenuOpenRegister)

	Состояния GlobalInt("Slawer.Elections:CurrentState"):
	  0 - выборы не идут (ожидание первого кандидата в отсутствие администратора)
	  1 - приём анкет кандидатов (RegistrationDuration = 300 с, до MaxCandidates = 5)
	  2 - рассмотрение заявок и подведение итогов (VotingDuration = 30 с;
	      клиент автоматически закрывает открытые окна анкеты при CurrentState > 1)

	Кандидат отвечает на 4 основных вопроса (MainQuestions) и 3 случайных
	дополнительных вопроса (OtherQuestions), оплачивая пошлину PriceToRegister ($100)
	в казну района. Кандидаты с провальным баллом (<= 0, включая стоп-ответы -1000)
	отсеиваются мэрией Нью-Йорка. Победитель с наибольшим итоговым баллом занимает
	TEAM_MAYOR, получает цвет рубашки/галстука выбранной партии (shirtid) и
	партийный бонус развития района (PoliticalGroups[id].onset -> UpUpgrade).
---------------------------------------------------------------------------]]

local STATE_IDLE = 0
local STATE_REGISTER = 1
local STATE_VOTING = 2

local NPC_RANGE = 300 * 300
local HALL_LOBBY_POS = Vector(2508.5, 5103.5, 0)
local REQUIRED_SUB_COUNT = 3

-- Соответствие ответа #1..5 в MainQuestions[1] («К какой партии вы бы себя отнесли?»)
-- записям таблицы Slawer.Elections.CFG.PoliticalGroups[1..5]
local ANSWER_TO_PARTY = {
	[1] = 4, -- Демократическая
	[2] = 3, -- Республиканская
	[3] = 5, -- Коммунистическая (-1000)
	[4] = 2, -- Радикальная партия Боба
	[5] = 1, -- Без партии
}

Slawer.Elections.Candidates = Slawer.Elections.Candidates or {}
Slawer.Elections.AppliedSIDs = Slawer.Elections.AppliedSIDs or {}
Slawer.Elections.VotedSIDs = Slawer.Elections.VotedSIDs or {}

local function getState()
	return GetGlobalInt("Slawer.Elections:CurrentState", STATE_IDLE)
end

local function setState(st)
	SetGlobalInt("Slawer.Elections:CurrentState", st)
end

local function hasMayor()
	return TEAM_MAYOR ~= nil and #team.GetPlayers(TEAM_MAYOR) > 0
end

local function notify(ply, err, msg)
	if IsValid(ply) and DarkRP and DarkRP.notify then
		DarkRP.notify(ply, err and 1 or 0, 5, msg)
	end
end

local function nearSecretary(ply)
	if Slawer.Elections.RegisterFromAnywhere then return true end

	local pos = ply:GetPos()
	local foundNpc = false

	for _, npc in ipairs(ents.FindByClass("mcs_npc")) do
		if IsValid(npc) and isfunction(npc.GetUID) and npc:GetUID() == "mayor" then
			foundNpc = true

			if npc:GetPos():DistToSqr(pos) <= NPC_RANGE then
				return true
			end
		end
	end

	if foundNpc then
		return false
	end

	-- если на тестовой карте NPC ещё не расставлены, проверяем холл ратуши только при реальных координатах
	if pos:IsZero() then
		return true
	end

	return pos:DistToSqr(HALL_LOBBY_POS) <= (NPC_RANGE * 4)
end

local function canPlayerRun(ply)
	if not IsValid(ply) or not ply:IsPlayer() or ply.DarkRPUnInitialized then
		return false, Slawer.Elections:L("cannot_register")
	end

	if not ply:Alive() or (isfunction(ply.IsFreeman) and not ply:IsFreeman()) then
		return false, Slawer.Elections:L("cannot_register")
	end

	if (isfunction(ply.isCP) and ply:isCP()) or (isfunction(ply.isEMS) and ply:isEMS()) then
		return false, Slawer.Elections:L("not_allowed_to_register")
	end

	if (isfunction(ply.isWanted) and ply:isWanted()) or (isfunction(ply.isArrested) and ply:isArrested()) then
		return false, Slawer.Elections:L("not_allowed_to_register")
	end

	local char = tonumber(ply:getDarkRPVar("character"))

	if char and char ~= 1 then
		return false, Slawer.Elections:L("not_allowed_to_register")
	end

	local blacklist = Slawer.Elections.Blacklist or {}
	local jobName = team.GetName(ply:Team())

	if blacklist[ply:Team()] or (jobName ~= "" and blacklist[jobName]) then
		return false, Slawer.Elections:L("not_allowed_to_register")
	end

	if TEAM_MAYOR and isfunction(ply.isTeamBanned) and ply:isTeamBanned(TEAM_MAYOR) then
		return false, Slawer.Elections:L("not_allowed_to_register")
	end

	return true
end

-- Проверка ответов анкеты на сервере: возвращает ok, score, partyIndex
local function evaluateQuestionnaire(data)
	if not istable(data) or not istable(data.mainansw) or not istable(data.subansw) then
		return false
	end

	local mainQuestions = Slawer.Elections.MainQuestions or {}
	local otherQuestions = Slawer.Elections.OtherQuestions or {}
	local totalScore = 0
	local partyAns = nil

	for qid, q in ipairs(mainQuestions) do
		local ans = tonumber(data.mainansw[qid]) or tonumber(data.mainansw[tostring(qid)])
		if not ans or ans ~= math.floor(ans) then return false end

		local opt = istable(q.a) and q.a[ans]
		if not istable(opt) then return false end

		totalScore = totalScore + (tonumber(opt[2]) or 0)

		if qid == 1 then
			partyAns = ans
		end
	end

	local subCount = 0
	local seenSub = {}

	for rawId, rawAns in pairs(data.subansw) do
		local qid = tonumber(rawId)
		local ans = tonumber(rawAns)
		if not qid or qid ~= math.floor(qid) or seenSub[qid] then return false end
		if not ans or ans ~= math.floor(ans) then return false end

		local q = otherQuestions[qid]
		local opt = istable(q) and istable(q.a) and q.a[ans]
		if not istable(opt) then return false end

		seenSub[qid] = true
		subCount = subCount + 1
		totalScore = totalScore + (tonumber(opt[2]) or 0)
	end

	local needSub = math.min(REQUIRED_SUB_COUNT, #otherQuestions)
	if subCount ~= needSub then return false end

	local partyIdx = ANSWER_TO_PARTY[partyAns] or 1
	local groups = Slawer.Elections.CFG and Slawer.Elections.CFG.PoliticalGroups

	if not istable(groups) or not istable(groups[partyIdx]) then
		return false, nil, nil, Slawer.Elections:L("invalid_political_group")
	end

	return true, totalScore, partyIdx
end

local function applyPartyOutfit(ply, group)
	if not IsValid(ply) or not istable(group) or not group.shirtid then return end
	if not MCR or not MCR.SetMatID then return end

	local slot = ply:getDarkRPVar("character")
	local char = istable(ply.characters) and slot and ply.characters[slot]
	local gender = (istable(char) and char.gender) or ply:getDarkRPVar("gender") or "male"

	MCR.SetMatID(ply, gender, "shirt", group.shirtid)
end

local function resetElectionData(refund)
	timer.Remove("Slawer.Elections.Registration")
	timer.Remove("Slawer.Elections.Voting")

	if refund then
		local fee = math.max(math.Round(tonumber(Slawer.Elections.PriceToRegister) or 100), 0)

		if fee > 0 then
			for _, cand in ipairs(Slawer.Elections.Candidates or {}) do
				if IsValid(cand.ply) and isfunction(cand.ply.addMoney) then
					cand.ply:addMoney(fee)
				end
			end
		end
	end

	Slawer.Elections.Candidates = {}
	Slawer.Elections.AppliedSIDs = {}
	Slawer.Elections.VotedSIDs = {}
	setState(STATE_IDLE)
end

Slawer.Elections.Cancel = function(_, refund)
	resetElectionData(refund)
end

function Slawer.Elections:FinishElections()
	if getState() == STATE_IDLE then return end

	if not TEAM_MAYOR or not DarkRP or not DarkRP.Teams or not DarkRP.Teams[TEAM_MAYOR] then
		DarkRP.notifyAll(1, 5, self:L("no_mayor_job"))
		resetElectionData(true)
		return
	end

	if hasMayor() then
		resetElectionData(true)
		return
	end

	local bestCand = nil
	local bestTotal = nil

	for _, cand in ipairs(self.Candidates or {}) do
		local p = cand.ply

		if IsValid(p) and canPlayerRun(p) and cand.score > 0 then
			local total = cand.score + (tonumber(cand.votes) or 0) * 2

			if not bestTotal or total > bestTotal then
				bestCand = cand
				bestTotal = total
			end
		end
	end

	resetElectionData(false)

	if not bestCand or not IsValid(bestCand.ply) then
		DarkRP.notifyAll(1, 5, self:L("no_candidate_elected"))
		return
	end

	local winner = bestCand.ply
	local group = self.CFG.PoliticalGroups[bestCand.party]

	winner.MayorPoliticalGroup = bestCand.party
	winner.MayorShirtID = istable(group) and group.shirtid or nil

	if Slawer.Mayor then
		Slawer.Mayor.Petition = 0
		Slawer.Mayor.Petitioner = {}
		Slawer.Mayor.Proyob = 0
		Slawer.Mayor.Power = 30
	end

	Slawer.Elections.Appointing = true
	local changed = winner:ChangeTeam(TEAM_MAYOR, true)
	Slawer.Elections.Appointing = nil

	if not changed then
		winner.MayorPoliticalGroup = nil
		winner.MayorShirtID = nil
		DarkRP.notifyAll(1, 5, self:L("no_candidate_elected"))
		return
	end

	applyPartyOutfit(winner, group)

	if istable(group) and isfunction(group.onset) then
		group.onset()
	end

	local winName = isfunction(winner.FullName) and winner:FullName() or winner:Nick()
	DarkRP.notifyAll(0, 6, string.format(self:L("x_elected"), winName))

	if DarkRP.log then
		DarkRP.log("other", winner, nil, string.format("избран районным администратором (%s, балл %d)",
			istable(group) and group.name or "?", bestTotal or 0))
	end
end

function Slawer.Elections:StartVotingPhase()
	if getState() ~= STATE_REGISTER then return end

	timer.Remove("Slawer.Elections.Registration")

	if hasMayor() then
		resetElectionData(true)
		return
	end

	local validCount = 0

	for _, cand in ipairs(self.Candidates or {}) do
		if IsValid(cand.ply) and canPlayerRun(cand.ply) then
			validCount = validCount + 1
		end
	end

	local minCands = math.max(tonumber(self.MinCandidatesToBegin) or 1, 1)

	if validCount < minCands then
		resetElectionData(false)
		DarkRP.notifyAll(1, 5, self:L("no_candidate_elected"))
		return
	end

	setState(STATE_VOTING)

	local dur = math.max(tonumber(self.VotingDuration) or 30, 1)

	timer.Create("Slawer.Elections.Voting", dur, 1, function()
		Slawer.Elections:FinishElections()
	end)
end

--[[---------------------------------------------------------------------------
	Приём анкеты кандидата (register) и голосов (vote)
---------------------------------------------------------------------------]]
Slawer.Elections:NetReceive("register", function(ply, data)
	if hasMayor() then
		notify(ply, true, Slawer.Elections:L("there_is_already_mayor"))
		return
	end

	local state = getState()

	if state > STATE_REGISTER then
		notify(ply, true, Slawer.Elections:L("cannot_register"))
		return
	end

	local okRun, errRun = canPlayerRun(ply)

	if not okRun then
		notify(ply, true, errRun)
		return
	end

	if not nearSecretary(ply) then
		notify(ply, true, Slawer.Elections:L("must_use_npc_register"))
		return
	end

	local sid = ply:SteamID() or tostring(ply:EntIndex())

	if Slawer.Elections.AppliedSIDs[sid] then
		notify(ply, true, Slawer.Elections:L("already_registered"))
		return
	end

	local maxCands = math.max(tonumber(Slawer.Elections.MaxCandidates) or 5, 1)

	if #Slawer.Elections.Candidates >= maxCands then
		notify(ply, true, Slawer.Elections:L("no_more_candidates"))
		return
	end

	local okForm, score, partyIdx, errForm = evaluateQuestionnaire(data)

	if not okForm then
		notify(ply, true, errForm or Slawer.Elections:L("error_occured"))
		return
	end

	local fee = math.max(math.Round(tonumber(Slawer.Elections.PriceToRegister) or 100), 0)

	if fee > 0 and not ply:canAfford(fee) then
		notify(ply, true, Slawer.Elections:L("not_enough_money_to_register"))
		return
	end

	if fee > 0 then
		ply:addMoney(-fee)

		if Slawer.Mayor and Slawer.Mayor.AddFunds then
			Slawer.Mayor:AddFunds(fee)
		end
	end

	Slawer.Elections.AppliedSIDs[sid] = true
	Slawer.Elections.Candidates[#Slawer.Elections.Candidates + 1] = {
		ply = ply,
		sid = sid,
		uid = ply:UserID(),
		score = score,
		party = partyIdx,
		votes = 0,
		time = CurTime(),
	}

	notify(ply, false, Slawer.Elections:L("registered"))

	if DarkRP and DarkRP.log then
		local grp = Slawer.Elections.CFG.PoliticalGroups[partyIdx]
		DarkRP.log("other", ply, nil, string.format("подал заявку на выборы (%s, балл анкеты %d)",
			istable(grp) and grp.name or "?", score))
	end

	if state == STATE_IDLE then
		setState(STATE_REGISTER)

		local hudMsg = Slawer.Elections.HUDTexts and Slawer.Elections.HUDTexts[1]

		if isstring(hudMsg) and hudMsg ~= "" then
			DarkRP.notifyAll(0, 6, hudMsg)
		end

		local regDur = math.max(tonumber(Slawer.Elections.RegistrationDuration) or 300, 5)

		timer.Create("Slawer.Elections.Registration", regDur, 1, function()
			Slawer.Elections:StartVotingPhase()
		end)
	end

	if #Slawer.Elections.Candidates >= maxCands then
		Slawer.Elections:StartVotingPhase()
	end
end)

Slawer.Elections:NetReceive("vote", function(ply, data)
	if getState() ~= STATE_VOTING or not istable(data) then
		notify(ply, true, Slawer.Elections:L("cannot_vote_now"))
		return
	end

	if not IsValid(ply) or not ply:IsPlayer() or ply.DarkRPUnInitialized or not ply:Alive() then
		notify(ply, true, Slawer.Elections:L("cannot_vote_now"))
		return
	end

	if not Slawer.Elections.VoteFromAnywhere and not nearSecretary(ply) then
		notify(ply, true, Slawer.Elections:L("must_use_npc_vote"))
		return
	end

	local sid = ply:SteamID() or tostring(ply:EntIndex())

	if Slawer.Elections.VotedSIDs[sid] then
		notify(ply, true, Slawer.Elections:L("already_voted"))
		return
	end

	local targetUid = tonumber(data.uid or data.id or data.candidate)
	local found

	for _, cand in ipairs(Slawer.Elections.Candidates or {}) do
		if IsValid(cand.ply) and (cand.uid == targetUid or cand.ply:EntIndex() == targetUid) then
			found = cand
			break
		end
	end

	if not found then
		notify(ply, true, Slawer.Elections:L("invalid_candidate"))
		return
	end

	Slawer.Elections.VotedSIDs[sid] = true
	found.votes = (tonumber(found.votes) or 0) + 1
	notify(ply, false, Slawer.Elections:L("voted"))
end)

--[[---------------------------------------------------------------------------
	Сохранение партийного галстука/рубашки администратора и очистка при смене команды
---------------------------------------------------------------------------]]
hook.Add("PlayerSpawn", "Slawer.Elections.MayorShirt", function(ply)
	if not IsValid(ply) or not ply:isMayor() or not ply.MayorPoliticalGroup then return end

	local group = Slawer.Elections.CFG.PoliticalGroups[ply.MayorPoliticalGroup]

	if istable(group) then
		timer.Simple(0, function()
			if IsValid(ply) and ply:isMayor() then
				applyPartyOutfit(ply, group)
			end
		end)
	end
end)

hook.Add("OnPlayerChangedTeam", "Slawer.Elections.TeamTrack", function(ply, oldTeam, newTeam)
	if TEAM_MAYOR and oldTeam == TEAM_MAYOR and newTeam ~= TEAM_MAYOR and IsValid(ply) then
		ply.MayorPoliticalGroup = nil
		ply.MayorShirtID = nil
	end

	if TEAM_MAYOR and newTeam == TEAM_MAYOR and not Slawer.Elections.Appointing and getState() ~= STATE_IDLE then
		resetElectionData(true)
	end
end)

hook.Add("PostCleanupMap", "Slawer.Elections.Cleanup", function()
	if hasMayor() and getState() ~= STATE_IDLE then
		resetElectionData(true)
	end
end)
