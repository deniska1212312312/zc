--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Служебная почта ведомств NYPD и FDNY (Reports) - сервер
	Клиент: modules/reports/cl.lua, проверки доступа: modules/reports/sh.lua

	Reports.Get    - список рапортов, доступных сотруднику на смене
	Reports.Send   - отправка нового рапорта выбранному адресату ведомства
	Reports.Delete - удаление рапорта уполномоченным руководством ведомства

	Хранилище: таблица slawer_mayor_reports (до CFG.Reports.MaxStored записей).
---------------------------------------------------------------------------]]

Slawer.Mayor.Reports = Slawer.Mayor.Reports or {}
Slawer.Mayor.Reports.List = Slawer.Mayor.Reports.List or {}
Slawer.Mayor.Reports.NextID = Slawer.Mayor.Reports.NextID or 1

local function dbError(err, query)
	MsgC(Color(255, 90, 0), "[Slawer.Mayor Reports] SQL: " .. tostring(err) .. "\n    " .. tostring(query) .. "\n")
end

local function ulen(str)
	if utf8 and utf8.len then
		local n = utf8.len(str)
		if n then return n end
	end

	return #str
end

local function cleanSingleLine(val)
	if not isstring(val) then return "" end

	return string.Trim((string.gsub(val, "[\r\n\t%z]+", " ")))
end

local function cleanBody(val)
	if not isstring(val) then return "" end

	val = string.gsub(val, "\r\n", "\n")
	val = string.gsub(val, "\r", "\n")
	val = string.gsub(val, "%z", "")

	return string.Trim(val)
end

local function insertSqlReport(rec)
	if not MySQLite or not MySQLite.query or not Slawer.Mayor.Reports.DBReady then
		rec.unsaved = true
		return
	end

	rec.unsaved = nil

	MySQLite.query(string.format(
		"REPLACE INTO slawer_mayor_reports(id, dept, sender, sender_name, recipient, theme, title, body, stamp) VALUES(%d, %s, %s, %s, %s, %s, %s, %s, %d)",
		tonumber(rec.numid) or 1,
		MySQLite.SQLStr(rec.dept),
		MySQLite.SQLStr(rec.from),
		MySQLite.SQLStr(rec.fromname),
		MySQLite.SQLStr(rec.to),
		MySQLite.SQLStr(rec.theme),
		MySQLite.SQLStr(rec.title),
		MySQLite.SQLStr(rec.body),
		tonumber(rec.time) or os.time()
	), nil, dbError)
end

local function deleteSqlReport(numid)
	if not MySQLite or not MySQLite.query or not Slawer.Mayor.Reports.DBReady or not numid then return end

	MySQLite.query("DELETE FROM slawer_mayor_reports WHERE id = " .. math.floor(numid), nil, dbError)
end

local function trimMaxStored()
	local maxStored = math.max(tonumber(Slawer.Mayor.CFG.Reports.MaxStored) or 200, 1)
	local list = Slawer.Mayor.Reports.List

	if #list <= maxStored then return end

	table.sort(list, function(a, b)
		return (a.time or 0) > (b.time or 0)
	end)

	while #list > maxStored do
		local removed = table.remove(list)

		if removed and removed.numid then
			deleteSqlReport(removed.numid)
		end
	end
end

hook.Add("DatabaseInitialized", "Slawer.Mayor.Reports", function()
	if not MySQLite or not MySQLite.query then return end

	MySQLite.query([[CREATE TABLE IF NOT EXISTS slawer_mayor_reports(
		id INTEGER NOT NULL PRIMARY KEY,
		dept VARCHAR(16) NOT NULL,
		sender VARCHAR(32) NOT NULL,
		sender_name VARCHAR(64) NOT NULL,
		recipient VARCHAR(32) NOT NULL,
		theme VARCHAR(128) NOT NULL,
		title VARCHAR(128) NOT NULL,
		body TEXT NOT NULL,
		stamp INTEGER NOT NULL DEFAULT 0
	)]], function()
		MySQLite.query("SELECT id, dept, sender, sender_name, recipient, theme, title, body, stamp FROM slawer_mayor_reports ORDER BY id ASC", function(rows)
			local known = {}

			for _, r in ipairs(Slawer.Mayor.Reports.List) do
				if r.numid then known[r.numid] = true end
			end

			for _, row in ipairs(istable(rows) and rows or {}) do
				local nid = math.floor(tonumber(row.id) or 0)

				if nid > 0 and not known[nid] then
					Slawer.Mayor.Reports.List[#Slawer.Mayor.Reports.List + 1] = {
						numid = nid,
						id = tostring(nid),
						dept = tostring(row.dept or ""),
						from = tostring(row.sender or ""),
						fromname = tostring(row.sender_name or ""),
						to = tostring(row.recipient or ""),
						theme = tostring(row.theme or ""),
						title = tostring(row.title or ""),
						body = tostring(row.body or ""),
						time = math.floor(tonumber(row.stamp) or 0),
					}

					if nid >= Slawer.Mayor.Reports.NextID then
						Slawer.Mayor.Reports.NextID = nid + 1
					end
				end
			end

			Slawer.Mayor.Reports.DBReady = true

			for _, r in ipairs(Slawer.Mayor.Reports.List) do
				if r.unsaved then insertSqlReport(r) end
			end

			trimMaxStored()
		end, dbError)
	end, dbError)
end)

