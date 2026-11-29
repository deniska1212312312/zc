--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Двигатель, КПП, топливо, АКБ, температура и физика колёс - сервер

	Реализует:
	  - запуск двигателя с учётом задержки стартера (start_del, snd_start,
	    startdelay при повреждённом кузове), заряда АКБ (Bat) и состояния EHP;
	  - расход топлива (Fuel / FuelUse) и работу генератора/разряда АКБ;
	  - нагрев и остывание мотора (ETP: >70 предупреждение в HUD, >85 дым);
	  - автоматическую (noire_car_automatic) и механическую КПП, круиз-контроль;
	  - расчёт крутящего момента, турбо/компрессора, сцепления шин с покрытием,
	    тормозов, ручного тормоза и аэродинамического подруливания в воздухе.
---------------------------------------------------------------------------]]

local SURFACE_CONVARS = {
	ice = "ice",
	gmod_ice = "gmod_ice",
	snow = "snow",
	slipperyslime = "slipperyslime",
	grass = "grass",
	sand = "sand",
	dirt = "dirt",
	concrete = "concrete",
	metal = "metal",
	glass = "glass",
	gravel = "gravel",
	rock = "rock",
	wood = "wood",
}

function ENT:EngineActive()
	return self.EngineIsOn == 1
end

function ENT:GetEngineData()
	return {
		IdleRPM = self:GetIdleRPM(),
		LimitRPM = self:GetLimitRPM(),
		PowerBandStart = self:GetPowerBandStart(),
		PowerBandEnd = self:GetPowerBandEnd(),
		MaxTorque = self:GetMaxTorque(),
	}
end

function ENT:CanStartEngine()
	if self:WaterLevel() >= 3 then return false end
	if self:GetHullHealth() <= 0 or self:GetEngineHP() <= 0 then return false end
	if self:GetBattery() < 5 then return false end
	if simfphys.Fuel and self:GetFuelType() ~= FUELTYPE_NONE and self:GetFuel() <= 0.01 then return false end

	return true
end

function ENT:RefreshForcedInduction(hasTurbo, hasSuper)
	if self.Turbo then self.Turbo:Stop() end
	if self.Blower then self.Blower:Stop() end
	if self.BlowerWhine then self.BlowerWhine:Stop() end

	if hasTurbo then
		self.Turbo = CreateSound(self, self.snd_spool or "simulated_vehicles/turbo_spin.wav")
	end

	if hasSuper then
		self.Blower = CreateSound(self, self.snd_bloweroff or "simulated_vehicles/blower_spin.wav")
		self.BlowerWhine = CreateSound(self, self.snd_bloweron or "simulated_vehicles/blower_gearwhine.wav")
	end
end

function ENT:TriggerBackfire(damaged)
	local ct = CurTime()
	if (self._nextBackfire or 0) > ct then return end
	self._nextBackfire = ct + (damaged and math.Rand(0.35, 0.8) or 0.25)

	net.Start("simfphys_backfire")
		net.WriteEntity(self)
		net.WriteBool(tobool(damaged))
	net.Broadcast()
end

function ENT:ToggleEngineRequest()
	if self:EngineActive() then
		self:StopEngine()
		return
	end

	local timerName = "simfphys_crank_" .. self:EntIndex()
	if timer.Exists(timerName) then
		timer.Remove(timerName)
		if self.StarterSnd then
			self.StarterSnd:Stop()
			self.StarterSnd = nil
		end
		return
	end

	-- Полностью севший или снятый аккумулятор
	if self:GetBattery() < 5 then
		self:EmitSound("weapons/pistol/pistol_empty.wav", 65, 95)
		return
	end

	-- Слабый заряд (< 16%): стартер щёлкает и просаживает остаток
	if self:GetBattery() < 16 then
		self:EmitSound(self.snd_starter_bad or "vehicles/v8/v8_stop1.wav", 70, 90)
		self:SetBattery(math.max(self:GetBattery() - 2, 5))
		return
	end

	if not self:CanStartEngine() then
		self:EmitSound(self.snd_starter_bad or "vehicles/v8/v8_stop1.wav", 70, 95)
		return
	end

	local rawDel = tonumber(self.start_del)
	local crankDelay = rawDel and math.max(0.15, rawDel > 0 and (rawDel * 0.45) or 0.2) or 0.45

	-- Повреждённый кузов/мотор увеличивает время схватывания стартера
	if self.startdelay then
		crankDelay = crankDelay + tonumber(self.startdelay)
	elseif self:GetEngineHP() < 50 then
		crankDelay = crankDelay + (50 - self:GetEngineHP()) * 0.03
	end

	local startSnd = self.snd_start or self.snd_starter or "vehicles/v8/v8_start_loop1.wav"
	self.StarterSnd = CreateSound(self, startSnd)
	self.StarterSnd:SetSoundLevel(75)
	self.StarterSnd:PlayEx(0.85, 100)

	if crankDelay <= 0.16 then
		if self.StarterSnd then
			self.StarterSnd:Stop()
			self.StarterSnd = nil
		end
		self:StartEngine()
		return
	end

	timer.Create(timerName, crankDelay, 1, function()
		if not IsValid(self) then return end

		if self.StarterSnd then
			self.StarterSnd:Stop()
			self.StarterSnd = nil
		end

		if not IsValid(self:GetDriver()) or not self:CanStartEngine() then
			if self.snd_starter_bad then
				self:EmitSound(self.snd_starter_bad, 70, 100)
			end
			return
		end

		-- Успешный запуск тратит 1% пускового тока
		self:SetBattery(math.max(self:GetBattery() - 1, 5))
		self:StartEngine()
	end)
