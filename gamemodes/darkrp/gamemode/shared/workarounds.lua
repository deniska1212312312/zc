--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	Ошибки DarkRP: текст + подсказки, stack - уровень вызова как у error()
---------------------------------------------------------------------------]]
local function errorText(err, hints)
	local msg = tostring(err)

	if istable(hints) and #hints > 0 then
		msg = msg .. "\n\t" .. table.concat(hints, "\n\t")
	end

	return msg
end

function DarkRP.errorNoHalt(err, stack, hints)
	ErrorNoHalt(errorText(err, hints) .. "\n")
end

function DarkRP.error(err, stack, hints)
	error(errorText(err, hints), (stack or 1) + 1)
end

function net.SendSingleMessage(name, ply)
	if CLIENT then
		net.Start(name)
		net.SendToServer()
	else
		if ply then
			net.Start(name)
			net.Send(ply)
		else
			net.Start(name)
			net.Broadcast()
		end
	end
end

function AddAngles(Ang1, Ang2)
	local Ang1Copy = Ang1
	Ang1Copy:RotateAroundAxis(Ang1Copy:Forward(), Ang2.p)
	Ang1Copy:RotateAroundAxis(Ang1Copy:Up(), Ang2.y)
	Ang1Copy:RotateAroundAxis(Ang1Copy:Right(), Ang2.r)

	return Ang1Copy
end

function VectorOffset(pos, offset, ang)
	local newpos = Vector()
	newpos:Set(pos + ang:Forward() * offset.x + ang:Right() * offset.y + ang:Up() * offset.z)

	return newpos
end

function DarkRP.DeathTime()
	local dt = GAMEMODE.Config.respawntime
	local med = #team.GetPlayers(TEAM_REF)

	if med > 0 then
		dt = dt + 30 * math.min(med, 3)
	end

	return math.max(dt, 0)
end

function DarkRP.HasGunlicense(ply)
	if not ply.inv or not ply.inv.junk then return false end

	for _,item in pairs(ply.inv.junk) do
		if not item or not item.docid then continue end
		if not item.name or (item.name ~= "Разрешение на скрытое ношение" and item.name ~= "Разрешение на ношение") then continue end
		if item.docid.id and item.docid.id == DarkRP.PassId(ply) then return true end
	end

	return string.find(ply:getDarkRPVar("HasGunlicense") or "", "Оружие")
end

function DarkRP.HasBnslicense(ply)
	if not ply.inv or not ply.inv.junk then return false end

	for _,item in pairs(ply.inv.junk) do
		if not item or not item.docid then continue end
		if not item.name or item.name ~= "Лицензия на бизнес" then continue end
		if item.docid.id and item.docid.id == DarkRP.PassId(ply) then return true end
	end

	return false
end

local keys_class = {
	["keys"] = true,
	["event_real"] = true,
	["mlw_briefcase"] = true,
	["mlw_briefcase_ex"] = true,
}

function DarkRP.IsHoldingKeys(ply)
	if not IsValid(ply) then return false end
	local wp = ply:GetActiveWeapon()
	if not IsValid(wp) then return true end
	if IsValid(wp) and keys_class[wp:GetClass()] then return true end

	return false
end

function DarkRP.IsHolding(ply, gun)
	if not IsValid(ply) then return false end
	local wp = ply:GetActiveWeapon()
	if IsValid(wp) and wp:GetClass() == gun then return true end

	return false
end

function DarkRP.IsOutside(pos)
	local trace = {}
	trace.start = pos
	trace.endpos = trace.start + Vector(0, 0, 99999)
	trace.mask = MASK_SOLID_BRUSHONLY
	local tr = util.TraceLine(trace)
	if (tr.StartSolid) then return false end
	if (tr.HitSky or tr.HitNoDraw) then return true end

	return false
end

function DarkRP.IsOutsideEnt(ent)
	local mins = ent:LocalToWorld(ent:OBBMins())
	local maxs = ent:LocalToWorld(ent:OBBMaxs())
	local startpos = ent:GetPos()
	local rays = {}

	local trace = {}
	trace.mask = MASK_SOLID_BRUSHONLY
	trace.start = startpos
	trace.endpos = trace.start + Vector(0, 0, 99999)
	table.insert(rays, util.TraceLine(trace))

	trace.start = mins + Vector(0,0,5)
	trace.endpos = trace.start + Vector(0, 0, 99999)
	table.insert(rays, util.TraceLine(trace))

	trace.start = maxs
	trace.endpos = trace.start + Vector(0, 0, 99999)
	table.insert(rays, util.TraceLine(trace))

	for _, tr in ipairs(rays) do
		if (tr.StartSolid) then continue end
		if (tr.HitSky or tr.HitNoDraw) then return true end
	end

	return false
