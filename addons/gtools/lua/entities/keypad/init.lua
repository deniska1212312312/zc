--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("sh_init.lua")
include("sh_init.lua")

util.AddNetworkString("keypad_command")

local MAX_USE_DIST_SQR = 120 * 120
local INPUT_COOLDOWN = 0.05

function ENT:Initialize()
	self:SetModel("models/props_lab/keypad.mdl")
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetUseType(SIMPLE_USE)

	self.Value = ""
	self.KeypadData = self.KeypadData or {
		Password = false,
		RepeatsGranted = 0,
		RepeatsDenied = 0,
		LengthGranted = 0.1,
		LengthDenied = 0.1,
		DelayGranted = 0,
		DelayDenied = 0,
		InitDelayGranted = 0,
		InitDelayDenied = 0,
		KeyGranted = 0,
		KeyDenied = 0,
		Secure = false,
		Owner = NULL
	}

	self:SetDisplayText("")
	self:SetStatus(self.Status_None)
end

function ENT:SetData(data)
	if not istable(data) then return end

	self.KeypadData = {
		Password = data.Password and tostring(data.Password) or false,
		RepeatsGranted = math.Clamp(math.floor(tonumber(data.RepeatsGranted) or 0), 0, 5),
		RepeatsDenied = math.Clamp(math.floor(tonumber(data.RepeatsDenied) or 0), 0, 5),
		LengthGranted = math.Clamp(tonumber(data.LengthGranted) or 0.1, 0.1, 10),
		LengthDenied = math.Clamp(tonumber(data.LengthDenied) or 0.1, 0.1, 10),
		DelayGranted = math.Clamp(tonumber(data.DelayGranted) or 0, 0, 10),
		DelayDenied = math.Clamp(tonumber(data.DelayDenied) or 0, 0, 10),
		InitDelayGranted = math.Clamp(tonumber(data.InitDelayGranted) or 0, 0, 10),
		InitDelayDenied = math.Clamp(tonumber(data.InitDelayDenied) or 0, 0, 10),
		KeyGranted = math.floor(tonumber(data.KeyGranted) or 0),
		KeyDenied = math.floor(tonumber(data.KeyDenied) or 0),
		Secure = tobool(data.Secure),
		Owner = data.Owner
	}

	self:Reset(true)
end

function ENT:GetData()
	return self.KeypadData
end

function ENT:ClearTimers()
	local prefix = "Keypad_" .. tostring(self:EntIndex()) .. "_"
	if istable(self.ActiveTimerIDs) then
		for i = 1, #self.ActiveTimerIDs do
			timer.Remove(self.ActiveTimerIDs[i])
		end
	end
	self.ActiveTimerIDs = {}
	timer.Remove(prefix .. "Reset")
end

function ENT:ReleaseHeldKey()
	if self.HeldKey and self.HeldKey > 0 then
		local owner = self.KeypadData and self.KeypadData.Owner
		if not IsValid(owner) and self.GetPlayer then
			owner = self:GetPlayer()
		end
		if IsValid(owner) then
			numpad.Deactivate(owner, self.HeldKey, true)
		end
		self.HeldKey = nil
	end
end

function ENT:Reset(silent)
	self:ClearTimers()
	self:ReleaseHeldKey()
	self.Value = ""
	self:SetDisplayText("")
	self:SetStatus(self.Status_None)

	if not silent then
		self:EmitSound("buttons/button14.wav")
	end
end

