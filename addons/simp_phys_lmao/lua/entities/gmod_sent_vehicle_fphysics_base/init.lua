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

--[[---------------------------------------------------------------------------
	Трение колёс о дорогу

	Колёса - физические сферы с материалом "jeeptire", вращение которых
	заблокировано AdvBallsocket относительно кузова и рулевого мастера (sv_spawn.lua).
	Тягу, торможение и боковое сцепление считает скрипт (sv_physics.lua), поэтому
	на ходу колёса должны скользить без трения ("friction_00"), как в оригинальном
	simfphys (ENT:SetPhysics). Иначе заблокированные колёса трутся об асфальт всем
	весом машины и гасят тягу: руль крутится, мотор ревёт, а машина почти не едет
	ни вперёд, ни назад.

	"jeeptire" включается только для удержания стоящей машины: без водителя,
	на ручнике или тормозе на малой скорости и на месте без газа (не катится с горки).
---------------------------------------------------------------------------]]
local WHEEL_MAT_GRIP = "jeeptire"
local WHEEL_MAT_FREE = "friction_00"
local HOLD_SPEED_BRAKE = 50
local HOLD_SPEED_IDLE = 15

function ENT:SetWheelPhysics(enable)
	enable = tobool(enable)
	if self._wheelPhysEnabled == enable then return end
	if not istable(self.Wheels) then return end

	local mat = enable and WHEEL_MAT_GRIP or WHEEL_MAT_FREE
	local applied = false

	for i = 1, #self.Wheels do
		local w = self.Wheels[i]
		local wPhys = IsValid(w) and w:GetPhysicsObject()
		if IsValid(wPhys) then
			wPhys:SetMaterial(mat)
			applied = true
		end
	end

	if applied then
		self._wheelPhysEnabled = enable
	end
end

function ENT:UpdateWheelPhysics()
	local absSpeed = math.abs(self.ForwardSpeed or 0)
	local throttle = self:GetThrottle() or 0
	local braking = (self.Brake or 0) > 0 or self:GetHandBrakeEnabled()

	local hold = not IsValid(self:GetDriver())
		or (braking and absSpeed < HOLD_SPEED_BRAKE)
		or (throttle < 0.02 and absSpeed < HOLD_SPEED_IDLE)

	self:SetWheelPhysics(hold)
end

function ENT:Think()
	if self._simInitialized then
		self:SimulateVehicle(CurTime())
		self:UpdateWheelPhysics()

		if isfunction(self.OnTick) then
			self:OnTick()
		end
	end

	self:NextThink(CurTime())
	return true
end