end

function DarkRP.IsInRoom(listener, talker)
	local tracedata = {}
	tracedata.start = talker.GetShootPos and talker:GetShootPos() or talker:GetPos()
	tracedata.endpos = listener:GetShootPos()
	local trace = util.TraceLine(tracedata)

	return not trace.HitWorld
end

function DarkRP.InRange(ent1, ent2, range)
	return ent1:GetPos():DistToSqr(ent2:GetPos()) <= range ^ 2
end

function DarkRP.InRangeVector(v1, v2, range)
	return v1:DistToSqr(v2) <= range ^ 2
end

function DarkRP.InsidePDs(ply)
	for _, pos in pairs(GAMEMODE.Config.PDs) do
		if DarkRP.InRangeVector(pos[1], ply:GetPos(), pos[2]) then return true end
	end

	return false
end

function DarkRP.InsideArmory(ply)
	for _, pos in pairs(GAMEMODE.Config.PoliceArmory) do
		if DarkRP.InRangeVector(pos[1], ply:GetPos(), pos[2]) then return true end
	end

	return false
end

local entity = FindMetaTable("Entity")
local EmitSound = entity.EmitSound

function entity:EmitSound(sound, ...)
	if string.find(sound, "??", 0, true) then return end

	return EmitSound(self, sound, ...)
end

function DarkRP.getAvailableVehicles()
	local vehicles = list.Get("Vehicles")

	for k, v in pairs(list.Get("SCarsList") or {}) do
		vehicles[v.PrintName] = {
			Name = v.PrintName,
			Class = v.ClassName,
			Model = v.CarModel
		}
	end

	return vehicles
end

function DarkRP.toInt(value)
	value = tonumber(value)

	return value and math.floor(value)
end

function DarkRP.DeCasteljauBezier(p1, c1, c2, p2, t)
	local a = LerpVector(p1, c1, t)
	local b = LerpVector(c1, c2, t)
	local c = LerpVector(c2, p2, t)
	p1 = LerpVector(a, b, t)
	p2 = LerpVector(b, c, t)

	return LerpVector(p1, p2, t)
end

-- Bernstein
function DarkRP.BernsteinBezier(p1, c1, c2, p2, t)
	return p1 * (-t ^ 3 + 3 * t ^ 2 - 3 * t + 1) + c1 * (3 * t ^ 3 - 6 * t ^ 2 + 3 * t) + c2 * (-3 * t ^ 3 + 3 * t ^ 2) + p2 * t ^ 3
end

-- Polynomial Coefficients
function DarkRP.PolynomialBezier(p1, c1, c2, p2, t)
	return p1 + t * (-3 * p1 + 3 * c1) + t ^ 2 * (3 * p1 - 6 * c1 + 3 * c2) + t ^ 3 * (-p1 + 3 * c1 - 3 * c2 + p2)
end

local function DEC_36(IN)
	local B, K, OUT, I, D = 36, "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ", "", 0

	while IN > 0 do
		I = I + 1
		IN, D = math.floor(IN / B), math.fmod(IN, B) + 1
		OUT = string.sub(K, D, D) .. OUT
	end

	return OUT
end

local function DEC_26(IN)
	local B, K, OUT, I, D = 26, "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "", 0

	while IN > 0 do
		I = I + 1
		IN, D = math.floor(IN / B), math.fmod(IN, B) + 1
		OUT = string.sub(K, D, D) .. OUT
	end

	return OUT
end

local function DEC_N(IN)
	local B, K, OUT, I, D = 10, "0123456789", "", 0

	while IN > 0 do
		I = I + 1
		IN, D = math.floor(IN / B), math.fmod(IN, B) + 1
		OUT = string.sub(K, D, D) .. OUT
	end

	return OUT
end

