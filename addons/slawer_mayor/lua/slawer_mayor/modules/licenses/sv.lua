--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Оформление и печать лицензий в компьютере ратуши (LicenseProcess) - сервер
	Клиент: modules/licenses/cl.lua; чтение документов: darkrp/modules/docs/

	4 вида документов:
	  business - «Лицензия на бизнес» (пошлины $10 саннадзор + $15 регистрация)
	  carry    - «Разрешение на ношение» (пошлины $10 саннадзор + $35 фед. проверка)
	  law      - «Временное удостоверение правового советника» ($100 палата + $35 фед. проверка,
	             выдаёт допуск NYC LD ранг 2 для трудоустройства юристом у секретаря ратуши)
	  gun      - «Печать повторной лицензии на оружие» по серийному номеру из базы N.L.R.
	             (DarkRP.GunLookup, без оригинала в N.L.R. дубликат не печатается)

	Готовый бланк (предмет doc с полями docid для DarkRP.OpenExtraLicense)
	помещается в ближайший принтер ратуши (mayor_printer), либо в карманы
	администратора, если принтера на карте нет.
---------------------------------------------------------------------------]]

local SEARCH_DELAY = 3
local STEP_DELAY = 2
local MAX_ID = 32
local DEFAULT_JAM_CHANCE = 15 -- вероятность зажёвывания бумаги принтером (%)

Slawer.Mayor.PaperJamChance = Slawer.Mayor.PaperJamChance or DEFAULT_JAM_CHANCE

local DOC_META = {
	business = {
		name = "Лицензия на бизнес",
		url = "https://cityrp.macnco.one/test/docs/businesslic.json",
		medFee = 10,
		regFee = 15,
	},
	carry = {
		name = "Разрешение на скрытое ношение",
		url = "https://cityrp.macnco.one/test/docs/gunlic.json",
		medFee = 10,
		regFee = 35,
	},
	law = {
		name = "Удостоверение правового советника",
		url = "https://cityrp.macnco.one/test/docs/lawlic.json",
		medFee = 100,
		regFee = 35,
	},
	gun = {
		name = "Лицензия на оружие",
		url = "https://cityrp.macnco.one/test/docs/weplic.json",
	},
}

Slawer.Mayor.LicenseSessions = Slawer.Mayor.LicenseSessions or {}

local function cleanQuery(val)
	if not isstring(val) and not isnumber(val) then return "" end

	return string.Trim(string.sub(tostring(val), 1, MAX_ID))
end

local function findCitizenByPass(passid)
	if passid == "" or not DarkRP then return nil end

	local ply = DarkRP.findBYPassID and DarkRP.findBYPassID(passid)

	if not IsValid(ply) and DarkRP.findBYCharacterID then
		ply = DarkRP.findBYCharacterID(passid)
	end

	if not IsValid(ply) or ply:getDarkRPVar("character") == nil then
		return nil
	end

	return ply
end

local function splitName(ply)
	local full = isfunction(ply.FullName) and ply:FullName() or ply:Nick()
	local parts = string.Explode(" ", tostring(full or ""))
	local first = parts[1] or "Неизвестно"
	local last = table.concat(parts, " ", 2)

	if last == "" then last = "-" end

	return first, last
end

local function passType(ply)
	local acc = tostring(isfunction(ply.AccountID) and ply:AccountID() or "1000")

	return "TYPE: " .. (string.sub(acc, 3, 4) ~= "" and string.sub(acc, 3, 4) or "01")
end

local function hasFederalBan(ply)
	if not IsValid(ply) then return true end
	if (isfunction(ply.isWanted) and ply:isWanted()) or ply:getDarkRPVar("wanted") then return true end
	if (isfunction(ply.isArrested) and ply:isArrested()) or ply:getDarkRPVar("Arrested") or ply:getDarkRPVar("jailed") then return true end

	return false
end

local function hasBarBan(ply)
	if not IsValid(ply) then return true end

	-- правовым советником по временному удостоверению может стать только гражданский персонаж без розыска
	local char = tonumber(ply:getDarkRPVar("character")) or 1

	return char ~= 1 or hasFederalBan(ply)