end

function ENT:StartEngine()
	if self:EngineActive() then return end
	if not self:CanStartEngine() then return end

	timer.Remove("simfphys_crank_" .. self:EntIndex())
	if self.StarterSnd then
		self.StarterSnd:Stop()
		self.StarterSnd = nil
	end

	if isstring(self.snd_starter_good) and self.snd_starter_good ~= "" then
		self:EmitSound(self.snd_starter_good, 75, 100)
	end

	self.EngineIsOn = 1
	self.EngineRPM = math.max(self:GetIdleRPM(), 600)
	self:SetFlyWheelRPM(self.EngineRPM)
	self:SetActive(true)
end

function ENT:StopEngine()
	timer.Remove("simfphys_crank_" .. self:EntIndex())
	if self.StarterSnd then
		self.StarterSnd:Stop()
		self.StarterSnd = nil
	end

	if self:EngineActive() then
		if self.Turbo then self.Turbo:Stop() end
		if self.Blower then self.Blower:Stop() end
		if self.BlowerWhine then self.BlowerWhine:Stop() end
	end

	self.EngineIsOn = 0
	self.EngineRPM = 0
	self.EngineTorque = 0
	self:SetFlyWheelRPM(0)
	self:SetIsCruiseModeOn(false)
	self:SetFuelUse(0)
end