function DarkRP.GenerateHash(str)
	str = os.time() .. str .. math.floor(math.random() * 9)
	str = str:sub(1, 24)
	local num = 1

	for i = 1, 24 do
		num = num * ((tonumber(str:sub(i, i)) or 0) + 0.5) + i
	end

	local _str = DEC_36(num / 24 / 36)
	_str = _str:reverse():sub(1, 5):reverse()

	if #_str < 5 then
		for i = 1, 5 - #_str do
			_str = DEC_36(math.random() * 35) .. _str
		end
	end

	return _str
end

function DarkRP.GenLPlate(str)
	str = os.time() .. str .. math.floor(math.random() * 9)
	str = str:sub(1, 24)
	local num = 1

	for i = 1, 24 do
		num = num * ((tonumber(str:sub(i, i)) or 0) + 0.5) + i
	end

	local let = DEC_26(num / 12 / 26)
	let = let:reverse():sub(1, 3):reverse()

	if #let < 3 then
		for i = 1, 3 - #let do
			let = DEC_26(math.random() * 25) .. let
		end
	end

	local nms = DEC_N(num / 8 / 10)
	nms = nms:reverse():sub(1, 3):reverse()

	if #nms < 4 then
		for i = 1, 4 - #nms do
			nms = DEC_N(math.random() * 9) .. nms
		end
	end

	return let .. "@" .. nms
end

local wp_data = {
	"DefaultMag",
	"EjectCaseNum",
	"register",
	"SlotType",
	"CurRevolve",
	"RevolveData",
	"wskin",
	"wepid",
}

local nyn_wepSeq = 0
local NYN_WEP_ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyz"

local function nyn_base36(num)
	num = math.max(math.floor(tonumber(num) or 0), 0)
	if num == 0 then return "0" end
	local out = ""
	while num > 0 do
		local rem = (num % 36) + 1
		out = string.sub(NYN_WEP_ALPHABET, rem, rem) .. out
		num = math.floor(num / 36)
	end
	return out
end

function DarkRP.GenerateWepID()
	nyn_wepSeq = (nyn_wepSeq + 1) % 46656
	local ts = nyn_base36(os.time())
	local sq = nyn_base36(nyn_wepSeq)
	local rnd = ""
	for _ = 1, 4 do
		local idx = math.random(1, 36)
		rnd = rnd .. string.sub(NYN_WEP_ALPHABET, idx, idx)
	end
	local prefix = isstring(DarkRP._nynWepIDSource) and DarkRP._nynWepIDSource or ""
	return prefix .. string.sub(ts .. sq .. rnd, 1, 12)
end

function DarkRP.VehLogStr(veh)
	if not IsValid(veh) then return "NIL" end
	local cls = isfunction(veh.GetSpawn_List) and veh:GetSpawn_List() or veh:GetClass()
	local uid = veh.McCD_UniqueId or (isfunction(veh.GetNWString) and veh:GetNWString("Plate", "")) or ""
	if isstring(uid) and uid ~= "" then
		return tostring(cls) .. " [" .. uid .. "]"
	end
	return tostring(cls)
end

function DarkRP.CopyGunDate(from, to)
	for _,d in ipairs(wp_data) do
		to[d] = from[d]
	end

	if SERVER and isentity(to) and to.ApplyWSkin then
		to:ApplyWSkin()
	end
end

function DarkRP.GetWeaponSkin(class, skin)
	if not skin or skin == "" then return end
	local wp = weapons.Get(class)
	return wp and wp.Skins and wp.Skins[skin]
end

function DarkRP.ApplyWeaponSkin(ent, class, skin)
	local data = DarkRP.GetWeaponSkin(class, skin)
	if not data then return end

	if data.wm_material then
		ent:SetMaterial(data.wm_material)
	end

	if data.wm_submaterials then
		for i, mat in pairs(data.wm_submaterials) do
			ent:SetSubMaterial(i, mat)
		end
	end
end

function DarkRP.CharacterID(ply)
	if ply:IsBot() then return ply:EntIndex() end

	return tostring(util.CRC(ply:AccountID() .. (ply:getDarkRPVar("character") or 1) + 25) + util.CRC(ply:FullName()))
end

function DarkRP.PassId(ply)
	if ply:IsBot() then return ply:EntIndex() end

	return tostring(util.CRC(ply:AccountID() .. (ply:getDarkRPVar("character") or 1) + 25) + util.CRC(os.date("%W", os.time()) .. ply:FullName()))
