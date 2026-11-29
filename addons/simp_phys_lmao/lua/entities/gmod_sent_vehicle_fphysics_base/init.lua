--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Базовая сущность автомобиля simfphys - серверная точка входа
	(общая часть: shared.lua, клиент: cl_init.lua)

	Модули сущности:
	  sv_spawn.lua    - инициализация физики, подвески, колёс, сидений,
	                    багажника McINV, замков, входа по [E] и удаления;
	  sv_physics.lua  - двигатель, стартер (snd_start / start_del), АКБ,
	                    температура, расход топлива, КПП и физика колёс;
	  sv_controls.lua - управление клавишами noire_car_*, фары, гудок, круиз
	                    и блокировка при потере сознания/наручниках/меню;
	  sv_damage.lua   - урон кузова, мотора, АКБ, фар, колёс, стёкол
	                    (BreakGlass), дым, возгорание и взрыв с обломками.
---------------------------------------------------------------------------]]

AddCSLuaFile("shared.lua")
AddCSLuaFile("cl_init.lua")

include("shared.lua")
include("sv_spawn.lua")
include("sv_physics.lua")
include("sv_controls.lua")
include("sv_damage.lua")

function ENT:OnFrontSuspensionHeightChanged(name, old, new)
	if old == new then return end
	if not self.CustomWheels and new > 0 then new = 0 end
	if not self._simInitialized then return end

	self:UpdateSuspensionHeight(true, new)
end

function ENT:OnRearSuspensionHeightChanged(name, old, new)
	if old == new then return end
	if not self.CustomWheels and new > 0 then new = 0 end
	if not self._simInitialized then return end

	self:UpdateSuspensionHeight(false, new)
end

function ENT:OnTurboCharged(name, old, new)
	if old == new then return end
	self:RefreshForcedInduction(new, self:GetSuperCharged())
end

function ENT:OnSuperCharged(name, old, new)
	if old == new then return end
	self:RefreshForcedInduction(self:GetTurboCharged(), new)
end

function ENT:OnActiveChanged(name, old, new)
	if old == new then return end

	if not new then
		self:StopEngine()
	end
end

function ENT:OnThrottleChanged(name, old, new)
	if old == new then return end

	if new == 0 and self:GetHull() < 0.7 and self:EngineActive() and self:GetFlyWheelRPM() > self:GetLimitRPM() * 0.65 then
		self:TriggerBackfire(true)
	end
end

function ENT:Think()
	if self._simInitialized then
		self:SimulateVehicle(CurTime())

		if isfunction(self.OnTick) then
			self:OnTick()
		end
	end

	self:NextThink(CurTime())
	return true
end