function ENT:EnterDigit(digit)
	if self:GetStatus() ~= self.Status_None then return end
	digit = math.floor(tonumber(digit) or 0)
	if digit < 1 or digit > 9 then return end
	if #self.Value >= 4 then return end

	self.Value = self.Value .. tostring(digit)

	if self.KeypadData and self.KeypadData.Secure then
		self:SetDisplayText(string.rep("*", #self.Value))
	else
		self:SetDisplayText(self.Value)
	end

	self:EmitSound("buttons/button15.wav")
end

function ENT:Process(granted)
	if self:GetStatus() ~= self.Status_None then return end
	self:ClearTimers()

	local kd = self.KeypadData or {}
	local length, initDelay, delay, repeats, key

	if granted then
		self:SetStatus(self.Status_Granted)
		self:EmitSound("buttons/button9.wav")
		length = math.Clamp(tonumber(kd.LengthGranted) or 0.1, 0.1, 10)
		initDelay = math.Clamp(tonumber(kd.InitDelayGranted) or 0, 0, 10)
		delay = math.Clamp(tonumber(kd.DelayGranted) or 0, 0, 10)
		repeats = math.Clamp(math.floor(tonumber(kd.RepeatsGranted) or 0), 0, 5)
		key = math.floor(tonumber(kd.KeyGranted) or 0)
	else
		self:SetStatus(self.Status_Denied)
		self:EmitSound("buttons/button11.wav")
		length = math.Clamp(tonumber(kd.LengthDenied) or 0.1, 0.1, 10)
		initDelay = math.Clamp(tonumber(kd.InitDelayDenied) or 0, 0, 10)
		delay = math.Clamp(tonumber(kd.DelayDenied) or 0, 0, 10)
		repeats = math.Clamp(math.floor(tonumber(kd.RepeatsDenied) or 0), 0, 5)
		key = math.floor(tonumber(kd.KeyDenied) or 0)
	end

	self.Value = ""
	self:SetDisplayText("")

	local prefix = "Keypad_" .. tostring(self:EntIndex()) .. "_"
	local totalTime = math.max(initDelay + length * (repeats + 1) + delay * repeats + 0.25, 1.5)

	if key > 0 then
		for i = 0, repeats do
			local startOffset = initDelay + i * (length + delay)
			local endOffset = startOffset + length
			local downID = prefix .. "Down_" .. tostring(i)
			local upID = prefix .. "Up_" .. tostring(i)

			self.ActiveTimerIDs[#self.ActiveTimerIDs + 1] = downID
			self.ActiveTimerIDs[#self.ActiveTimerIDs + 1] = upID

			timer.Create(downID, startOffset, 1, function()
				if not IsValid(self) then return end
				local owner = self.KeypadData and self.KeypadData.Owner
				if not IsValid(owner) and self.GetPlayer then
					owner = self:GetPlayer()
				end
				if IsValid(owner) then
					self.HeldKey = key
					numpad.Activate(owner, key, true)
				end
			end)

			timer.Create(upID, endOffset, 1, function()
				if not IsValid(self) then return end
				local owner = self.KeypadData and self.KeypadData.Owner
				if not IsValid(owner) and self.GetPlayer then
					owner = self:GetPlayer()
				end
				if IsValid(owner) then
					numpad.Deactivate(owner, key, true)
				end
				if self.HeldKey == key then
					self.HeldKey = nil
				end
			end)
		end
	end

	timer.Create(prefix .. "Reset", totalTime, 1, function()
		if not IsValid(self) then return end
		self:Reset(true)
	end)
end

function ENT:SubmitPassword()
	if self:GetStatus() ~= self.Status_None then return end
	local expected = self.KeypadData and self.KeypadData.Password
	local granted = expected and expected ~= "" and tostring(expected) == tostring(self.Value) or false
	self:Process(granted)
end

function ENT:OnRemove()
	self:ClearTimers()
	self:ReleaseHeldKey()
end

net.Receive("keypad_command", function(_, ply)
	if not IsValid(ply) or not ply:Alive() then return end

	local now = CurTime()
	if ply.NextKeypadNetTime and ply.NextKeypadNetTime > now then return end
	ply.NextKeypadNetTime = now + INPUT_COOLDOWN

	local ent = net.ReadEntity()
	if not IsValid(ent) or ent:GetClass() ~= "keypad" then return end

	if ply:EyePos():DistToSqr(ent:GetPos()) > MAX_USE_DIST_SQR then return end
	if ent:GetStatus() ~= ent.Status_None then return end

	local cmd = net.ReadUInt(3)
	if cmd == ent.Command_Enter then
		local digit = net.ReadUInt(4)
		ent:EnterDigit(digit)
	elseif cmd == ent.Command_Reset then
		ent:Reset(false)
	elseif cmd == ent.Command_Accept then
		ent:SubmitPassword()
	end
end)