end

function DarkRP.findBYPassID(id)
	for k,v in ipairs(player.GetAll()) do
		if DarkRP.PassId(v) == id then return v end
	end

	return nil
end

function DarkRP.findBYCharacterID(id)
	for k,v in ipairs(player.GetAll()) do
		if DarkRP.CharacterID(v) == id then return v end
	end

	return nil
end

local pblock = {
	["collision"] = true,
	["bonemanipulate"] = true,
	["drive"] = true,
	["gravity"] = true,
	["keepupright"] = true,
	["extinguish"] = true,
	["npc_bigger"] = true,
	["npc_smaller"] = true,
	["ignite"] = true
}

hook.Add("CanProperty", "DarkRP.CanProperty", function(ply, property, ent)
	if ply:IsSuperAdmin() then return end
	if pblock[property] and not ply:IsAdmin() then return false end
	if property == "remover" and not DarkRP.IsHolding(ply, "gmod_tool") and not ply:IsAdmin() then return false end
	if IsValid(ent) and ent:MapCreationID() > 0 then return false end
	if IsValid(ent) and ent:GetClass() ~= "prop_physics" then return false end
end)

game.AddDecal("Blood.Stain1", "decals/bloodstain_001")
game.AddDecal("Blood.Stain2", "decals/bloodstain_002")
game.AddDecal("Blood.Stain3", "decals/bloodstain_101")
game.AddDecal("Blood.Stain5", "decals/bloodstain_003")
game.AddDecal("Blood.Stain6", "decals/bloodstain_003b")
game.AddDecal("Vomit", "decals/bloodstain_201")

sound.Add({
	name = "Player.DrownStart",
	channel = CHAN_VOICE,
	volume = 1.0,
	level = SNDLVL_75dB,
	sound = "npc/overwatch/radiovoice/_comma.wav"
})

local upd_weapons = {
	["weapon_molotov"] = true,
	["arrest_stick"] = true
}

hook.Add("UpdateInventory", "InvChecker", function(ply)
	local wp = ply:GetActiveWeapon()

	if IsValid(wp) and upd_weapons[wp:GetClass()] then
		wp:Deploy()
	end

	if CLIENT then return end

	if ply:getDarkRPVar("overs") and ply:GetInvSpace() <= ply:getDarkRPVar("invspace") then
		ply:SetSelfDarkRPVar("overs", nil)
	end

	if not ply:getDarkRPVar("overs") and ply:GetInvSpace() > ply:getDarkRPVar("invspace") then
		ply:SetSelfDarkRPVar("overs", true)
	end
end)

if SERVER then
	util.AddNetworkString("os.stime")

	net.Receive("os.stime", function(_, ply)
		if ply.ossynced and ply.ossynced > CurTime() then return end
		ply.ossynced = CurTime() + 1
		net.Start("os.stime")
			net.WriteDouble(os.time())
		net.Send(ply)
	end)

	function os.stime()
		return os.time()
	end
else
	net.Receive("os.stime", function()
		os.offset = net.ReadDouble() - SysTime()
	end)

	function os.stime()
		if not os.offset then net.SendSingleMessage("os.stime") return os.time() end
		return math.floor(SysTime() + os.offset)
	end
end

local hide_chat = {
	["joinleave"] = true,
	["namechange"] = true,
	["servermsg"] = true,
	["teamchange"] = true,
}

if CLIENT then
	hook.Add("ChatText", "nyn_ChatTextFilter", function(_, _, _, msgType)
		if hide_chat[msgType] then
			return true
		end
	end)
end

scripted_ents.Register({
	Type = "anim",
	Base = "base_anim",
	PlayerUse = true,
	Initialize = function(self)
		if CLIENT then return end
		self:SetSolid(SOLID_BBOX)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
		self:SetUseType(SIMPLE_USE)
		self:SetNoDraw(true)
	end,
	Use = function(self, ply)
		if IsValid(ply) and ply:IsPlayer() and DarkRP.ClimbLadder then
			DarkRP.ClimbLadder(ply, self)
		end
	end,
}, "climb_ladder")

hook.Add("SetupMove", "nyn_AnimatedLadderClimbing", function(ply, mv)
	if not DarkRP.IsClimbingLadder or not DarkRP.IsClimbingLadder(ply) then return end
	local ang = mv:GetMoveAngles()
	ang.p = -45
	mv:SetMoveAngles(ang)
end)

