--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

--[[---------------------------------------------------------------------------
	Принтер ратуши (mayor_printer): контейнер McINV для распечатанных лицензий
	и удостоверений из вкладки «Лицензии» компьютера администратора
---------------------------------------------------------------------------]]
local DEFAULT_MODEL = "models/props_electronics/printer-1.mdl"
local DEFAULT_SPACE = 5

function ENT:Initialize()
	local model = self:GetModel()

	if not model or model == "" or model == "models/error.mdl" then
		self:SetModel(DEFAULT_MODEL)
	end

	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetUseType(SIMPLE_USE)

	local phys = self:GetPhysicsObject()

	if IsValid(phys) then
		phys:Wake()
	end

	if self:GetSpace() <= 0 then
		self:SetSpace(DEFAULT_SPACE)
	end

	if self:GetStorageName() == "" then
		self:SetStorageName("Принтер")
	end

	self.inv = self.inv or (McINV and McINV.NewInventory and McINV.NewInventory()) or {}
end

function ENT:Use(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:IsFreeman() then return end
	if DarkRP and DarkRP.UseDelay and DarkRP.UseDelay(self, 1) then return end

	if McINV and McINV.Loot and McINV.Loot(self, ply, false) then
		self:EmitSound("buttons/button14.wav", 60, 100)
	end
end
