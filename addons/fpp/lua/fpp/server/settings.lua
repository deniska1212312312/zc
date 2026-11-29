--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	FPP: настройки, списки и база данных (серверная часть)

	Клиент автора (fpp/client/menu.lua) ждёт от сервера:
	- net FPP_Settings: все значения FPP.Settings (ReadDouble) в порядке
	  FPP.ForAllSettings; FPP_Settings_Update: номер вида (UInt 8), номер
	  настройки внутри вида (UInt 8) и значение (Double), оба номера с 1;
	- umsg FPP_blockedlist (тип, класс) на каждую строку списка блокировки;
	- net FPP_BlockedModels: модели через "\0", сжатые util.Compress;
	- net FPP_RestrictedToolList: инструмент, доступ (UInt 2), команды (UInt 10);
	- net FPP_Groups и FPP_GroupMembers: таблицы групп и участников.

	Хранение - в базе DarkRP (MySQLite), свои таблицы fpp_*. Данные грузятся
	после DatabaseInitialized; пока они не загружены, работают значения
	по умолчанию, а изменения из меню не принимаются.

	Менять настройки и списки может только привилегия CAMI FPP_Settings
	(серверная консоль - всегда). Списки и группы тоже отдаются только ей:
	меню автора у остальных всё равно закрыто.
---------------------------------------------------------------------------]]
FPP = FPP or {}

util.AddNetworkString("FPP_Settings")
util.AddNetworkString("FPP_Settings_Update")
util.AddNetworkString("FPP_TouchabilityData")
util.AddNetworkString("FPP_BlockedModels")
util.AddNetworkString("FPP_RestrictedToolList")
util.AddNetworkString("FPP_Groups")
util.AddNetworkString("FPP_GroupMembers")

-- списки блокировки: тип из меню автора ("Physgun1") в нижнем регистре
FPP.BlockTypes = {
	physgun1 = true,
	gravgun1 = true,
	toolgun1 = true,
	spawning1 = true,
	playeruse1 = true,
	entitydamage1 = true,
}

-- список блокировки -> вид настроек, от которого зависят права касания
local BLOCK_TOUCH = {
	physgun1 = true,
	gravgun1 = true,
	toolgun1 = true,
	playeruse1 = true,
	entitydamage1 = true,
}

-- виды настроек, от которых зависят права касания (пересчёт после изменения)
local TOUCH_KINDS = {
	FPP_PHYSGUN1 = true,
	FPP_GRAVGUN1 = true,
	FPP_TOOLGUN1 = true,
	FPP_PLAYERUSE1 = true,
	FPP_ENTITYDAMAGE1 = true,
}

-- числовые настройки и их верхняя граница; остальные - флажки 0/1
local NUMERIC = {
	FPP_GLOBALSETTINGS1 = {
		cleanupdisconnectedtime = 86400,
	},
	FPP_ANTISPAM1 = {
		bigpropsize = 20,
		bigpropwait = 3600,
		smallpropdowngradecount = 1000,
		smallpropghostlimit = 1000,
		smallpropdenylimit = 1000,
		duplicatorlimit = 1000,
	},
}

local MAX_CLASS = 100
local MAX_TOOL = 64
local MAX_GROUP = 64
local MAX_MODEL = 190
local VIEW_DELAY = 0.5

local function emptyBlocked()
	local t = {}

	for kind in pairs(FPP.BlockTypes) do
		t[kind] = {}
	end

	return t
end

FPP.Blocked = FPP.Blocked or emptyBlocked()

for kind in pairs(FPP.BlockTypes) do
	FPP.Blocked[kind] = FPP.Blocked[kind] or {}
end

FPP.BlockedModels = FPP.BlockedModels or {}
FPP.RemovedDefaultModels = FPP.RemovedDefaultModels or {}
FPP.RestrictedTools = FPP.RestrictedTools or {}
FPP.RestrictedToolsPlayers = FPP.RestrictedToolsPlayers or {}
FPP.Groups = FPP.Groups or {}
FPP.Groups.default = FPP.Groups.default or {allowdefault = true, tools = {}}
FPP.GroupMembers = FPP.GroupMembers or {}
FPP.DataLoaded = FPP.DataLoaded or false
FPP.LoadGeneration = FPP.LoadGeneration or 0