hook.Add("PlayerSwitchWeapon", "nyn_AnimatedLadderClimbing", function(ply, wep, nwep)
	if DarkRP.IsClimbingLadder and DarkRP.IsClimbingLadder(ply) and IsValid(nwep) and nwep:GetClass() ~= "keys" then
		return true
	end
end)

if CLIENT then
	return
end

hook.Add("PropBreak", "drp_AntiExploit", function(attacker, ent)
	if IsValid(ent) and ent:GetPhysicsObject():IsValid() then
		constraint.RemoveAll(ent)
	end
end)

local allowedDoors = {
	["prop_dynamic"] = true,
	["prop_door_rotating"] = true,
	[""] = true
}

local notallowed = {
	["gb_rp_sign_big"] = true,
	["gb_rp_sign"] = true,
}

hook.Add("CanTool", "DoorExploit", function(ply, trace, tool)
	if IsValid(trace.Entity) and trace.Entity:MapCreationID() > 0 and not ply:IsSuperAdmin() then return false end
	if not sAdmin.hasPermission(ply, "propspawn") and IsValid(trace.Entity) and notallowed[trace.Entity:GetClass()] then return false end
	if not IsValid(ply:GetActiveWeapon()) or not ply:GetActiveWeapon().GetToolObject or not ply:GetActiveWeapon():GetToolObject() then return end
	tool = ply:GetActiveWeapon():GetToolObject()
	if not allowedDoors[string.lower(tool:GetClientInfo("door_class") or "")] then return false end
end)

hook.Add("PlayerSpawnedNPC", "ChangeClose", function(ply, ent)
	local isfemale = string.find(ent:GetModel(), "female")

	for i,mat in ipairs(ent:GetMaterials()) do
		if string.find(mat, "citizen_sheet") then
			ent:SetSubMaterial(i - 1, "gbskins/" .. (isfemale and "female" or "male") .. "/sheet_" .. math.random(isfemale and 26 or 60))
			break
		end
	end
end)

local NYN_DISMOUNT_DIST_SQR = 200 * 200
local NYN_CLIMB_USE_DIST_SQR = 135 * 135

local function nyn_clampPointToBox(pt, bmins, bmaxs)
	return Vector(
		math.Clamp(pt.x, bmins.x, bmaxs.x),
		math.Clamp(pt.y, bmins.y, bmaxs.y),
		math.Clamp(pt.z, bmins.z, bmaxs.z)
	)
end

local function nyn_isHullClear(ply, pos)
	local tr = util.TraceHull({
		start = pos,
		endpos = pos,
		mins = ply:OBBMins(),
		maxs = ply:OBBMaxs(),
		filter = ply,
		mask = MASK_PLAYERSOLID,
	})
	return not tr.StartSolid
end

local function nyn_findNearestDismount(ply, maxDistSqr)
	local best, bestDist = nil, maxDistSqr or NYN_DISMOUNT_DIST_SQR
	local ppos = ply:GetPos()

	for _, ent in ipairs(ents.FindByClass("info_ladder_dismount")) do
		if ent.dismounter then
			local d = ent:GetPos():DistToSqr(ppos)
			if d < bestDist then
				best, bestDist = ent, d
			end
		end
	end

	return best
end

function DarkRP.LadderSlide(ply, steps, from)
	if not IsValid(ply) or not istable(steps) or not steps[1] then return false end

	local step = table.remove(steps, 1)
	local anim = step[1]
	local dur = math.max(tonumber(step[2]) or 1, 0.05)
	local targetPos = step[3]
	if not isvector(targetPos) then return false end

	local rate = step[4]
	if not rate then
		local seq = isstring(anim) and ply:LookupSequence(anim) or -1
		rate = (seq and seq >= 0) and (ply:SequenceDuration(seq) / dur) or 1
	end

	ply:SetMoveType(MOVETYPE_NONE)
	ply.ladderexit = {
		from = from or ply:GetPos(),
		to = targetPos,
		start = CurTime(),
		time = dur,
		steps = steps,
		anim = anim,
	}

	DarkRP.ForceAnimation(ply, anim, dur + 1, rate)
	return true
end