function ENT:ForceGear(gearNum)
	if not istable(self.Gears) then return end
	local clamped = math.Clamp(math.floor(tonumber(gearNum) or 2), 1, #self.Gears)
	self.CurrentGear = clamped
	self:SetGear(clamped)
	self.GearRatio = (self.Gears[clamped] or 0) * self:GetDifferentialGear()
end

--[[---------------------------------------------------------------------------
	Главный тик симуляции автомобиля
---------------------------------------------------------------------------]]
function ENT:SimulateVehicle(ct)
	local driver = IsValid(self.DriverSeat) and self.DriverSeat:GetDriver() or NULL

	if driver ~= self:GetDriver() then
		self:SetDriver(driver)
		self:OnDriverChanged(driver)
	end

	-- Покраска зависимых навесных деталей при смене цвета кузова
	local col = self:GetColor()
	local colorHash = col.r * 256 * 256 + col.g * 256 + col.b
	if self._lastColorHash ~= colorHash then
		self._lastColorHash = colorHash
		if istable(self.ColorableProps) then
			for _, prop in pairs(self.ColorableProps) do
				if IsValid(prop) then
					prop:SetColor(col)
				end
			end
		end
	end

	self:ReadControlState(driver, ct)
	self:SimulateBatteryAndTemp(ct)

	if self:EngineActive() then
		if not self:CanStartEngine() then
			self:StopEngine()
		end
	end

	local phys = self:GetPhysicsObject()
	if not IsValid(phys) then return end

	local fAng = self:LocalToWorldAngles(self.VehicleData.LocalAngForward or angle_zero)
	local rAng = self:LocalToWorldAngles(self.VehicleData.LocalAngRight or Angle(0, -90, 0))
	local forward = fAng:Forward()
	local right = rAng:Forward()
	local up = self:GetUp()
	local vel = self:GetVelocity()

	self.ForwardSpeed = vel:Dot(forward)

	self:SimulateSteering(forward, right, up)
	self:SimulateDrivetrain(ct)
	self:SimulateWheels(ct, phys, forward, right, up, vel)
	self:SimulateAirControl(phys, forward, right)
	self:UpdatePoseParameters()
end

function ENT:SimulateBatteryAndTemp(ct)
	if (self._nextSysTick or 0) > ct then return end
	self._nextSysTick = ct + 1

	local bat = self:GetBattery()
	local ehp = self:GetEngineHP()
	local temp = self:GetEngineTemp()

	if self:EngineActive() then
		-- Генератор заряжает установленный АКБ при целом моторе
		if bat >= 5 and bat < 100 and ehp > 25 then
			self._batChargeAcc = (self._batChargeAcc or 0) + 1
			if self._batChargeAcc >= 6 then
				self._batChargeAcc = 0
				self:SetBattery(bat + 1)
			end
		end

		-- Рабочая температура растёт под нагрузкой и при повреждённом моторе/кузове
		local rpmFrac = math.Clamp(self.EngineRPM / math.max(self:GetLimitRPM(), 1000), 0, 1)
		local targetTemp = 54 + rpmFrac * 24 + self:GetThrottle() * 10
		if ehp < 45 then
			targetTemp = targetTemp + (45 - ehp) * 0.7
		end
		if self:GetHull() < 0.45 then
			targetTemp = targetTemp + 15
		end

		if temp < targetTemp then
			self:SetEngineTemp(math.min(temp + (rpmFrac > 0.75 and 2 or 1), targetTemp))
		elseif temp > targetTemp then
			self:SetEngineTemp(math.max(temp - 1, targetTemp))
		end

		-- Критический перегрев постепенно изнашивает двигатель
		if temp >= 98 then
			self._overheatAcc = (self._overheatAcc or 0) + 1
			if self._overheatAcc >= 4 then
				self._overheatAcc = 0
				self:SetEngineHP(ehp - 1)
			end
		end
	else
		-- При заглушенном моторе включённые фары/люстра постепенно сажают АКБ
		local consumers = (self:GetLightsEnabled() and 1 or 0)
			+ (self:GetLampsEnabled() > 0 and 1 or 0)
			+ (self:GetEMSEnabled() > 0 and 2 or 0)
			+ (self:GetFogLightsEnabled() and 1 or 0)

		if consumers > 0 and bat > 5 then
			self._batDrainAcc = (self._batDrainAcc or 0) + consumers
			if self._batDrainAcc >= 25 then
				self._batDrainAcc = 0
				local newBat = math.max(bat - 1, 5)
				self:SetBattery(newBat)

				if newBat < 16 then
					self:SetLightsEnabled(false)
					self:SetLampsEnabled(0)
					self:SetFogLightsEnabled(false)
					self:SetEMSEnabled(0)
					if self.ems then self.ems:Stop() end
				end
			end
		end

		-- Остывание заглушенного двигателя до уличной температуры
		if temp > 20 then
			self:SetEngineTemp(math.max(temp - 1, 20))
		end
	end
end

function ENT:SimulateSteering(forward, right, up)
	local steerMax = (self.VehicleData and self.VehicleData.steerangle) or 35
	local speedKmh = math.abs(self.ForwardSpeed) * 0.06858
	local speedFade = math.Clamp(speedKmh / 110, 0, 0.65)
	local maxAng = steerMax * (1 - speedFade)

	local leftIn = math.max(self.PressedKeys["A"] or 0, self.PressedKeys["joystick_steer_left"] or 0)
	local rightIn = math.max(self.PressedKeys["D"] or 0, self.PressedKeys["joystick_steer_right"] or 0)
	local desired = (rightIn - leftIn) * maxAng

	-- Контрруление для стабилизации заноса на скорости
	if math.abs(self.ForwardSpeed) > 180 and rightIn == 0 and leftIn == 0 then
		local slipAng = math.Clamp(self:GetVelocity():GetNormalized():Dot(right) * 20, -maxAng * 0.5, maxAng * 0.5)
		desired = slipAng
	end

	local rate = math.Clamp((self:GetSteerSpeed() or 4) * 2.5 * FrameTime() * 12, 0.05, 1)
	self.SmoothAng = self.SmoothAng + (desired - self.SmoothAng) * rate
	self.Steer = self.SmoothAng

	local normSteer = steerMax > 0 and math.Clamp(self.SmoothAng / steerMax, -1, 1) or 0
	self:SetVehicleSteer(normSteer)

	if self.CustomWheels then
		if IsValid(self.SteerMaster) then
			local mAng = self:LocalToWorldAngles(Angle(0, -self.SmoothAng, 0))
			self.SteerMaster:SetPos(self:GetPos())
			self.SteerMaster:SetAngles(mAng)
		end
		if IsValid(self.SteerMaster2) then
			local mAng2 = self:LocalToWorldAngles(Angle(0, self.SmoothAng, 0))
			self.SteerMaster2:SetPos(self:GetPos())
			self.SteerMaster2:SetAngles(mAng2)
		end
	end
end

function ENT:SimulateDrivetrain(ct)
	local gears = self.Gears
	local numGears = #gears
	local idleRPM = math.max(self:GetIdleRPM(), 400)
	local limitRPM = math.max(self:GetLimitRPM(), idleRPM + 1000)
	local powerStart = math.Clamp(self:GetPowerBandStart(), idleRPM, limitRPM - 200)
	local powerEnd = math.Clamp(self:GetPowerBandEnd(), powerStart + 100, limitRPM)
	local diff = self:GetDifferentialGear()

	local isAuto = self._driverAutoTrans ~= false
	local wIn = math.max(self.PressedKeys["W"] or 0, self.PressedKeys["joystick_throttle"] or 0)
	local sIn = math.max(self.PressedKeys["S"] or 0, self.PressedKeys["joystick_brake"] or 0)
	local wotMul = self.PressedKeys["Shift"] and 1 or 0.72
	local manualClutch = (self.PressedKeys["Alt"] and 1) or (self.PressedKeys["joystick_clutch"] or 0)
	local hBrakeIn = self.PressedKeys["Space"] or (self.PressedKeys["joystick_handbrake"] or 0) > 0

	self:SetHandBrakeEnabled(hBrakeIn)

	local throttleInput = 0
	local brakeInput = 0

	if isAuto then
		-- В автомате: W едет вперёд, S тормозит или включает задний ход после остановки
		if self.CurrentGear == 1 then
			if wIn > 0 and self.ForwardSpeed > -60 then
				self.CurrentGear = math.min(3, numGears)
			elseif sIn > 0 then
				throttleInput = sIn * wotMul
			else
				brakeInput = wIn
			end
		else
			if sIn > 0 and self.ForwardSpeed < 45 and wIn == 0 then
				self.CurrentGear = 1
				throttleInput = sIn * wotMul
			else
				throttleInput = wIn * wotMul
				brakeInput = sIn
			end
		end

		if not self:EngineActive() then
			throttleInput = 0
		elseif throttleInput > 0 and self.CurrentGear == 2 and numGears >= 3 then
			self.CurrentGear = 3
		end
	else
		throttleInput = wIn * wotMul
		brakeInput = sIn

		-- Переключение передач мышью / кнопками в механическом режиме
		local gUp = math.max(self.PressedKeys["M1"] or 0, self.PressedKeys["joystick_gearup"] or 0)
		local gDn = math.max(self.PressedKeys["M2"] or 0, self.PressedKeys["joystick_geardown"] or 0)

		if gUp > 0 and (self._prevGUp or 0) == 0 and ct >= self.NextShift then
			self.CurrentGear = math.min(self.CurrentGear + 1, numGears)
			self.NextShift = ct + 0.2
		elseif gDn > 0 and (self._prevGDn or 0) == 0 and ct >= self.NextShift then
			self.CurrentGear = math.max(self.CurrentGear - 1, 1)
			self.NextShift = ct + 0.2
		end

		self._prevGUp = gUp
		self._prevGDn = gDn
	end

	-- Круиз-контроль удерживает скорость, сбрасывается тормозом или ручником
	if self:GetIsCruiseModeOn() then
		if brakeInput > 0 or hBrakeIn or not self:EngineActive() or self.CurrentGear <= 2 then
			self:SetIsCruiseModeOn(false)
		else
			local err = (self.cc_speed - self.ForwardSpeed) / 180
			throttleInput = math.Clamp(err, 0, 1)
		end
	end

	if not self:EngineActive() then
		throttleInput = 0
	end

	self:SetThrottle(throttleInput)
	self.Brake = brakeInput
	self:SetIsBraking(brakeInput > 0.05)

	-- Автоматическое переключение ступеней вверх/вниз
	if isAuto and self:EngineActive() and self.CurrentGear >= 3 and ct >= self.NextShift then
		local shiftUpRPM = powerEnd + (limitRPM - powerEnd) * (self.PressedKeys["Shift"] and 0.65 or 0.2)
		local shiftDnRPM = math.max(idleRPM + 350, powerStart * 0.85)

		if self.EngineRPM > shiftUpRPM and self.CurrentGear < numGears and self.DriveWheelsOnGround > 0 then
			self.CurrentGear = self.CurrentGear + 1
			self.NextShift = ct + 0.35
			self.AutoClutch = 1
		elseif self.EngineRPM < shiftDnRPM and self.CurrentGear > 3 then
			self.CurrentGear = self.CurrentGear - 1
			self.NextShift = ct + 0.35
			self.AutoClutch = 1
		elseif math.abs(self.ForwardSpeed) < 25 and throttleInput == 0 then
			self.CurrentGear = 3
		end
	end

	self.CurrentGear = math.Clamp(self.CurrentGear, 1, numGears)
	if self:GetGear() ~= self.CurrentGear then
		self:SetGear(self.CurrentGear)
	end

	local rawRatio = gears[self.CurrentGear] or 0
	self.GearRatio = rawRatio * diff

	-- Сцепление и гидротрансформатор АКПП (на холостом ходу размыкает тягу, при нажатии газа передаёт момент с места)
	self.AutoClutch = math.Approach(self.AutoClutch, 0, FrameTime() * 5)
	local idleDisengage = (isAuto or self:GetDoNotStall()) and throttleInput < 0.05 and math.Clamp(1 - math.abs(self.ForwardSpeed) / 35, 0, 1) or 0
	local clutchVal = (self.CurrentGear == 2) and 1 or math.Clamp(math.max(manualClutch, self.AutoClutch, idleDisengage), 0, 1)
	self:SetClutch(math.Round(clutchVal))

	if not self:EngineActive() then
		self.EngineTorque = 0
		self.EngineRPM = math.Approach(self.EngineRPM, 0, FrameTime() * 2500)
		self:SetFlyWheelRPM(math.Round(self.EngineRPM))
		self:SetFuelUse(0)
		return
	end

	-- Обороты колеса -> обороты маховика
	local wheelRad = math.max(self.FrontWheelRadius or 16, self.RearWheelRadius or 16)
	local wheelCircum = 2 * math.pi * wheelRad
	local wheelRPMFromSpeed = wheelCircum > 0 and ((self.ForwardSpeed * 60) / wheelCircum) or 0
	local coupledRPM = math.abs(self.GearRatio) > 0.0001 and math.abs(wheelRPMFromSpeed / self.GearRatio) or idleRPM
	local freeRPM = idleRPM + throttleInput * (limitRPM - idleRPM)

	-- Гидротрансформатор позволяет мотору выйти в рабочую полку момента при старте с места
	local converterFloor = (isAuto or self:GetDoNotStall())
		and Lerp(throttleInput, idleRPM, math.max(powerStart, idleRPM + 900))
		or (idleRPM * 0.4)

	local targetRPM = Lerp(1 - clutchVal, freeRPM, math.max(coupledRPM, converterFloor))

	-- Ограничитель оборотов (отсечка)
	if self:GetRevlimiter() and targetRPM >= limitRPM * 0.98 then
		targetRPM = limitRPM * (0.93 + math.sin(ct * 45) * 0.04)
		if self:GetBackFire() then
			self:TriggerBackfire(false)
		end
	end

	self.EngineRPM = math.Clamp(Lerp(FrameTime() * 10, self.EngineRPM, targetRPM), 0, limitRPM)

	-- Глохнет на механике при брошенном сцеплении и зажатом тормозе
	if not isAuto and not self:GetDoNotStall() and self.CurrentGear ~= 2 and clutchVal < 0.2 and self.EngineRPM < idleRPM * 0.45 and brakeInput > 0.5 then
		self:StopEngine()
		return
	end

	self:SetFlyWheelRPM(math.Round(self.EngineRPM))

	-- Наддув (турбо и механический нагнетатель)
	local rpmNorm = math.Clamp((self.EngineRPM - idleRPM) / math.max(limitRPM - idleRPM, 1), 0, 1)
	local boostMul = 1

	if self:GetTurboCharged() then
		local prevTurbo = self.SmoothTurbo
		self.SmoothTurbo = Lerp(FrameTime() * 4, self.SmoothTurbo, throttleInput * rpmNorm)
		boostMul = boostMul + self.SmoothTurbo * 0.3
		if self.Turbo then
			if self.SmoothTurbo > 0.05 then
				if not self.Turbo:IsPlaying() then self.Turbo:PlayEx(0, 100) end
				self.Turbo:ChangeVolume(math.Clamp(self.SmoothTurbo * 0.65, 0, 0.8), 0.05)
				self.Turbo:ChangePitch(math.Clamp(80 + self.SmoothTurbo * 90, 70, 200), 0.05)
			else
				self.Turbo:Stop()
			end
		end
		if prevTurbo > 0.55 and throttleInput < 0.1 and (self._nextBlowOff or 0) <= ct then
			self._nextBlowOff = ct + 0.6
			self:EmitSound(self.snd_blowoff or "simulated_vehicles/turbo_blowoff.ogg", 70, 100)
		end
	end

	if self:GetSuperCharged() then
		self.SmoothBlower = Lerp(FrameTime() * 8, self.SmoothBlower, rpmNorm)
		boostMul = boostMul + self.SmoothBlower * 0.48
		if self.BlowerWhine then
			if not self.BlowerWhine:IsPlaying() then self.BlowerWhine:PlayEx(0, 100) end
			self.BlowerWhine:ChangeVolume(math.Clamp(self.SmoothBlower * throttleInput * 0.5, 0, 0.7), 0.05)
			self.BlowerWhine:ChangePitch(math.Clamp(75 + self.SmoothBlower * 130, 70, 220), 0.05)
		end
	end

	-- Кривая крутящего момента с учётом износа мотора EHP
	local bandCurve
	if self.EngineRPM < powerStart then
		bandCurve = Lerp(math.Clamp((self.EngineRPM - idleRPM) / math.max(powerStart - idleRPM, 1), 0, 1), 0.55, 1)
	elseif self.EngineRPM <= powerEnd then
		bandCurve = 1
	else
		bandCurve = Lerp(math.Clamp((self.EngineRPM - powerEnd) / math.max(limitRPM - powerEnd, 1), 0, 1), 1, 0.65)
	end

	local healthFactor = math.Clamp(0.35 + (self:GetEngineHP() / 100) * 0.65, 0.2, 1)
	local rawTorque = self:GetMaxTorque() * bandCurve * boostMul * self:GetEfficiency() * healthFactor

	if self.CurrentGear == 2 then
		self.EngineTorque = 0
	else
		local sign = self.GearRatio >= 0 and 1 or -1
		local gearAmp = math.Clamp(math.abs(self.GearRatio) * 18, 0.6, 4.2)
		local engineBraking = -0.12 * rawTorque * rpmNorm * (self.ForwardSpeed >= 0 and 1 or -1)
		self.EngineTorque = (throttleInput * rawTorque * gearAmp * sign + (1 - throttleInput) * engineBraking) * (1 - clutchVal)
	end

	-- Расход топлива (литры в секунду с масштабом simfphys.FuelMul)
	if simfphys.Fuel and self:GetFuelType() ~= FUELTYPE_NONE then
		local baseRate = (0.00025 + throttleInput * 0.0018 * (0.4 + rpmNorm * 0.6)) * (self:GetMaxTorque() / 150)
		local usePerSec = baseRate * (tonumber(simfphys.FuelMul) or 50) * 0.06
		self:SetFuelUse(usePerSec)

		local newFuel = math.max(self:GetFuel() - usePerSec * FrameTime(), 0)
		self:SetFuel(newFuel)

		if newFuel <= 0 then
			self:StopEngine()
		end
	else
		self:SetFuelUse(0)
	end
end

function ENT:SimulateWheels(ct, bodyPhys, forward, right, up, bodyVel)
	if not istable(self.Wheels) or #self.Wheels == 0 then return end

	local bias = math.Clamp(self:GetPowerDistribution(), -1, 1) -- -1 передний, 0 полный, 1 задний
	local frontShare = math.Clamp(0.5 - bias * 0.5, 0, 1)
	local rearShare = math.Clamp(0.5 + bias * 0.5, 0, 1)
	self.FrontWheelPowered = frontShare > 0.01
	self.RearWheelPowered = rearShare > 0.01

	local maxGrip = math.max(self:GetMaxTraction(), 5)
	local tracBias = self:GetTractionBias()
	local brakePow = self:GetBrakePower()
	local hBrakeOn = self:GetHandBrakeEnabled()
	local dt = FrameTime()
	local filter = self.VehicleData.filter or {self}

	local rearCount = math.max(#self.Wheels - 2, 2)
	local wheelCount = math.max(#self.Wheels, 4)
	local bodyMass = IsValid(bodyPhys) and bodyPhys:GetMass() or 1125
	local isParkedIdle = not IsValid(self:GetDriver()) and not self:EngineActive()
	local throttleNow = self:GetThrottle()
	local driveGrounded = 0

	for i = 1, #self.Wheels do
		local w = self.Wheels[i]
		if IsValid(w) then
			local wPhys = w:GetPhysicsObject()
			local wPos = w:GetPos()
			local rad = w.Radius or ((i <= 2) and self.FrontWheelRadius or self.RearWheelRadius) or 16
			local isFront = (i <= 2)

			local tr = util.TraceLine({
				start = wPos,
				endpos = wPos - up * (rad + 10),
				filter = filter,
				mask = MASK_SOLID,
			})

			local onGround = tr.Hit and 1 or 0
			local surfName = tr.Hit and string.lower(util.GetSurfacePropName(tr.SurfaceProps) or "concrete") or "concrete"
			local surfKey = SURFACE_CONVARS[surfName]
			local surfMul = (surfKey and simfphys.TractionData and simfphys.TractionData[surfKey]) or 1

			if w.RainDetected then
				surfMul = surfMul * 0.82
			end

			local damagedTire = w:GetDamaged()
			if damagedTire then
				surfMul = surfMul * 0.42
			end

			w:SetOnGround(onGround)
			w:SetSurfaceMaterial(surfName)
			self.VehicleData["onGround_" .. i] = onGround
			self.VehicleData["SurfaceMul_" .. i] = surfMul

			local wVel = IsValid(wPhys) and wPhys:GetVelocity() or bodyVel
			local steerRad = isFront and math.rad(-self.SmoothAng) or (self.SteerRear and math.rad(self.SmoothAng) or 0)
			local cosS, sinS = math.cos(steerRad), math.sin(steerRad)
			local wForward = (forward * cosS - right * sinS):GetNormalized()
			local wRight = (right * cosS + forward * sinS):GetNormalized()

			local fwdSpd = wVel:Dot(wForward)
			local latSpd = wVel:Dot(wRight)
			w:SetSpeed(fwdSpd)

			if onGround == 1 then
				if (isFront and frontShare > 0) or (not isFront and rearShare > 0) then
					driveGrounded = driveGrounded + 1
				end

				local wheelGrip = maxGrip * (isFront and (1 + tracBias) or (1 - tracBias)) * surfMul
				local wMass = math.max(IsValid(wPhys) and wPhys:GetMass() or 35, 5)
				-- Критический предел импульса на колесо за один тик (не более 65% импульса самого колеса -> 0% перелёта через ноль)
				local maxStopUnits = (wMass * 0.65) / 185

				-- Продольное усилие в единицах сцепления (совместимо с масштабом VPhysics 185)
				local share = isFront and (frontShare * 0.5) or (rearShare / rearCount)
				local driveUnits = self.EngineTorque * share * 0.42

				local brakeUnits = 0
				if self.Brake > 0 then
					local bCap = math.min(self.Brake * brakePow * surfMul, math.abs(fwdSpd) * maxStopUnits)
					brakeUnits = math.Clamp(-fwdSpd * 0.35, -bCap, bCap)
				end
				if (not isFront or isParkedIdle) and hBrakeOn then
					local hbCap = math.min(brakePow * 1.35 * surfMul, math.abs(fwdSpd) * maxStopUnits)
					brakeUnits = brakeUnits + math.Clamp(-fwdSpd * 0.5, -hbCap, hbCap)
				elseif throttleNow < 0.02 and math.abs(driveUnits) < 0.5 then
					-- Естественное сопротивление качению при отпущенном газе
					local rollCap = math.min(1.5 * surfMul, math.abs(fwdSpd) * maxStopUnits * 0.35)
					brakeUnits = brakeUnits + math.Clamp(-fwdSpd * 0.04, -rollCap, rollCap)
				end

				local maxBrakeStop = math.abs(fwdSpd) * maxStopUnits
				brakeUnits = math.Clamp(brakeUnits, -maxBrakeStop, maxBrakeStop)

				local longUnits = driveUnits + brakeUnits
				local maxLatStop = math.abs(latSpd) * maxStopUnits
				local latDemand = math.min(math.abs(latSpd) * 0.45, wheelGrip, maxLatStop)
				local demandLen = math.sqrt(latDemand * latDemand + longUnits * longUnits)
				local gripLossRaw = math.max(demandLen - wheelGrip, 0)
				local gripRem = math.min(math.max(wheelGrip - gripLossRaw, math.min(math.abs(latSpd) / 25, wheelGrip)), maxLatStop)

				local signLong = (longUnits > 0 and 1) or (longUnits < 0 and -1) or 0
				local netForward = longUnits - gripLossRaw * signLong
				local netLat = -math.Clamp(latSpd * 0.45, -gripRem, gripRem)

				-- Импульс VPhysics (ApplyForceCenter / ApplyForceOffset в Source принимает импульс за тик)
				local impulseVec = (wForward * netForward + wRight * netLat) * 185
				if IsValid(wPhys) then
					wPhys:ApplyForceCenter(impulseVec)
				end
				bodyPhys:ApplyForceOffset(impulseVec * 0.15, wPos)

				local gripLossNorm = math.Clamp(gripLossRaw / math.max(wheelGrip, 1), 0, 1)
				w:SetGripLoss(gripLossNorm)
				w:SetSkidSound(math.Clamp((gripLossNorm * 180) + (math.abs(latSpd) > 140 and (math.abs(latSpd) - 140) * 0.5 or 0), 0, 255))

				-- Удержание стоящей машины при поднятом ручнике или зажатом тормозе
				if (hBrakeOn or self.Brake > 0.5) and math.abs(fwdSpd) < 22 and math.abs(driveUnits) < 1 and IsValid(wPhys) then
					wPhys:AddAngleVelocity(-wPhys:GetAngleVelocity() * 0.75)
				end
			else
				w:SetGripLoss(0)
				w:SetSkidSound(0)
			end

			-- Визуальное вращение колеса (GhostWheels или poseparameter)
			if rad > 0 then
				local effRad = damagedTire and (w.dRadius and (rad - w.dRadius) or (rad * 0.72)) or rad
				local degStep = ((fwdSpd * dt) / math.max(effRad, 4)) * 57.2958
				self.VehicleData["spin_" .. i] = ((self.VehicleData["spin_" .. i] or 0) + degStep) % 360

				if self.CustomWheels then
					local ghost = self.GhostWheels and self.GhostWheels[i]
					if IsValid(ghost) then
						local gAng = ghost:GetAngles()
						local offAng = isFront and self.CustomWheelAngleOffset or (self.CustomWheelAngleOffset_R or self.CustomWheelAngleOffset)
						local axleDir = ghost:LocalToWorldAngles(offAng):Forward()
						local isRight = (i == 2 or i == 4 or i == 6)
						gAng:RotateAroundAxis(axleDir, isRight and degStep or -degStep)
						ghost:SetAngles(gAng)
					end
				end
			end
		end
	end

	self.DriveWheelsOnGround = driveGrounded

	-- Стабилизация припаркованного авто без водителя и с выключенным мотором (исключает самопроизвольное скольжение)
	if isParkedIdle and driveGrounded > 0 and IsValid(bodyPhys) and not (isfunction(self.IsPlayerHolding) and self:IsPlayerHolding()) then
		local horizSqr = bodyVel.x * bodyVel.x + bodyVel.y * bodyVel.y
		if horizSqr < (28 * 28) and math.abs(bodyVel.z) < 25 then
			local damp = horizSqr < 4 and 0 or 0.55
			bodyPhys:SetVelocity(Vector(bodyVel.x * damp, bodyVel.y * damp, bodyVel.z))
			bodyPhys:AddAngleVelocity(-bodyPhys:GetAngleVelocity() * (horizSqr < 4 and 0.9 or 0.5))

			for i = 1, #self.Wheels do
				local w = self.Wheels[i]
				local wPhys = IsValid(w) and w:GetPhysicsObject()
				if IsValid(wPhys) then
					local wv = wPhys:GetVelocity()
					wPhys:SetVelocity(Vector(wv.x * damp, wv.y * damp, wv.z))
					wPhys:AddAngleVelocity(-wPhys:GetAngleVelocity() * (horizSqr < 4 and 0.95 or 0.7))
				end
			end
		end
	end
end

function ENT:SimulateAirControl(bodyPhys, forward, right)
	if self.DriveWheelsOnGround > 0 then return end

	local aPitch = (self.PressedKeys["aW"] or 0) - (self.PressedKeys["aS"] or 0)
	local aRoll = (self.PressedKeys["aD"] or 0) - (self.PressedKeys["aA"] or 0)
	if aPitch == 0 and aRoll == 0 then return end

	local angImp = (right * aPitch * 18 + forward * aRoll * 18) * FrameTime()
	bodyPhys:AddAngleVelocity(bodyPhys:WorldToLocalVector(angImp))
end

function ENT:UpdatePoseParameters()
	-- Обновление высоты и вращения встроенных колёс (если не CustomWheels)
	if not self.CustomWheels and istable(self.Wheels) then
		local steerMax = (self.VehicleData and self.VehicleData.steerangle) or 35
		self:SetPoseParameter("vehicle_steer", steerMax > 0 and (-self.SmoothAng / steerMax) or 0)

		for i = 1, 4 do
			local w = self.Wheels[i]
			local spinName = self.VehicleData["pp_spin_" .. i]
			if IsValid(w) and spinName then
				self:SetPoseParameter(spinName, self.VehicleData["spin_" .. i] or 0)
			end
		end
	end

	-- Выдвижные фары (например, RX-7 FD3S / Supra MK3)
	if istable(self.LightsPP) then
		local open = (self:GetLightsEnabled() or self:GetLampsEnabled() > 0) and 1 or 0
		local cur = self._lightsPPVal or 0
		self._lightsPPVal = math.Approach(cur, open, FrameTime() * 3)
		self:SetPoseParameter(self.LightsPP.name or "popups", self._lightsPPVal)
	end
end
