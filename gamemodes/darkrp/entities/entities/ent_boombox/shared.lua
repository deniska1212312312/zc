--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_edit"
ENT.PrintName = "Клубная колонка"
ENT.Author = "RPOCULUS"
ENT.Category = "RPOCULUS"
ENT.Spawnable = false
ENT.AdminSpawnable = true
ENT.AdminOnly = true

local MAX_INTERACT_DIST_SQR = 300 * 300

local function isValidStreamURL(url)
	if not isstring(url) or #url < 10 or #url > 512 then return false end
	if string.find(url, "[%c%s]") then return false end
	return string.match(url, "^https?://[%w%.%-_/%?&=%%:+~#@]+$") ~= nil
end

function ENT:SetupDataTables()
	self:NetworkVar("Entity", 0, "owning_ent")
	self:NetworkVar("Float", 0, "StartTime")
	self:NetworkVar("Float", 1, "Volume", {KeyName = "Volume", Edit = {type = "Float", min = 0, max = 3, order = 3}})
	self:NetworkVar("Float", 2, "VStart", {KeyName = "Start", Edit = {type = "Float", min = 200, max = 100000, order = 1}})
	self:NetworkVar("Float", 3, "VEnd", {KeyName = "End", Edit = {type = "Float", min = 300, max = 1000000, order = 2}})
	self:NetworkVar("String", 0, "URL", {KeyName = "URL", Edit = {type = "String", order = 4}})
	self:NetworkVar("Bool", 0, "Playing", {KeyName = "Playing", Edit = {type = "Boolean", order = 5}})
end

function ENT:CanEditVariables(ply)
	return IsValid(ply) and ply:IsSuperAdmin()
end

if CLIENT then
	function ENT:Think()
		local url = self:GetURL()
		if self:GetPlaying() and isValidStreamURL(url) and not IsValid(self.nyn_sound) and not self.nyn_loading then
			self.nyn_loading = true
			sound.PlayURL(url, "3d noblock", function(station)
				if not IsValid(self) then
					if IsValid(station) then station:Stop() end
					return
				end
				self.nyn_loading = nil
				if IsValid(station) then
					station:SetPos(self:GetPos())
					station:Play()
					station:SetVolume(math.Clamp(self:GetVolume(), 0, 3))
					station:SetTime(math.max(CurTime() - self:GetStartTime(), 0))
					self.nyn_sound = station
				end
			end)
		end

		if IsValid(self.nyn_sound) then
			self.nyn_sound:SetPos(self:GetPos())

			if not self.nyn_vend or self:GetVEnd() ~= self.nyn_vend or self:GetVStart() ~= self.nyn_vstart then
				self.nyn_sound:Set3DFadeDistance(self:GetVStart(), self:GetVEnd())
				self.nyn_vstart = self:GetVStart()
				self.nyn_vend = self:GetVEnd()
			end

			local vol = math.Clamp(self:GetVolume(), 0, 3)
			if vol ~= self.nyn_sound:GetVolume() then
				self.nyn_sound:SetVolume(vol)
			end

			if self.nyn_sound:GetState() == GMOD_CHANNEL_STOPPED then
				self.nyn_sound:SetTime(0)
				self.nyn_sound:Play()
			end
		end

		if not self:GetPlaying() and IsValid(self.nyn_sound) then
			self.nyn_sound:Stop()
			self.nyn_sound = nil
			self.nyn_loading = nil
		end
	end

	function ENT:OnRemove()
		if IsValid(self.nyn_sound) then
			self.nyn_sound:Stop()
			self.nyn_sound = nil
			self.nyn_loading = nil
		end
	end

	return
end

function ENT:Initialize()
	self:SetModel("models/uc/props_club/floor_speaker.mdl")
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:DrawShadow(false)
	self:SetPlaying(false)
	self:SetVolume(1)
	self:SetVStart(200)
	self:SetVEnd(10000)

	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:Wake()
	end
end

function ENT:Use(activator)
	if not IsValid(activator) or not activator:IsPlayer() then return end
	if self.nyn_UseDelay and self.nyn_UseDelay > CurTime() then return end
	self.nyn_UseDelay = CurTime() + 1
end

local function getAdminTargetSpeaker(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:IsSuperAdmin() then return nil end
	if DarkRP and DarkRP.NetDelay and DarkRP.NetDelay(ply, 1) then return nil end

	local ent = ply:GetEyeTrace().Entity
	if not IsValid(ent) or ent:GetClass() ~= "ent_boombox" then return nil end
	if ply:GetPos():DistToSqr(ent:GetPos()) > MAX_INTERACT_DIST_SQR then return nil end

	return ent
end

local function handleBoomboxPlay(ply, _, args)
	local ent = getAdminTargetSpeaker(ply)
	if not ent then return end

	if ent:GetPlaying() then
		ent:SetPlaying(false)
		return
	end

	local url = tostring(args[1] or "")
	if not isValidStreamURL(url) then return end

	ent:SetURL(url)
	ent:SetPlaying(true)

	local offset = math.Clamp(tonumber(args[2]) or 0, -36000, 36000)
	ent:SetStartTime(CurTime() + offset)
end

local function handleBoomboxVolume(ply, _, args)
	local ent = getAdminTargetSpeaker(ply)
	if not ent or not args[1] then return end

	local vol = math.Clamp(tonumber(args[1]) or 0, 0, 3)
	ent:SetVolume(vol)
end

concommand.Add("nyn_boombox_play", handleBoomboxPlay)
concommand.Add("nyn_boombox_volume", handleBoomboxVolume)
concommand.Add("boombox_play", handleBoomboxPlay)
concommand.Add("boombox_volume", handleBoomboxVolume)