function DarkRP.LadderDismount(ply, pos)
	if not IsValid(ply) or not ply:Alive() or not isvector(pos) then return false end

	local dest = pos
	if not nyn_isHullClear(ply, dest) then
		local raised = pos + Vector(0, 0, 4)
		if not nyn_isHullClear(ply, raised) then return false end
		dest = raised
	end

	ply:ExitLadder()
	return DarkRP.LadderSlide(ply, {{"wos_mma_bracedhang_to_crouch", 3, dest, 0.35}})
end

function DarkRP.ClimbLadder(ply, ent)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
	if ply:InVehicle() or ply.ladderexit or ply.Restrained then return false end
	if ply:getDarkRPVar("unconscious") or ply:getDarkRPVar("HandCuffed") then return false end
	if not IsValid(ent) or ent:GetClass() ~= "climb_ladder" then return false end

	local ct = CurTime()
	if ply.nyn_LadderCD and ply.nyn_LadderCD > ct then return false end
	ply.nyn_LadderCD = ct + 0.45

	local bmins = ent.nyn_Mins
	local bmaxs = ent.nyn_Maxs
	if not isvector(bmins) or not isvector(bmaxs) then return false end

	local ppos = ply:GetPos()
	local closest = nyn_clampPointToBox(ppos, bmins, bmaxs)
	if ppos:DistToSqr(closest) > NYN_CLIMB_USE_DIST_SQR then return false end

	if ply:GetMoveType() == MOVETYPE_LADDER then
		local dism = nyn_findNearestDismount(ply, NYN_DISMOUNT_DIST_SQR)
		if IsValid(dism) then
			return DarkRP.LadderDismount(ply, dism:GetPos())
		end
		ply:ExitLadder()
		DarkRP.StopAnimation(ply)
		return true
	end

	if ply:HasWeapon("keys") then
		ply:SelectWeapon("keys")
	end

	local dx = bmaxs.x - bmins.x
	local dy = bmaxs.y - bmins.y
	local cx = (bmins.x + bmaxs.x) * 0.5
	local cy = (bmins.y + bmaxs.y) * 0.5
	local normal, faceYaw

	if dx <= dy then
		local signX = (ppos.x >= cx) and 1 or -1
		normal = Vector(signX, 0, 0)
		faceYaw = (signX > 0) and 180 or 0
	else
		local signY = (ppos.y >= cy) and 1 or -1
		normal = Vector(0, signY, 0)
		faceYaw = (signY > 0) and -90 or 90
	end

	local mountZ = math.Clamp(ppos.z, bmins.z + 2, math.max(bmins.z + 2, bmaxs.z - 16))
	local baseFace = (dx <= dy)
		and Vector((normal.x > 0) and bmaxs.x or bmins.x, math.Clamp(ppos.y, bmins.y + 12, math.max(bmins.y + 12, bmaxs.y - 12)), mountZ)
		or Vector(math.Clamp(ppos.x, bmins.x + 12, math.max(bmins.x + 12, bmaxs.x - 12)), (normal.y > 0) and bmaxs.y or bmins.y, mountZ)

	local mountPos = nil
	for _, dist in ipairs({16, 18, 20, 14}) do
		local candidate = baseFace + normal * dist
		if nyn_isHullClear(ply, candidate) then
			mountPos = candidate
			break
		end
	end

	if mountPos then
		ply:SetPos(mountPos)
	end

	ply:SetLocalVelocity(vector_origin)
	ply:SetEyeAngles(Angle(0, faceYaw, 0))
	ply:SetMoveType(MOVETYPE_LADDER)
	DarkRP.ForceAnimation(ply, "wos_mma_climbladder_up", 2, 0.01)
	return true
end

