--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
    sAdmin -> журнал DarkRP (data/darkrp_logs и консоль администрации):
    выполненные команды и боевое применение оружия (sAdmin.LogWeapon).
    Текст личных сообщений (pm, dm, asay) не пишется.
---------------------------------------------------------------------------]]
sAdmin = sAdmin or {}

local PRIVATE = {
    ["pm"] = true,
    ["dm"] = true,
    ["asay"] = true
}

function sAdmin.LogWeapon(attacker, victim, isKnockdown)
    if CLIENT then return end
    if not DarkRP or not DarkRP.log or not IsValid(attacker) or not attacker:IsPlayer() then return end

    local wep = isfunction(attacker.GetActiveWeapon) and attacker:GetActiveWeapon() or nil
    local cls = IsValid(wep) and wep:GetClass() or "unknown"
    local wid = (IsValid(wep) and isstring(wep.wepid) and wep.wepid ~= "") and (" {" .. wep.wepid .. "}") or ""
    local action = isKnockdown and "отправил в нокдаун оружием " or "применил оружие "
    local target = (IsValid(victim) and victim:IsPlayer()) and victim or nil

    DarkRP.log("damage", attacker, target, action .. "[" .. tostring(cls) .. "]" .. wid, nil, nil, attacker)
end

hook.Add("sA:RanCommand", "sA:DarkRPLog", function(ply, name, args, argsStr)
    if not DarkRP or not DarkRP.log then return end

    local text = (IsValid(ply) and "" or "КОНСОЛЬ ") .. "выполнил команду " .. tostring(name)

    if PRIVATE[name] then
        -- только адресат (игрок или номер обращения), без текста
        if name ~= "asay" and istable(args) and args[1] then
            text = text .. " [" .. tostring(args[1]) .. "]"
        end
    elseif isstring(argsStr) and argsStr ~= "" then
        text = text .. " [" .. argsStr .. "]"
    end

    DarkRP.log("admin", IsValid(ply) and ply or nil, nil, text)
end)