local function dbError(err, query)
	MsgC(Color(255, 90, 0), "[FPP] SQL: " .. tostring(err) .. "\n    " .. tostring(query) .. "\n")
	return true
end

local function SQLStr(value)
	return MySQLite.SQLStr(tostring(value))
end

local function query(text)
	if not MySQLite then return end

	MySQLite.query(text, nil, dbError)
end

--[[---------------------------------------------------------------------------
	Права и журнал
---------------------------------------------------------------------------]]
-- серверная консоль может всё; ответ CAMI (sAdmin) приходит сразу
function FPP.HasPrivilege(ply, priv)
	if not IsValid(ply) then return true end

	local allowed = false

	CAMI.PlayerHasAccess(ply, priv, function(result)
		allowed = result and true or false
	end)

	return allowed
end

function FPP.AdminLog(ply, text, target)
	text = "FPP: " .. text

	if DarkRP and DarkRP.log then
		DarkRP.log("admin", IsValid(ply) and ply or nil, IsValid(target) and target or nil, text)
		return
	end

	MsgN("[FPP] " .. (IsValid(ply) and ply:Nick() .. ": " or "") .. text)
end

local function canEdit(ply)
	return FPP.DataLoaded and FPP.HasPrivilege(ply, "FPP_Settings")
end

-- просмотр списков: привилегия и не чаще раза в VIEW_DELAY по каждому ключу
local function canView(ply, key)
	if not IsValid(ply) or not FPP.HasPrivilege(ply, "FPP_Settings") then return false end

	ply.FPP_ViewDelay = ply.FPP_ViewDelay or {}

	local now = CurTime()
	if (ply.FPP_ViewDelay[key] or 0) > now then return false end

	ply.FPP_ViewDelay[key] = now + VIEW_DELAY

	return true
end

--[[---------------------------------------------------------------------------
	Проверка строк из консольных команд
---------------------------------------------------------------------------]]
local function cleanName(value, maxLen)
	if not isstring(value) then return nil end

	value = string.lower(string.Trim(value))
	if value == "" or #value > maxLen or not string.match(value, "^[%w_%-%.]+$") then return nil end

	return value
end

function FPP.CleanClass(value)
	return cleanName(value, MAX_CLASS)
end

function FPP.CleanTool(value)
	return cleanName(value, MAX_TOOL)
end

function FPP.CleanGroup(value)
	if not isstring(value) then return nil end

	value = string.Trim(value)
	if value == "" or #value > MAX_GROUP or string.find(value, "%c") then return nil end

	return value
end

function FPP.CleanSteamID(value)
	if not isstring(value) then return nil end

	value = string.upper(string.Trim(value))
	if not string.match(value, "^STEAM_[0-5]:[01]:%d+$") then return nil end

	return value
end

-- модель как ключ списка: нижний регистр, прямые косые черты
function FPP.NormalizeModel(model)
	if not isstring(model) then return nil end

	model = string.lower(string.Trim(model))
	model = string.gsub(model, "\\", "/")
	model = string.gsub(model, "/+", "/")

	if model == "" or #model > MAX_MODEL or string.sub(model, 1, 1) == "*" then return nil end
	if not string.match(model, "^[%w_%-%./]+%.mdl$") then return nil end

	return model
end

function FPP.IsBlockedModel(model)
	local settings = FPP.Settings.FPP_BLOCKMODELSETTINGS1
	if (settings.toggle or 0) == 0 then return false end

	local whitelist = (settings.iswhitelist or 0) ~= 0
	local key = FPP.NormalizeModel(model)

	-- модель с необычным путём в список не добавить: при белом списке она запрещена
	if not key then
		return whitelist and isstring(model) and string.Trim(model) ~= ""
	end

	local listed = FPP.BlockedModels[key] == true

	if whitelist then return not listed end

	return listed
end