end

local function chargeFee(mayor, fee)
	fee = math.max(math.Round(tonumber(fee) or 0), 0)
	if fee <= 0 then return true end

	if not mayor:canAfford(fee) then
		DarkRP.notify(mayor, 1, 4, "У вас недостаточно личных средств для оплаты пошлины ($" .. fee .. ")!")
		return false
	end

	mayor:addMoney(-fee)
	Slawer.Mayor:AddFunds(fee)

	return true
end

local function buildDocItem(docTitle, url, target, serial, wepName)
	local base = (DarkRP and DarkRP.Junk and DarkRP.Junk["doc"]) or {
		name = "Документ",
		model = "models/props_lab/clipboard.mdl",
		weight = 0.05,
	}

	local item = (McINV and McINV.AddCustomItem and McINV.AddCustomItem(nil, INV_JUNK, "doc", base)) or table.Copy(base)
	if not istable(item) then return nil end

	local first, last = splitName(target)
	local gen = target:getDarkRPVar("gender") == "female" and "ЖЕН." or "МУЖ."
	local pid = tostring((DarkRP and DarkRP.PassId and DarkRP.PassId(target)) or "")

	item.class = "doc"
	item.name = docTitle
	item.docid = {
		type = "extra",
		url = url,
		name = first,
		sname = last,
		wep = tostring(wepName or ""),
		gender = gen,
		id = pid,
		id2 = tostring(serial or ""),
	}

	return item
end

local function nearestPrinter(pos)
	local best, bestDist

	for _, ent in ipairs(ents.FindByClass("mayor_printer")) do
		if IsValid(ent) then
			local d = ent:GetPos():DistToSqr(pos)

			if not bestDist or d < bestDist then
				best, bestDist = ent, d
			end
		end
	end

	return best
end

local function isPaperJammed(printer)
	if IsValid(printer) and printer.ForcePaperJam ~= nil then
		local forced = printer.ForcePaperJam and true or false
		printer.ForcePaperJam = nil

		return forced
	end

	local chance = math.Clamp(tonumber(Slawer.Mayor.PaperJamChance) or DEFAULT_JAM_CHANCE, 0, 100)
	if chance <= 0 then return false end

	return math.random(1, 100) <= chance
end

-- вернёт: ok (запустить анимацию печати), jammed (бумага зажёвана - без выдачи и без оповещений)
local function deliverPrintedDoc(mayor, item)
	if not istable(item) then return false, false end

	local printer = nearestPrinter(mayor:GetPos())

	if IsValid(printer) and isfunction(printer.AddItem) then
		local space = isfunction(printer.GetSpace) and printer:GetSpace() or 5
		local used = (McINV and McINV.GetSpace and istable(printer.inv) and McINV.GetSpace(printer.inv)) or 0
		local w = tonumber(item.weight) or 0.05

		if used + w > space + 0.001 then
			DarkRP.notify(mayor, 1, 4, "Лоток принтера переполнен! Заберите распечатанные документы.")
			return false, false
		end

		-- зажёвывание бумаги: штатный звук работы принтера, но документ не выходит и уведомлений нет
		if isPaperJammed(printer) then
			printer:EmitSound("ambient/machines/combine_terminal_idle2.wav", 60, 110)
			return true, true
		end

		if printer:AddItem(INV_JUNK, item) then
			printer:EmitSound("ambient/machines/combine_terminal_idle2.wav", 60, 110)
			return true, false
		end
	end

	if isfunction(mayor.AddItem) and mayor:AddItem(INV_JUNK, item) then
		return true, false
	end

	return false, false
end

local function getSessionMap(ply)
	local sid = ply:SteamID() or tostring(ply:EntIndex())
	Slawer.Mayor.LicenseSessions[sid] = Slawer.Mayor.LicenseSessions[sid] or {}

	return Slawer.Mayor.LicenseSessions[sid]
end

local function sendReply(ply, tbl)
	Slawer.Mayor:NetStart("LicenseProcess", tbl, ply)
end