local function serializeForPlayer(ply)
	local out = {}

	for _, r in ipairs(Slawer.Mayor.Reports.List) do
		if Slawer.Mayor:CanReadReport(ply, r) then
			out[#out + 1] = {
				id = tostring(r.id),
				dept = r.dept,
				from = r.from,
				fromname = r.fromname,
				to = r.to,
				theme = r.theme,
				title = r.title,
				body = r.body,
				time = r.time,
			}
		end
	end

	return out
end

local function sendReportsTo(ply)
	Slawer.Mayor:NetStart("Reports.Get", serializeForPlayer(ply), ply)
end

local function validTheme(tblRec, theme)
	for _, t in ipairs(tblRec.themes or {}) do
		if t == theme then return true end
	end

	return false
end

Slawer.Mayor:NetReceive("Reports.Get", function(ply)
	if Slawer.Mayor.CFG.DisabledModules["reports"] then return end
	if not Slawer.Mayor:GovAtComputer(ply) or not Slawer.Mayor:CanAccessReports(ply) then return end

	sendReportsTo(ply)
end)

Slawer.Mayor:NetReceive("Reports.Send", function(ply, data)
	if Slawer.Mayor.CFG.DisabledModules["reports"] or not istable(data) then return end

	if not Slawer.Mayor:GovAtComputer(ply) then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	local strDept, tblDept = Slawer.Mayor:GetReportDept(ply)

	if not strDept or not tblDept then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
		return
	end

	local now = CurTime()
	local cd = math.max(tonumber(Slawer.Mayor.CFG.Reports.SendCooldown) or 10, 1)

	if ply.NextMayorReport and ply.NextMayorReport > now then
		DarkRP.notify(ply, 1, 4, string.format("Подождите %d сек. перед отправкой следующего рапорта!", math.ceil(ply.NextMayorReport - now)))
		return
	end

	local toKey = cleanSingleLine(data.to)
	local recipients = Slawer.Mayor:GetReportRecipients(strDept)
	local tblRec = recipients[toKey]

	if not istable(tblRec) then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("AnErrorHasOccured"))
		return
	end

	local theme = cleanSingleLine(data.theme)

	if not validTheme(tblRec, theme) then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("AnErrorHasOccured"))
		return
	end

	local maxTitle = tonumber(Slawer.Mayor.CFG.Reports.MaxTitleLength) or 80
	local maxBody = tonumber(Slawer.Mayor.CFG.Reports.MaxBodyLength) or 2000
	local title = theme

	if theme == Slawer.Mayor.CFG.Reports.FreeTheme then
		local custom = cleanSingleLine(data.custom)

		if custom == "" or ulen(custom) > maxTitle then
			DarkRP.notify(ply, 1, 4, "Некорректная тема рапорта!")
			return
		end

		title = custom
	end

	local body = cleanBody(data.body)

	if body == "" or ulen(body) > maxBody then
		DarkRP.notify(ply, 1, 4, "Некорректный текст рапорта!")
		return
	end

	ply.NextMayorReport = now + cd

	local numid = Slawer.Mayor.Reports.NextID
	Slawer.Mayor.Reports.NextID = numid + 1

	local senderName = isfunction(ply.FullName) and ply:FullName() or ply:Nick()

	local rec = {
		numid = numid,
		id = tostring(numid),
		dept = strDept,
		from = ply:SteamID() or "",
		fromname = senderName,
		to = toKey,
		theme = theme,
		title = title,
		body = body,
		time = os.time(),
	}

	Slawer.Mayor.Reports.List[#Slawer.Mayor.Reports.List + 1] = rec
	insertSqlReport(rec)
	trimMaxStored()

	DarkRP.notify(ply, 0, 4, "Рапорт отправлен!")
	sendReportsTo(ply)

	for _, v in ipairs(player.GetHumans()) do
		if v ~= ply and tblDept.check(v) and Slawer.Mayor:MatchesReportRecipient(v, toKey) then
			DarkRP.notify(v, 0, 5, string.format("Служебная почта (%s): новый рапорт «%s» от %s", tblDept.title or strDept, title, senderName))

			if Slawer.Mayor:GovAtComputer(v) then
				sendReportsTo(v)
			end
		end
	end

	DarkRP.log("police", ply, nil, string.format("отправил рапорт #%d (%s -> %s): %s", numid, strDept, toKey, title))
end)

Slawer.Mayor:NetReceive("Reports.Delete", function(ply, data)
	if Slawer.Mayor.CFG.DisabledModules["reports"] or not istable(data) then return end

	if not Slawer.Mayor:GovAtComputer(ply) then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	local targetId = tostring(data.id or "")
	if targetId == "" then return end

	local list = Slawer.Mayor.Reports.List
	local idx, found

	for i, r in ipairs(list) do
		if tostring(r.id) == targetId then
			idx, found = i, r
			break
		end
	end

	if not found then return end

	if not Slawer.Mayor:CanDeleteReport(ply, found) then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess"))
		return
	end

	table.remove(list, idx)
	deleteSqlReport(found.numid)

	DarkRP.notify(ply, 0, 4, "Рапорт удалён.")
	sendReportsTo(ply)

	DarkRP.log("police", ply, nil, string.format("удалил рапорт #%s («%s»)", tostring(found.id), tostring(found.title)))
end)
