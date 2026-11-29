--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

if not SERVER then return end

-- Отправка клиентских и общих файлов gtools / AdvDupe2 при входе на сервер
AddCSLuaFile("autorun/client/advdupe2_cl_init.lua")
AddCSLuaFile("autorun/client/smartsnap.lua")
AddCSLuaFile("advdupe2/file_browser.lua")
AddCSLuaFile("advdupe2/sh_codec.lua")
AddCSLuaFile("advdupe2/sh_codec_legacy.lua")
AddCSLuaFile("advdupe2/cl_file.lua")
AddCSLuaFile("advdupe2/cl_ghost.lua")

AdvDupe2 = AdvDupe2 or {}
AdvDupe2.Version = "1.1.0"
AdvDupe2.Revision = 51
AdvDupe2.DataFolder = "advdupe2"
AdvDupe2.FileRenameTryLimit = 256
AdvDupe2.duplicator = AdvDupe2.duplicator or {}
AdvDupe2.PastingQueue = AdvDupe2.PastingQueue or {}
AdvDupe2.AutoSaveList = AdvDupe2.AutoSaveList or {}

-- Серверные настройки лимитов дупликатора и спавнера конструкций
CreateConVar("AdvDupe2_MaxEntities", "300", {FCVAR_ARCHIVE, FCVAR_NOTIFY}, "Максимум предметов в одном дубликате для обычных игроков")
CreateConVar("AdvDupe2_MaxConstraints", "600", {FCVAR_ARCHIVE, FCVAR_NOTIFY}, "Максимум соединений в одном дубликате для обычных игроков")
CreateConVar("AdvDupe2_EntitiesPerTick", "5", {FCVAR_ARCHIVE}, "Количество создаваемых предметов за один шаг очереди вставки")
CreateConVar("AdvDupe2_PasteInterval", "0.03", {FCVAR_ARCHIVE}, "Интервал между шагами очереди вставки (в секундах)")
CreateConVar("AdvDupe2_MaxContraptionEntities", "100", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Максимум предметов в Contraption Spawner")
CreateConVar("AdvDupe2_MaxContraptionConstraints", "200", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Максимум соединений в Contraption Spawner")
CreateConVar("AdvDupe2_MinContraptionSpawnDelay", "0.2", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Минимальная задержка спавна Contraption Spawner")
CreateConVar("AdvDupe2_MinContraptionUndoDelay", "10", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Минимальная задержка автоудаления Contraption Spawner")
CreateConVar("AdvDupe2_MaxContraptionUndoDelay", "60", {FCVAR_ARCHIVE, FCVAR_REPLICATED}, "Максимальная задержка автоудаления Contraption Spawner")

-- Регистрация всех сетевых сообщений AdvDupe2
local netMessages = {
	"AdvDupe2Notify",
	"AdvDupe2_ReceiveFile",
	"AdvDupe2_SendGhosts",
	"AdvDupe2_AddGhost",
	"AdvDupe2_StartGhosting",
	"AdvDupe2_RemoveGhosts",
	"AdvDupe2_AddFile",
	"AdvDupe2_InitProgressBar",
	"AdvDupe2_UpdateProgressBar",
	"AdvDupe2_RemoveProgressBar",
	"AdvDupe2_DrawSelectBox",
	"AdvDupe2_RemoveSelectBox",
	"AdvDupe2_ResetOffsets",
	"AdvDupe2_ReportModel",
	"AdvDupe2_ReportClass",
	"AdvDupe2_ResetDupeInfo",
	"AdvDupe2_SetDupeInfo",
	"AdvDupe2_CanAutoSave"
}

for i = 1, #netMessages do
	util.AddNetworkString(netMessages[i])
end

function AdvDupe2.EnsurePlayerState(ply)
	if not IsValid(ply) then return nil end
	if not istable(ply.AdvDupe2) then
		ply.AdvDupe2 = {}
	end
	return ply.AdvDupe2
end

function AdvDupe2.Notify(ply, msg, typ, dur)
	if not IsValid(ply) then return end
	net.Start("AdvDupe2Notify")
	net.WriteString(tostring(msg or ""))
	net.WriteUInt(tonumber(typ) or (NOTIFY_GENERIC or 0), 8)
	net.WriteFloat(tonumber(dur) or 5)
	net.Send(ply)
end

hook.Add("PlayerInitialSpawn", "AdvDupe2.InitPlayer", function(ply)
	AdvDupe2.EnsurePlayerState(ply)
end)

hook.Add("PlayerSpawn", "AdvDupe2.EnsurePlayer", function(ply)
	AdvDupe2.EnsurePlayerState(ply)
end)

include("advdupe2/sh_codec.lua")
include("advdupe2/sv_clipboard.lua")
include("advdupe2/sv_file.lua")