function DarkRP.SetupMapLadders()
	for _, old in ipairs(ents.FindByClass("climb_ladder")) do
		if IsValid(old) then old:Remove() end
	end

	local ignore = GAMEMODE and GAMEMODE.Config and GAMEMODE.Config.IgnoreDismount or {}
	for _, ent in ipairs(ents.FindByClass("info_ladder_dismount")) do
		if IsValid(ent) then
			local mapId = ent.MapCreationID and ent:MapCreationID() or -1
			ent.dismounter = not ignore[mapId]
		end
	end

	local ladders = GAMEMODE and GAMEMODE.Config and GAMEMODE.Config.ClimbLadders
	if not istable(ladders) then return 0 end

	local spawned = 0
	for _, box in ipairs(ladders) do
		if istable(box) and isvector(box[1]) and isvector(box[2]) then
			local v1, v2 = box[1], box[2]
			local bmins = Vector(math.min(v1.x, v2.x), math.min(v1.y, v2.y), math.min(v1.z, v2.z))
			local bmaxs = Vector(math.max(v1.x, v2.x), math.max(v1.y, v2.y), math.max(v1.z, v2.z))
			local center = (bmins + bmaxs) * 0.5

			local ent = ents.Create("climb_ladder")
			if IsValid(ent) then
				ent.nyn_Mins = bmins
				ent.nyn_Maxs = bmaxs
				ent:SetPos(center)
				ent:Spawn()

				local lmins = bmins - center
				local lmaxs = bmaxs - center
				lmins.x = math.min(lmins.x, -6)
				lmaxs.x = math.max(lmaxs.x, 6)
				lmins.y = math.min(lmins.y, -6)
				lmaxs.y = math.max(lmaxs.y, 6)
				ent:SetCollisionBounds(lmins, lmaxs)

				spawned = spawned + 1
			end
		end
	end

	return spawned
end

hook.Add("InitPostEntity", "nyn_SetupMapLadders", function()
	DarkRP.SetupMapLadders()
end)

hook.Add("PostCleanupMap", "nyn_SetupMapLadders", function()
	DarkRP.SetupMapLadders()
end)

hook.Add("KeyPress", "nyn_LadderDismount", function(ply, key)
	if key ~= IN_USE or not IsValid(ply) or ply:GetMoveType() ~= MOVETYPE_LADDER then return end
	if ply.ladderexit then return end

	local best = nyn_findNearestDismount(ply, NYN_DISMOUNT_DIST_SQR)
	if not IsValid(best) then return end

	DarkRP.LadderDismount(ply, best:GetPos())
end)

hook.Add("Move", "nyn_LadderDismount", function(ply, mv)
	local exit = ply.ladderexit
	if not exit then return end

	if ply:GetMoveType() ~= MOVETYPE_NONE or not ply:Alive() then
		ply.ladderexit = nil
		return
	end

	local frac = math.min((CurTime() - exit.start) / exit.time, 1)
	mv:SetOrigin(LerpVector(frac, exit.from, exit.to))
	mv:SetVelocity(vector_origin)

	if frac >= 1 then
		ply.ladderexit = nil

		if exit.steps and exit.steps[1] then
			DarkRP.LadderSlide(ply, exit.steps, exit.to)
		else
			ply:SetMoveType(MOVETYPE_WALK)

			if ply:getDarkRPVar("fanim_n") == exit.anim then
				DarkRP.StopAnimation(ply)
			end
		end
	end

	return true
end)

hook.Add("PlayerPostThink", "nyn_LadderAnimThink", function(ply)
	if not IsValid(ply) or ply.ladderexit then return end

	if ply:GetMoveType() == MOVETYPE_LADDER and ply:Alive() then
		local wep = ply:GetActiveWeapon()
		if IsValid(wep) and wep:GetClass() ~= "keys" and ply:HasWeapon("keys") then
			ply:SelectWeapon("keys")
		end

		local vz = ply:GetVelocity().z
		local curAnim = ply:getDarkRPVar("fanim_n")
		local curRate = ply:getDarkRPVar("fanim_r")
		local curEnd = ply:getDarkRPVar("fanim") or 0
		local ct = CurTime()

		local wantAnim, wantRate
		if vz > 8 then
			wantAnim = "wos_mma_climbladder_up"
			wantRate = 1
		elseif vz < -8 then
			wantAnim = "wos_mma_climbladder_down"
			wantRate = 1
		else
			wantAnim = (DarkRP.LadderAnims[curAnim] and curAnim) or "wos_mma_climbladder_up"
			wantRate = 0.01
		end

		local normCurRate = curRate or 1
		if curAnim ~= wantAnim or math.abs(normCurRate - wantRate) > 0.001 or curEnd <= ct + 1 then
			DarkRP.ForceAnimation(ply, wantAnim, 3, wantRate)
		end
	elseif DarkRP.LadderAnims[ply:getDarkRPVar("fanim_n")] then
		DarkRP.StopAnimation(ply)
	end
end)