local function handleCitizenLicense(ply, tp, data)
	local meta = DOC_META[tp]
	local passid = cleanQuery(data.passid)
	local map = getSessionMap(ply)
	local sess = map[tp]

	-- Шаг 1: первичный поиск гражданина в базе N.L.R.
	if not data.medcom and not data.registr and not data.print then
		local target = findCitizenByPass(passid)
		local reply = {
			type = tp,
			searching = CurTime(),
			seardelay = SEARCH_DELAY,
		}

		if IsValid(target) then
			local first, last = splitName(target)
			local realPass = tostring((DarkRP and DarkRP.PassId and DarkRP.PassId(target)) or passid)

			reply.userid = target:UserID()
			reply.name = first
			reply.sname = last
			reply.date = tostring(target:getDarkRPVar("age") or "01.01.1975")
			reply.passid = realPass
			reply.idtype = passType(target)
			reply.medcom = false
			reply.registr = false

			map[tp] = table.Copy(reply)
			map[tp].target = target
		else
			map[tp] = nil
		end

		sendReply(ply, reply)
		return
	end

	if not istable(sess) or tostring(sess.passid) ~= passid then
		sendReply(ply, {type = tp, searching = CurTime(), seardelay = STEP_DELAY})
		return
	end

	local target = IsValid(sess.target) and sess.target or findCitizenByPass(passid)

	if not IsValid(target) then
		map[tp] = nil
		sendReply(ply, {type = tp, searching = CurTime(), seardelay = STEP_DELAY})
		return
	end

	-- Шаг 2а: разрешение саннадзора / адвокатской палаты (medcom)
	if data.medcom and not sess.medcom then
		if not chargeFee(ply, meta.medFee) then return end

		if tp == "law" and hasBarBan(target) then
			sess.nomed = true
		else
			sess.medcom = true
		end

		sess.searching = CurTime()
		sess.seardelay = STEP_DELAY
	elseif data.registr and not sess.registr then
		-- Шаг 2б: локальная регистрация бизнеса / проверка федеральных ограничений (registr)
		if not chargeFee(ply, meta.regFee) then return end

		if (tp == "carry" or tp == "law") and hasFederalBan(target) then
			sess.nofed = true
		else
			sess.registr = true
		end

		sess.searching = CurTime()
		sess.seardelay = STEP_DELAY
	elseif data.print and sess.medcom and sess.registr and not sess.printed then
		-- Шаг 3: печать готового документа в принтер ратуши (при зажёвывании - только звук, без документа и без оповещений)
		local item = buildDocItem(meta.name, meta.url, target, "", "")
		local ok, jammed = deliverPrintedDoc(ply, item)
		if not ok then return end

		if not jammed then
			if tp == "carry" then
				target:SetDarkRPVar("HasGunlicense", "Оружие")
			elseif tp == "law" then
				target:SetDarkRPVar("Extralicense", "law")

				if MRS and MRS.GetPlyRank and MRS.SetPlayerRank then
					local curRank = tonumber((MRS.GetPlyRank(target, "NYC LD"))) or 0

					if curRank < 2 then
						MRS.SetPlayerRank(target, "NYC LD", 2, true)
					end
				end
			end

			DarkRP.log("other", ply, target, "распечатал документ «" .. meta.name .. "»")
		else
			DarkRP.log("other", ply, target, "принтер зажевал бумагу при печати «" .. meta.name .. "»")
		end

		sess.printed = not jammed or nil
		sess.jammed = jammed or nil
		sess.searching = CurTime()
		sess.seardelay = SEARCH_DELAY
	else
		return
	end

	local out = table.Copy(sess)
	if out.jammed then
		out.printed = true
	end
	out.target = nil
	sendReply(ply, out)
end

