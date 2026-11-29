--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Новости района (UpdateNews) - сервер
	Клиент: modules/news/cl.lua
---------------------------------------------------------------------------]]

local NEWS_COOLDOWN = 60
local MAX_NEWS_LEN = 400
local MAX_HISTORY = 20

local function cleanMessage(val)
	if not isstring(val) then return "" end

	val = string.gsub(val, "\r\n", "\n")
	val = string.gsub(val, "\r", "\n")
	val = string.gsub(val, "%z", "")

	return string.Trim(val)
end

local function ulen(str)
	if utf8 and utf8.len then
		local n = utf8.len(str)
		if n then return n end
	end

	return #str
end

Slawer.Mayor:NetReceive("UpdateNews", function(ply, data)
	if Slawer.Mayor.CFG.DisabledModules["news"] or not istable(data) then return end

	if not Slawer.Mayor:MayorAtComputer(ply) then
		if IsValid(ply) then DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("NoAccess")) end
		return
	end

	local now = CurTime()

	if ply.NextMayorNews and ply.NextMayorNews > now then
		DarkRP.notify(ply, 1, 4, string.format(Slawer.Mayor:L("WaitUntilNextNews"), math.ceil(ply.NextMayorNews - now)))
		return
	end

	local msg = cleanMessage(data.message)
	if msg == "" or ulen(msg) > MAX_NEWS_LEN then
		DarkRP.notify(ply, 1, 4, Slawer.Mayor:L("AnErrorHasOccured"))
		return
	end

	ply.NextMayorNews = now + NEWS_COOLDOWN

	SetGlobalString("Slawer.Mayor:News", msg)

	if DarkRP then
		DarkRP.News = DarkRP.News or {}

		table.insert(DarkRP.News, 1, {
			text = msg,
			author = isfunction(ply.FullName) and ply:FullName() or ply:Nick(),
			time = os.time(),
		})

		while #DarkRP.News > MAX_HISTORY do
			table.remove(DarkRP.News)
		end
	end

	DarkRP.notify(ply, 0, 4, Slawer.Mayor:L("NewsSuccessfullyChanged"))
	DarkRP.notifyAll(0, 6, "Новости района: " .. msg)

	DarkRP.log("other", ply, nil, "опубликовал новости района: " .. string.gsub(msg, "\n", " "))
end)