--[[---------------------------------------------------------------------------
	Настройки
---------------------------------------------------------------------------]]
-- допустимое значение настройки или nil (неизвестный вид, настройка, не число)
function FPP.NormalizeSetting(kind, setting, value)
	local sets = isstring(kind) and FPP.Settings[kind]
	if not istable(sets) or not isstring(setting) or sets[setting] == nil then return nil end

	value = tonumber(value)
	if not value or value ~= value or value == math.huge or value == -math.huge then return nil end

	local max = NUMERIC[kind] and NUMERIC[kind][setting]
	if max then return math.Clamp(value, 0, max) end

	return value ~= 0 and 1 or 0
end

-- номера вида и настройки так же, как их считает клиент автора (с 1)
local function settingIndex(kind, setting)
	local k = 0

	for kindName, sets in SortedPairs(FPP.Settings) do
		k = k + 1

		if kindName == kind then
			local s = 0

			for settingName in SortedPairs(sets) do
				s = s + 1
				if settingName == setting then return k, s end
			end

			return nil
		end
	end
end

function FPP.ReadyPlayers()
	local list = {}

	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and ply.FPP_Ready then list[#list + 1] = ply end
	end

	return list
end

function FPP.SendSettings(targets)
	if targets == nil then targets = FPP.ReadyPlayers() end
	if istable(targets) and #targets == 0 then return end

	net.Start("FPP_Settings")
		FPP.ForAllSettings(function(_, _, value)
			net.WriteDouble(tonumber(value) or 0)
		end)
	net.Send(targets)
end

function FPP.SetSetting(kind, setting, value)
	value = FPP.NormalizeSetting(kind, setting, value)
	if value == nil then return false end

	FPP.Settings[kind][setting] = value

	query("REPLACE INTO fpp_settings VALUES(" .. SQLStr(kind) .. ", " .. SQLStr(setting) .. ", " .. tostring(value) .. ")")

	local k, s = settingIndex(kind, setting)
	local targets = FPP.ReadyPlayers()

	if k and #targets > 0 then
		net.Start("FPP_Settings_Update")
			net.WriteUInt(k, 8)
			net.WriteUInt(s, 8)
			net.WriteDouble(value)
		net.Send(targets)
	end

	if TOUCH_KINDS[kind] and FPP.recalculateCanTouch then
		FPP.recalculateCanTouch(targets)
	end

	return true
end

-- права на предметы этого класса пересчитываются после изменения списка
local function recalcClass(class)
	if not FPP.recalculateCanTouch then return end

	FPP.recalculateCanTouch(FPP.ReadyPlayers(), ents.FindByClass(class))
end

--[[---------------------------------------------------------------------------
	Загрузка из базы
	Запросы идут по очереди (MySQL отвечает не сразу), ошибка одного запроса
	не останавливает остальные. Новые данные собираются отдельно и заменяют
	старые только в конце, поэтому до конца загрузки работают прежние.
---------------------------------------------------------------------------]]
local CREATE = {
	[[CREATE TABLE IF NOT EXISTS fpp_settings(
		kind VARCHAR(40) NOT NULL,
		setting VARCHAR(40) NOT NULL,
		value DOUBLE NOT NULL,
		PRIMARY KEY(kind, setting)
	)]],
	[[CREATE TABLE IF NOT EXISTS fpp_blocked(
		blocktype VARCHAR(20) NOT NULL,
		entclass VARCHAR(100) NOT NULL,
		PRIMARY KEY(blocktype, entclass)
	)]],
	[[CREATE TABLE IF NOT EXISTS fpp_blockedmodels(
		model VARCHAR(190) NOT NULL PRIMARY KEY,
		blocked INTEGER NOT NULL
	)]],
	[[CREATE TABLE IF NOT EXISTS fpp_toolrestrict(
		tool VARCHAR(64) NOT NULL PRIMARY KEY,
		admin INTEGER NOT NULL,
		teams TEXT NOT NULL
	)]],
	[[CREATE TABLE IF NOT EXISTS fpp_toolplayers(
		tool VARCHAR(64) NOT NULL,
		steamid VARCHAR(32) NOT NULL,
		allowed INTEGER NOT NULL,
		PRIMARY KEY(tool, steamid)
	)]],
	[[CREATE TABLE IF NOT EXISTS fpp_groups(
		name VARCHAR(64) NOT NULL PRIMARY KEY,
		allowdefault INTEGER NOT NULL
	)]],
	[[CREATE TABLE IF NOT EXISTS fpp_grouptools(
		groupname VARCHAR(64) NOT NULL,
		tool VARCHAR(64) NOT NULL,
		PRIMARY KEY(groupname, tool)
	)]],
	[[CREATE TABLE IF NOT EXISTS fpp_groupmembers(
		steamid VARCHAR(32) NOT NULL PRIMARY KEY,
		groupname VARCHAR(64) NOT NULL
	)]],
}

-- команды профессий хранятся по command, чтобы порядок работ не сбивал список;
-- служебные команды (0, 1001, 1002) и работы без command - как "#номер"
local function teamKey(idx)
	local job = DarkRP and DarkRP.Teams and DarkRP.Teams[idx]

	if istable(job) and isstring(job.command) and job.command ~= "" then
		return job.command
	end

	return "#" .. idx
end

local function teamFromKey(key)
	local idx = string.match(key, "^#(%d+)$")
	if idx then return tonumber(idx) end

	for k, job in pairs(DarkRP and DarkRP.Teams or {}) do
		if istable(job) and job.command == key then return k end
	end
end

local function packTeams(list)
	local keys = {}

	for _, idx in ipairs(list or {}) do
		keys[#keys + 1] = teamKey(idx)
	end

	return table.concat(keys, ",")
end

local function unpackTeams(text)
	local list, seen = {}, {}

	for key in string.gmatch(tostring(text or ""), "[^,]+") do
		local idx = teamFromKey(key)

		if idx and idx >= 0 and idx < 1024 and not seen[idx] then
			seen[idx] = true
			list[#list + 1] = idx
		end
	end

	return list
end

local function runSteps(steps, generation, done)
	local i = 0

	local function nextStep()
		if generation ~= FPP.LoadGeneration then return end

		i = i + 1
		local step = steps[i]

		if not step then
			done()
			return
		end

		MySQLite.query(step[1], function(rows)
			if step[2] then
				local ok, err = pcall(step[2], istable(rows) and rows or {})
				if not ok then dbError(err, step[1]) end
			end

			nextStep()
		end, function(err, q)
			dbError(err, q)
			nextStep()
			return true
		end)
	end

	nextStep()
end

function FPP.LoadData()
	if not MySQLite then return end

	FPP.LoadGeneration = FPP.LoadGeneration + 1
	local generation = FPP.LoadGeneration

	local settings = {}
	local blocked = emptyBlocked()
	local models, removedDefaults = {}, {}
	local modelRows = {}
	local tools, toolPlayers = {}, {}
	local groups = {default = {allowdefault = true, tools = {}}}
	local members = {}

	local steps = {}

	for _, text in ipairs(CREATE) do
		steps[#steps + 1] = {text}
	end

	steps[#steps + 1] = {"SELECT * FROM fpp_settings", function(rows)
		for _, row in ipairs(rows) do
			local value = FPP.NormalizeSetting(row.kind, row.setting, row.value)

			if value ~= nil then
				settings[#settings + 1] = {row.kind, row.setting, value}
			end
		end
	end}

	steps[#steps + 1] = {"SELECT * FROM fpp_blocked", function(rows)
		for _, row in ipairs(rows) do
			local kind = isstring(row.blocktype) and string.lower(row.blocktype)
			local class = FPP.CleanClass(row.entclass)

			if kind and blocked[kind] and class then blocked[kind][class] = true end
		end
	end}

	steps[#steps + 1] = {"SELECT * FROM fpp_blockedmodels", function(rows)
		for _, row in ipairs(rows) do
			local model = FPP.NormalizeModel(row.model)

			if model then
				modelRows[model] = true

				if tonumber(row.blocked) == 1 then
					models[model] = true
				elseif FPP.DefaultBlockedModels[model] then
					removedDefaults[model] = true
				end
			end
		end
	end}

	steps[#steps + 1] = {"SELECT * FROM fpp_toolrestrict", function(rows)
		for _, row in ipairs(rows) do
			local tool = FPP.CleanTool(row.tool)

			if tool then
				tools[tool] = {
					admin = math.Clamp(math.floor(tonumber(row.admin) or 0), 0, 2),
					team = unpackTeams(row.teams),
				}
			end
		end
	end}

	steps[#steps + 1] = {"SELECT * FROM fpp_toolplayers", function(rows)
		for _, row in ipairs(rows) do
			local tool = FPP.CleanTool(row.tool)
			local sid = FPP.CleanSteamID(row.steamid)

			if tool and sid then
				toolPlayers[tool] = toolPlayers[tool] or {}
				toolPlayers[tool][sid] = tonumber(row.allowed) == 1
			end
		end
	end}

	steps[#steps + 1] = {"SELECT * FROM fpp_groups", function(rows)
		for _, row in ipairs(rows) do
			local name = FPP.CleanGroup(row.name)

			if name then
				groups[name] = {allowdefault = tonumber(row.allowdefault) == 1, tools = {}}
			end
		end
	end}

	steps[#steps + 1] = {"SELECT * FROM fpp_grouptools", function(rows)
		for _, row in ipairs(rows) do
			local group = groups[FPP.CleanGroup(row.groupname) or ""]
			local tool = FPP.CleanTool(row.tool)

			if group and tool and not table.HasValue(group.tools, tool) then
				group.tools[#group.tools + 1] = tool
			end
		end
	end}

	steps[#steps + 1] = {"SELECT * FROM fpp_groupmembers", function(rows)
		for _, row in ipairs(rows) do
			local sid = FPP.CleanSteamID(row.steamid)
			local name = FPP.CleanGroup(row.groupname)

			if sid and name and groups[name] then members[sid] = name end
		end
	end}

	runSteps(steps, generation, function()
		-- модели по умолчанию, которых в базе ещё не было
		for model in pairs(FPP.DefaultBlockedModels) do
			local key = FPP.NormalizeModel(model)

			if key and not modelRows[key] then
				models[key] = true
				query("REPLACE INTO fpp_blockedmodels VALUES(" .. SQLStr(key) .. ", 1)")
			end
		end

		for _, row in ipairs(settings) do
			FPP.Settings[row[1]][row[2]] = row[3]
		end

		FPP.Blocked = blocked
		FPP.BlockedModels = models
		FPP.RemovedDefaultModels = removedDefaults
		FPP.RestrictedTools = tools
		FPP.RestrictedToolsPlayers = toolPlayers
		FPP.Groups = groups
		FPP.GroupMembers = members
		FPP.DataLoaded = true

		MsgC(Color(120, 230, 120), "[FPP] Данные загружены (" .. (MySQLite.isMySQL() and "MySQL" or "SQLite") .. ")\n")

		local ready = FPP.ReadyPlayers()

		if #ready > 0 then
			FPP.SendSettings(ready)
			if FPP.recalculateCanTouch then FPP.recalculateCanTouch(ready) end
		end
	end)
end

-- MySQLite и база - из гейммода DarkRP; при перезагрузке Lua база уже готова
function FPP.Init()
	if MySQLite and DarkRP and DarkRP.DBReady then
		FPP.LoadData()
	end
end

hook.Add("DatabaseInitialized", "FPP.LoadData", function()
	FPP.LoadData()
end)

--[[---------------------------------------------------------------------------
	Команды меню: настройки
---------------------------------------------------------------------------]]
concommand.Add("FPP_Setting", function(ply, _, args)
	if not canEdit(ply) then return end

	local kind, setting = args[1], args[2]
	if not FPP.SetSetting(kind, setting, args[3]) then return end

	FPP.AdminLog(ply, "настройка " .. kind .. "." .. setting .. " = " .. tostring(FPP.Settings[kind][setting]))
end)

--[[---------------------------------------------------------------------------
	Списки блокировки классов
---------------------------------------------------------------------------]]
local function blockType(value)
	value = isstring(value) and string.lower(value) or nil
	if value and FPP.BlockTypes[value] then return value end
end

concommand.Add("FPP_sendblocked", function(ply, _, args)
	local kind = blockType(args[1])
	if not kind or not canView(ply, "blocked_" .. kind) then return end

	for class in SortedPairs(FPP.Blocked[kind]) do
		umsg.Start("FPP_blockedlist", ply)
			umsg.String(kind)
			umsg.String(class)
		umsg.End()
	end
end)

concommand.Add("FPP_AddBlocked", function(ply, _, args)
	if not canEdit(ply) then return end

	local kind, class = blockType(args[1]), FPP.CleanClass(args[2])
	if not kind or not class or FPP.Blocked[kind][class] then return end

	FPP.Blocked[kind][class] = true
	query("REPLACE INTO fpp_blocked VALUES(" .. SQLStr(kind) .. ", " .. SQLStr(class) .. ")")

	if BLOCK_TOUCH[kind] then recalcClass(class) end

	FPP.AdminLog(ply, "список " .. kind .. " + " .. class)
end)

concommand.Add("FPP_RemoveBlocked", function(ply, _, args)
	if not canEdit(ply) then return end

	local kind, class = blockType(args[1]), FPP.CleanClass(args[2])
	if not kind or not class or not FPP.Blocked[kind][class] then return end

	FPP.Blocked[kind][class] = nil
	query("DELETE FROM fpp_blocked WHERE blocktype = " .. SQLStr(kind) .. " AND entclass = " .. SQLStr(class))

	if BLOCK_TOUCH[kind] then recalcClass(class) end

	FPP.AdminLog(ply, "список " .. kind .. " - " .. class)
end)

--[[---------------------------------------------------------------------------
	Список моделей
	Номер предмета от клиента - только подсказка: модель берётся у самого
	предмета на сервере, если он есть.
---------------------------------------------------------------------------]]
concommand.Add("FPP_AddBlockedModel", function(ply, _, args)
	if not canEdit(ply) then return end

	local model = args[1]
	local ent = Entity(math.floor(tonumber(args[2]) or -1))

	if IsValid(ent) and isstring(ent:GetModel()) then
		model = ent:GetModel()
	end

	model = FPP.NormalizeModel(model)
	if not model or FPP.BlockedModels[model] then return end

	FPP.BlockedModels[model] = true
	FPP.RemovedDefaultModels[model] = nil
	query("REPLACE INTO fpp_blockedmodels VALUES(" .. SQLStr(model) .. ", 1)")

	FPP.AdminLog(ply, "модель + " .. model)
end)

concommand.Add("FPP_RemoveBlockedModel", function(ply, _, args)
	if not canEdit(ply) then return end

	local model = FPP.NormalizeModel(args[1])
	if not model or not FPP.BlockedModels[model] then return end

	FPP.BlockedModels[model] = nil

	-- убранная модель по умолчанию помечается, чтобы не вернуться после рестарта
	if FPP.DefaultBlockedModels[model] then
		FPP.RemovedDefaultModels[model] = true
		query("REPLACE INTO fpp_blockedmodels VALUES(" .. SQLStr(model) .. ", 0)")
	else
		query("DELETE FROM fpp_blockedmodels WHERE model = " .. SQLStr(model))
	end

	FPP.AdminLog(ply, "модель - " .. model)
end)

-- клиент добавляет значки из каждого сообщения, поэтому список идёт частями
local MODELS_PER_MESSAGE = 300

concommand.Add("FPP_sendblockedmodels", function(ply)
	if not canView(ply, "models") then return end

	local list = {}

	for model in SortedPairs(FPP.BlockedModels) do
		list[#list + 1] = model
	end

	for first = 1, #list, MODELS_PER_MESSAGE do
		local data = util.Compress(table.concat(list, "\0", first, math.min(first + MODELS_PER_MESSAGE - 1, #list)))

		if data then
			net.Start("FPP_BlockedModels")
				net.WriteData(data, #data)
			net.Send(ply)
		end
	end
end)

--[[---------------------------------------------------------------------------
	Ограничение инструментов
	admin: 0 - всем, 1 - только админам, 2 - только суперадминам (FPP.CheckTool
	автора обе отметки проверяет через IsSuperAdmin); team - номера команд.
---------------------------------------------------------------------------]]
local function saveTool(tool)
	local data = FPP.RestrictedTools[tool]

	if not data or ((data.admin or 0) == 0 and #(data.team or {}) == 0) then
		FPP.RestrictedTools[tool] = nil
		query("DELETE FROM fpp_toolrestrict WHERE tool = " .. SQLStr(tool))
		return
	end

	query("REPLACE INTO fpp_toolrestrict VALUES(" .. SQLStr(tool) .. ", " .. math.floor(data.admin or 0) .. ", " .. SQLStr(packTeams(data.team)) .. ")")
end

concommand.Add("FPP_SendRestrictTool", function(ply, _, args)
	local tool = FPP.CleanTool(args[1])
	if not tool or not canView(ply, "tool_" .. tool) then return end

	local data = FPP.RestrictedTools[tool] or {}
	local teams = {}

	for _, idx in ipairs(data.team or {}) do
		if idx >= 0 and idx < 1024 then teams[#teams + 1] = idx end
	end

	net.Start("FPP_RestrictedToolList")
		net.WriteString(tool)
		net.WriteUInt(math.Clamp(math.floor(tonumber(data.admin) or 0), 0, 2), 2)
		net.WriteUInt(#teams, 10)

		for _, idx in ipairs(teams) do
			net.WriteUInt(idx, 10)
		end
	net.Send(ply)
end)

concommand.Add("FPP_restricttool", function(ply, _, args)
	if not canEdit(ply) then return end

	local tool = FPP.CleanTool(args[1])
	if not tool then return end

	local what = isstring(args[2]) and string.lower(args[2]) or ""

	if what == "admin" then
		local value = tonumber(args[3])
		if value ~= 0 and value ~= 1 and value ~= 2 then return end

		FPP.RestrictedTools[tool] = FPP.RestrictedTools[tool] or {admin = 0, team = {}}
		FPP.RestrictedTools[tool].admin = value
		saveTool(tool)

		FPP.AdminLog(ply, "инструмент " .. tool .. ": доступ " .. value)
	elseif what == "team" then
		local idx, value = tonumber(args[3]), tonumber(args[4])
		if not idx or idx ~= math.floor(idx) or not team.Valid(idx) or (value ~= 0 and value ~= 1) then return end
		if idx < 0 or idx >= 1024 then return end

		FPP.RestrictedTools[tool] = FPP.RestrictedTools[tool] or {admin = 0, team = {}}

		local teams = FPP.RestrictedTools[tool].team
		local list = {}

		for _, v in ipairs(teams) do
			if v ~= idx then list[#list + 1] = v end
		end

		if value == 1 then list[#list + 1] = idx end

		FPP.RestrictedTools[tool].team = list
		saveTool(tool)

		FPP.AdminLog(ply, "инструмент " .. tool .. ": команда " .. team.GetName(idx) .. (value == 1 and " +" or " -"))
	end
end)

-- 0 - запретить, 1 - разрешить, 2 - как у всех
concommand.Add("FPP_restricttoolplayer", function(ply, _, args)
	if not canEdit(ply) then return end

	local tool = FPP.CleanTool(args[1])
	local target = Player(math.floor(tonumber(args[2]) or -1))
	local value = tonumber(args[3])

	if not tool or not IsValid(target) or (value ~= 0 and value ~= 1 and value ~= 2) then return end

	local sid = target:SteamID()

	if value == 2 then
		if FPP.RestrictedToolsPlayers[tool] then
			FPP.RestrictedToolsPlayers[tool][sid] = nil
			if next(FPP.RestrictedToolsPlayers[tool]) == nil then FPP.RestrictedToolsPlayers[tool] = nil end
		end

		query("DELETE FROM fpp_toolplayers WHERE tool = " .. SQLStr(tool) .. " AND steamid = " .. SQLStr(sid))
	else
		FPP.RestrictedToolsPlayers[tool] = FPP.RestrictedToolsPlayers[tool] or {}
		FPP.RestrictedToolsPlayers[tool][sid] = value == 1
		query("REPLACE INTO fpp_toolplayers VALUES(" .. SQLStr(tool) .. ", " .. SQLStr(sid) .. ", " .. value .. ")")
	end

	FPP.AdminLog(ply, "инструмент " .. tool .. ": " .. (value == 0 and "запрещён" or value == 1 and "разрешён" or "как у всех"), target)
end)

--[[---------------------------------------------------------------------------
	Группы инструментов
	allowdefault: true - можно всё, кроме инструментов группы; false - только
	инструменты группы. Группа default есть всегда и не удаляется.
---------------------------------------------------------------------------]]
concommand.Add("FPP_SendGroups", function(ply)
	if not canView(ply, "groups") then return end

	net.Start("FPP_Groups")
		net.WriteTable(FPP.Groups)
	net.Send(ply)
end)

concommand.Add("FPP_SendGroupMembers", function(ply)
	if not canView(ply, "members") then return end

	net.Start("FPP_GroupMembers")
		net.WriteTable(FPP.GroupMembers)
	net.Send(ply)
end)

concommand.Add("FPP_AddGroup", function(ply, _, args)
	if not canEdit(ply) then return end

	local name = FPP.CleanGroup(args[1])
	if not name or FPP.Groups[name] then return end

	FPP.Groups[name] = {allowdefault = true, tools = {}}
	query("REPLACE INTO fpp_groups VALUES(" .. SQLStr(name) .. ", 1)")

	FPP.AdminLog(ply, "группа + " .. name)
end)

concommand.Add("FPP_RemoveGroup", function(ply, _, args)
	if not canEdit(ply) then return end

	local name = FPP.CleanGroup(args[1])
	if not name or name == "default" or not FPP.Groups[name] then return end

	FPP.Groups[name] = nil

	for sid, group in pairs(FPP.GroupMembers) do
		if group == name then FPP.GroupMembers[sid] = nil end
	end

	query("DELETE FROM fpp_groups WHERE name = " .. SQLStr(name))
	query("DELETE FROM fpp_grouptools WHERE groupname = " .. SQLStr(name))
	query("DELETE FROM fpp_groupmembers WHERE groupname = " .. SQLStr(name))

	FPP.AdminLog(ply, "группа - " .. name)
end)

concommand.Add("FPP_ChangeGroupStatus", function(ply, _, args)
	if not canEdit(ply) then return end

	local name = FPP.CleanGroup(args[1])
	local value = tonumber(args[2])
	if not name or not FPP.Groups[name] or (value ~= 0 and value ~= 1) then return end

	FPP.Groups[name].allowdefault = value == 1
	query("REPLACE INTO fpp_groups VALUES(" .. SQLStr(name) .. ", " .. value .. ")")

	FPP.AdminLog(ply, "группа " .. name .. ": " .. (value == 1 and "всё, кроме списка" or "только список"))
end)

-- игрок задаётся номером (UserID) или SteamID
concommand.Add("FPP_SetPlayerGroup", function(ply, _, args)
	if not canEdit(ply) then return end

	local who = args[1]
	local name = FPP.CleanGroup(args[2])
	if not isstring(who) or not name or not FPP.Groups[name] then return end

	local target = tonumber(who) and Player(math.floor(tonumber(who))) or nil
	local sid = IsValid(target) and target:SteamID() or FPP.CleanSteamID(who)
	if not sid then return end

	FPP.GroupMembers[sid] = name
	query("REPLACE INTO fpp_groupmembers VALUES(" .. SQLStr(sid) .. ", " .. SQLStr(name) .. ")")

	FPP.AdminLog(ply, "группа " .. name .. " + " .. sid, target)
end)

concommand.Add("FPP_AddGroupTool", function(ply, _, args)
	if not canEdit(ply) then return end

	local name = FPP.CleanGroup(args[1])
	local tool = FPP.CleanTool(args[2])
	local group = name and FPP.Groups[name]
	if not group or not tool or table.HasValue(group.tools, tool) then return end

	group.tools[#group.tools + 1] = tool
	query("REPLACE INTO fpp_grouptools VALUES(" .. SQLStr(name) .. ", " .. SQLStr(tool) .. ")")

	FPP.AdminLog(ply, "группа " .. name .. ": инструмент + " .. tool)
end)

concommand.Add("FPP_RemoveGroupTool", function(ply, _, args)
	if not canEdit(ply) then return end

	local name = FPP.CleanGroup(args[1])
	local tool = FPP.CleanTool(args[2])
	local group = name and FPP.Groups[name]
	if not group or not tool or not table.HasValue(group.tools, tool) then return end

	table.RemoveByValue(group.tools, tool)
	query("DELETE FROM fpp_grouptools WHERE groupname = " .. SQLStr(name) .. " AND tool = " .. SQLStr(tool))

	FPP.AdminLog(ply, "группа " .. name .. ": инструмент - " .. tool)
end)