local function handleGunDuplicate(ply, data)
	local serial = cleanQuery(data.passid)
	local map = getSessionMap(ply)
	local sess = map.gun

	if not data.print then
		local reply = {
			type = "gun",
			searching = CurTime(),
			seardelay = SEARCH_DELAY,
		}

		local rec = DarkRP and DarkRP.GunLookup and DarkRP.GunLookup(serial)
		local owner = rec and rec.state == DarkRP.GUN_ACTIVE and DarkRP.findBYCharacterID and DarkRP.findBYCharacterID(rec.passid)

		if IsValid(owner) and owner:getDarkRPVar("character") ~= nil then
			local first, last = splitName(owner)
			local wep = DarkRP.Weapons and DarkRP.Weapons[rec.class]
			local wepName = (istable(wep) and wep.name) or tostring(rec.class or "Оружие")

			reply.userid = owner:UserID()
			reply.name = first
			reply.sname = last
			reply.passid = serial
			reply.gun = {name = wepName}

			map.gun = table.Copy(reply)
			map.gun.owner = owner
		else
			map.gun = nil
		end

		sendReply(ply, reply)
		return
	end

	if not istable(sess) or tostring(sess.passid) ~= serial or sess.printed then return end

	local owner = IsValid(sess.owner) and sess.owner or nil
	local rec = DarkRP and DarkRP.GunLookup and DarkRP.GunLookup(serial)

	if not IsValid(owner) and rec and rec.state == DarkRP.GUN_ACTIVE and DarkRP.findBYCharacterID then
		owner = DarkRP.findBYCharacterID(rec.passid)
	end

	if not IsValid(owner) or not rec or rec.state ~= DarkRP.GUN_ACTIVE then
		map.gun = nil
		sendReply(ply, {type = "gun", searching = CurTime(), seardelay = STEP_DELAY})
		return
	end

	local wepName = istable(sess.gun) and sess.gun.name or tostring(rec.class or "Оружие")
	local title = DOC_META.gun.name .. " (" .. serial .. ")"
	local item = buildDocItem(title, DOC_META.gun.url, owner, serial, wepName)
	local ok, jammed = deliverPrintedDoc(ply, item)
	if not ok then return end

	sess.printed = not jammed or nil
	sess.jammed = jammed or nil
	sess.searching = CurTime()
	sess.seardelay = SEARCH_DELAY

	local out = table.Copy(sess)
	if out.jammed then
		out.printed = true
	end
	out.owner = nil
	sendReply(ply, out)

	if not jammed then
		DarkRP.log("other", ply, owner, "распечатал дубликат лицензии на оружие #" .. serial .. " (" .. wepName .. ")")
	else
		DarkRP.log("other", ply, owner, "принтер зажевал бумагу при печати дубликата #" .. serial)
	end
end

Slawer.Mayor:NetReceive("LicenseProcess", function(ply, data)
	if Slawer.Mayor.CFG.DisabledModules["licenses"] or not istable(data) then return end

	if not Slawer.Mayor:MayorAtComputer(ply) then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	local tp = tostring(data.type or "")

	if tp == "business" or tp == "carry" or tp == "law" then
		handleCitizenLicense(ply, tp, data)
	elseif tp == "gun" then
		handleGunDuplicate(ply, data)
	end
end)

hook.Add("PlayerDisconnected", "Slawer.Mayor.LicenseCleanup", function(ply)
	if IsValid(ply) and ply:SteamID() then
		Slawer.Mayor.LicenseSessions[ply:SteamID()] = nil
	end
end)

-- Выдача «Разрешения на ношение» секретарём ратуши по квесту license_gun в отсутствие администратора
hook.Add("InitPostEntity", "Slawer.Mayor.QuestGunLicense", function()
	if not MCS or not istable(MCS.AddonList) or not istable(MCS.AddonList["licensgun"]) then return end

	MCS.AddonList["licensgun"]["function_sv"] = function(ply)
		if not IsValid(ply) or not MQS or not MQS.HasQuest then return end

		local q = MQS.HasQuest(ply)
		if not q or q.quest ~= "license_gun" then return end

		local item = buildDocItem(DOC_META.carry.name, DOC_META.carry.url, ply, "", "")

		if istable(item) and isfunction(ply.AddItem) then
			ply:AddItem(INV_JUNK, item)
			ply:SetDarkRPVar("HasGunlicense", "Оружие")
		end
	end
end)
