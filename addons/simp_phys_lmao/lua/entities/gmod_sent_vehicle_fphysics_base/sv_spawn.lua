--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Инициализация, подвеска, колёса, сиденья, багажник и замки - сервер

	Отвечает за:
	  - NW2-состояния авто (кузов, двигатель, АКБ, температура, топливо);
	  - сборку физмодели, центра масс, подвески (4 и 6 колёс, мото CustomGostsW);
	  - места водителя и пассажиров (pPodIndex в NW2, MotoHoldType -> pPodAnim);
	  - багажник McINV (self.inv и Space из поля Trunk спавнлиста);
	  - замки (IsVehicleLocked + self.IsUnLocked для SWEP keys), GetDriverSeatPos
	    для ключей/отмычки/тарана и посадку задержанных в наручниках;
	  - корректную очистку звуков, таймеров и дочерних сущностей при удалении.
---------------------------------------------------------------------------]]

local POD_MODEL = "models/nova/airboat_seat.mdl"
local POD_SCRIPT = "scripts/vehicles/prisoner_pod.txt"
local MASS_PLATE = "models/hunter/plates/plate.mdl"
local DEFAULT_TIRE = "models/props_vehicles/tire001c_car.mdl"

local TRUNK_USE_DIST = 100 * 100
local TRUNK_AIM_DIST = 60 * 60
local DRAG_LOAD_DIST = 250 * 250

--[[---------------------------------------------------------------------------
	Методы состояния (парные к геттерам в shared.lua)
---------------------------------------------------------------------------]]
function ENT:SetBattery(val)
	self:SetNW2Int("Bat", math.Clamp(math.Round(tonumber(val) or 0), 0, 100))
end

function ENT:SetEngineHP(val)
	self:SetNW2Int("EHP", math.Clamp(math.Round(tonumber(val) or 0), 0, 100))
end

function ENT:SetEngineTemp(val)
	self:SetNW2Int("ETP", math.Clamp(math.Round(tonumber(val) or 0), 0, 120))
end

function ENT:SetMaxHealth(val)
	self:SetNW2Float("MaxHealth", math.max(tonumber(val) or 2000, 1))
end

function ENT:SetHullHealth(val)
	self._healthSet = true
	self:SetNW2Float("Health", math.Clamp(tonumber(val) or 0, 0, self:GetMaxHealth()))
end

-- Совместимость со старыми аддонами/вызовами simfphys
function ENT:GetCurHealth()
	return self:GetHullHealth()
end

function ENT:SetCurHealth(val)
	self:SetHullHealth(val)
end

function ENT:SetMaxFuel(val)
	self:SetNW2Float("MaxFuel", math.max(tonumber(val) or 60, 0))
end

function ENT:SetFuel(val)
	self._fuelSet = true
	self:SetNW2Float("Fuel", math.Clamp(tonumber(val) or 0, 0, self:GetMaxFuel()))
end

function ENT:SetFuelUse(val)
	self:SetNW2Float("FuelUse", math.max(tonumber(val) or 0, 0))
end

function ENT:SetFuelType(val)
	self:SetNW2Int("FuelType", math.Clamp(math.floor(tonumber(val) or 1), 0, 3))
end

function ENT:SetFuelPos(pos)
	if isvector(pos) then
		self:SetFuelPortPosition(pos)
	end
end

function ENT:GetEnginePos()
	local localPos = isvector(self.EnginePos) and self.EnginePos or self:OBBCenter()
	return self:LocalToWorld(localPos)
end

function ENT:SetOnSmoke(state)
	self:SetNW2Bool("OnSmoke", tobool(state))
end

function ENT:OnFire()
	return self:GetNW2Bool("OnFire", false)
end

function ENT:SetOnFire(state)
	self:SetNW2Bool("OnFire", tobool(state))
end

function ENT:SetTSInternal(mode)
	self.TSMode = tonumber(mode) or 0
end

function ENT:GetTSInternal()
	return self.TSMode or 0
end

--[[---------------------------------------------------------------------------
	Сброс рабочих полей
---------------------------------------------------------------------------]]
function ENT:ResetVehicleState()
	self:SetGear(2)

	self.EnableSuspension = 0
	self.SmoothAng = 0
	self.Steer = 0
	self.EngineIsOn = 0
	self.EngineTorque = 0
	self.EngineRPM = 0
	self.WheelRPM = 0
	self.CurrentGear = 2
	self.GearRatio = 0
	self.Brake = 0
	self.HandBrake = 1
	self.HandBrakePower = 0
	self.AutoClutch = 0
	self.NextShift = 0
	self.ForwardSpeed = 0
	self.SmoothTurbo = 0
	self.SmoothBlower = 0
	self.cc_speed = 0
	self.HornKeyIsDown = false
	self.LightsState = 0
	self.TSMode = 0

	self.pSeat = self.pSeat or {}
	self.Wheels = self.Wheels or {}
	self.Elastics = self.Elastics or {}
	self.GhostWheels = self.GhostWheels or {}
	self.AttachmentsEnts = self.AttachmentsEnts or {}
	self.ColorableProps = self.ColorableProps or {}
	self.posepositions = self.posepositions or {}
	self.PressedKeys = {}
	self.keys = self.keys or {}
	self.npcinfo = self.npcinfo or {}
	self.sounds = self.sounds or {}
	self.trunklist = self.trunklist or {}

	self:ResetExternalInputs()

	self.VehicleData = {Steer = 0}
	for i = 1, 6 do
		self.VehicleData["spin_" .. i] = 0
		self.VehicleData["SurfaceMul_" .. i] = 1
		self.VehicleData["onGround_" .. i] = 0
	end
end

function ENT:ResetExternalInputs()
	local ext = {
		"joystick_steer_left", "joystick_steer_right", "joystick_brake",
		"joystick_throttle", "joystick_gearup", "joystick_geardown",
		"joystick_handbrake", "joystick_clutch",
		"joystick_air_w", "joystick_air_a", "joystick_air_s", "joystick_air_d",
	}

	for i = 1, #ext do
		self.PressedKeys[ext[i]] = 0
	end

	self.PressedKeys["W"] = 0
	self.PressedKeys["A"] = 0
	self.PressedKeys["S"] = 0
	self.PressedKeys["D"] = 0
	self.PressedKeys["aW"] = 0
	self.PressedKeys["aA"] = 0
	self.PressedKeys["aS"] = 0
	self.PressedKeys["aD"] = 0
	self.PressedKeys["M1"] = 0
	self.PressedKeys["M2"] = 0
	self.PressedKeys["Shift"] = false
	self.PressedKeys["Space"] = false
	self.PressedKeys["Alt"] = false
	self.PressedKeys["Lock"] = false
end

--[[---------------------------------------------------------------------------
	Инициализация сущности
---------------------------------------------------------------------------]]
function ENT:Initialize()
	if GetConVar("gmod_physiterations") and GetConVar("gmod_physiterations"):GetInt() < 4 then
		RunConsoleCommand("gmod_physiterations", "4")
	end

	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetNotSolid(true)
	self:SetUseType(SIMPLE_USE)
	self:AddEFlags(EFL_DONTBLOCKLOS)
	self:AddFlags(FL_OBJECT)

	local phys = self:GetPhysicsObject()
	if not IsValid(phys) then
		ErrorNoHalt("[simfphys] Модель без физмеша: " .. tostring(self:GetModel()) .. "\n")
		self:Remove()
		return
	end

	phys:EnableMotion(false)

	self:ResetVehicleState()

	-- По умолчанию машина открыта (keys проверяет trace.IsUnLocked) и стоит на ручнике
	self.IsUnLocked = true
	self:SetIsVehicleLocked(false)
	self:SetHandBrakeEnabled(true)
	self.PressedKeys["Space"] = true
	self:SetBattery(100)
	self:SetEngineHP(100)
	self:SetEngineTemp(20)

	-- Конфиг из simfphys.SpawnVehicle сливается сразу после Ent:Spawn()
	timer.Simple(0.05, function()
		if IsValid(self) then
			self:InitializeVehicle()
		end
	end)
end

function ENT:PostEntityPaste(ply, ent, createdEntities)
	self:ResetVehicleState()
	self:SetActive(false)
	self:SetDriver(NULL)
	self:SetLightsEnabled(false)
	self:SetLampsEnabled(0)
	self:SetEMSEnabled(0)
	self:SetFogLightsEnabled(false)
	self:SetDriverSeat(NULL)
	self:SetFlyWheelRPM(0)
	self:SetThrottle(0)

	if IsValid(ply) then
		self.EntityOwner = ply
	end
end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

local function computeDriverSeatBasis(self)
	local att1 = self:LookupAttachment("vehicle_driver_eyes")
	local att2 = self:LookupAttachment("vehicle_passenger0_eyes")
	local data1 = att1 and att1 > 0 and self:GetAttachment(att1)
	local data2 = att2 and att2 > 0 and self:GetAttachment(att2)

	local attId = false
	local basePos = self:GetPos()
	local baseAng = self:LocalToWorldAngles(Angle(0, 90, 0))

	if data1 and data1.Pos then
		attId = att1
		basePos = data1.Pos
		baseAng = data1.Ang
	elseif data2 and data2.Pos then
		attId = att2
		basePos = data2.Pos
		baseAng = data2.Ang
	end

	local viewAng = baseAng - Angle(0, 0, tonumber(self.SeatPitch) or 0)
	viewAng:RotateAroundAxis(self:GetUp(), -90 - (tonumber(self.SeatYaw) or 0))

	return attId, basePos, viewAng
end

function ENT:EnsureMembersLoaded()
	if not (istable(self.Gears) and self.Mass) then
		local vname = self:GetSpawn_List()
		if not isstring(vname) or vname == "" then
			vname = self.VehicleName or ""
		end

		local vtable = vname ~= "" and list.Get("simfphys_vehicles")[vname] or nil
		if istable(vtable) and istable(vtable.Members) then
			self.VehicleName = vname
			self.VehicleTable = vtable
			for k, v in pairs(vtable.Members) do
				if self[k] == nil then
					self[k] = v
				end
			end
		end
	end

	self.Mass = tonumber(self.Mass) or 1500
	self.Gears = istable(self.Gears) and self.Gears or {-0.15, 0, 0.15, 0.25, 0.38, 0.52}
	self.SeatOffset = isvector(self.SeatOffset) and self.SeatOffset or Vector(0, 0, 0)
	self.CustomWheelAngleOffset = isangle(self.CustomWheelAngleOffset) and self.CustomWheelAngleOffset or Angle(0, 0, 0)
	self.CustomSuspensionTravel = tonumber(self.CustomSuspensionTravel) or 10
	self.FrontHeight = tonumber(self.FrontHeight) or 8
	self.RearHeight = tonumber(self.RearHeight) or 8
	self.FrontConstant = tonumber(self.FrontConstant) or 35000
	self.RearConstant = tonumber(self.RearConstant) or 35000
	self.FrontDamping = tonumber(self.FrontDamping) or 2000
	self.RearDamping = tonumber(self.RearDamping) or 2000
	self.FrontRelativeDamping = tonumber(self.FrontRelativeDamping) or 1500
	self.RearRelativeDamping = tonumber(self.RearRelativeDamping) or 1500

	return true
end

function ENT:InitializeVehicle()
	if self._simInitialized or not IsValid(self) then return end

	local phys = self:GetPhysicsObject()
	if not IsValid(phys) then return end

	self:EnsureMembersLoaded()

	-- Оптика (позы фар и начальные бодигруппы)
	if isstring(self.LightsTable) then
		local llist = list.Get("simfphys_lights")[self.LightsTable]
		if istable(llist) then
			if llist.PoseParameters then
				self.LightsPP = llist.PoseParameters
			end
			if istable(llist.BodyGroups) and istable(llist.BodyGroups.Off) then
				self:SetBodygroup(llist.BodyGroups.Off[1], llist.BodyGroups.Off[2])
			end
		end
	end

	-- В VPhysics отрицательный DragCoefficient создаёт попутную тягу (разгон вместо сопротивления воздуха)
	local rawDrag = tonumber(self.AirFriction)
	phys:EnableDrag(true)
	phys:SetDragCoefficient((rawDrag and rawDrag > 0) and rawDrag or 1.0)
	phys:SetDamping(0.05, 0.15)
	phys:SetMass(self.Mass * 0.75)

	if isvector(self.Inertia) then
		phys:SetInertia(self.Inertia)
	end

	-- Топливо и кузов (не затираем, если уже выставлены извне)
	local tankSize = tonumber(self.FuelTankSize or self.FuelTanksize) or 65
	local fuelType = tonumber(self.FuelType) or FUELTYPE_PETROL
	self:SetMaxFuel(tankSize)
	if not self._fuelSet then
		self:SetFuel(tankSize)
	end
	self:SetFuelType(fuelType)
	self:SetFuelPortPosition(isvector(self.FuelFillPos) and self.FuelFillPos or vector_origin)

	local maxHP = math.floor(tonumber(self.MaxHealth) or (1000 + phys:GetMass() / 3))
	self:SetMaxHealth(maxHP)
	if not self._healthSet then
		self:SetHullHealth(maxHP)
	end

	-- Багажник инвентаря McINV (по умолчанию 30 кг для авто без явного Trunk, кроме мотоциклов)
	local defaultTrunk = (not self.CustomGostsW and not self.MotoHoldType) and 30 or 0
	local trunkCap = self.Trunk == false and 0 or (tonumber(self.Trunk) or defaultTrunk)
	if trunkCap > 0 then
		self:SetSpace(trunkCap)
		if McINV and isfunction(McINV.NewInventory) and not istable(self.inv) then
			self.inv = McINV.NewInventory()
		end
	else
		self:SetSpace(0)
	end

	-- Сиденье водителя
	local attId, viewPos, viewAng = computeDriverSeatBasis(self)
	local driverSeat = ents.Create("prop_vehicle_prisoner_pod")
	if IsValid(driverSeat) then
		driverSeat:SetMoveType(MOVETYPE_NONE)
		driverSeat:SetModel(POD_MODEL)
		driverSeat:SetKeyValue("vehiclescript", POD_SCRIPT)
		driverSeat:SetKeyValue("limitview", self.LimitView and 1 or 0)
		driverSeat:SetPos(viewPos)
		driverSeat:SetAngles(viewAng)
		driverSeat:SetOwner(self)
		driverSeat:Spawn()
		driverSeat:Activate()

		local offset = self.SeatOffset
		driverSeat:SetPos(
			viewPos
			+ driverSeat:GetUp() * (-34 + offset.z)
			+ driverSeat:GetRight() * offset.y
			+ driverSeat:GetForward() * (-6 + offset.x)
		)

		driverSeat:SetNW2Int("pPodIndex", 1)
		if self.MotoHoldType then
			driverSeat:SetNW2Int("pPodAnim", 2)
		end

		if attId then
			driverSeat:SetParent(self, attId)
		else
			driverSeat:SetParent(self)
		end

		local dPhys = driverSeat:GetPhysicsObject()
		if IsValid(dPhys) then
			dPhys:EnableDrag(false)
			dPhys:EnableMotion(false)
			dPhys:SetMass(1)
		end

		driverSeat.fphysSeat = true
		driverSeat.base = self
		driverSeat.SPHYSchecked = true
		driverSeat.SPHYSBaseEnt = self
		driverSeat.vehiclebase = self
		driverSeat.DoNotDuplicate = true
		driverSeat:SetNotSolid(true)
		driverSeat:SetColor(Color(255, 255, 255, 0))
		driverSeat:SetRenderMode(RENDERMODE_TRANSALPHA)
		driverSeat:DrawShadow(false)

		self:DeleteOnRemove(driverSeat)
		self:SetDriverSeat(driverSeat)
		self.DriverSeat = driverSeat
		simfphys.SetOwner(self.EntityOwner, driverSeat)
	end

	-- Пассажирские сиденья
	if istable(self.PassengerSeats) then
		local podKey = 1
		for i, seatCfg in ipairs(self.PassengerSeats) do
			local pod = ents.Create("prop_vehicle_prisoner_pod")
			if IsValid(pod) then
				pod:SetModel(POD_MODEL)
				pod:SetKeyValue("vehiclescript", POD_SCRIPT)
				pod:SetKeyValue("limitview", 0)
				pod:SetPos(self:LocalToWorld(seatCfg.pos or vector_origin))
				pod:SetAngles(self:LocalToWorldAngles(seatCfg.ang or angle_zero))
				pod:SetOwner(self)
				pod:Spawn()
				pod:Activate()
				pod:SetNotSolid(true)
				pod:SetColor(Color(255, 255, 255, 0))
				pod:SetRenderMode(RENDERMODE_TRANSALPHA)
				pod:DrawShadow(false)

				local pPhys = pod:GetPhysicsObject()
				if IsValid(pPhys) then
					pPhys:EnableMotion(false)
					pPhys:EnableDrag(false)
					pPhys:SetMass(1)
				end

				pod.fphysSeat = true
				pod.base = self
				pod.SPHYSchecked = true
				pod.SPHYSBaseEnt = self
				pod.vehiclebase = self
				pod.exitcheck = seatCfg.exitcheck
				pod.DoNotDuplicate = true

				pod:SetParent(self)
				self:DeleteOnRemove(pod)
				simfphys.SetOwner(self.EntityOwner, pod)

				podKey = podKey + 1
				pod:SetNW2Int("pPodIndex", podKey)

				self.pSeat[i] = pod
			end
		end
	end

	-- Навесные декоративные элементы (мигалки, кенгурятники, спойлеры)
	if istable(self.Attachments) then
		for i, attCfg in ipairs(self.Attachments) do
			if isstring(attCfg.model) and attCfg.model ~= "" then
				local prop = ents.Create("prop_dynamic")
				if IsValid(prop) then
					prop:SetModel(attCfg.model)
					if isstring(attCfg.material) and attCfg.material ~= "" then
						prop:SetMaterial(attCfg.material)
					end
					prop:SetRenderMode(RENDERMODE_TRANSALPHA)
					prop:SetPos(self:LocalToWorld(attCfg.pos or vector_origin))
					prop:SetAngles(self:LocalToWorldAngles(attCfg.ang or angle_zero))
					prop:SetOwner(self)
					prop:Spawn()
					prop:Activate()
					prop:SetNotSolid(true)
					prop:SetParent(self)
					prop.DoNotDuplicate = true

					if attCfg.skin then
						prop:SetSkin(attCfg.skin)
					end
					if istable(attCfg.bodygroups) then
						for bgIdx, bgVal in pairs(attCfg.bodygroups) do
							prop:SetBodygroup(bgIdx, bgVal)
						end
					end
					if attCfg.useVehicleColor then
						self.ColorableProps[i] = prop
						prop:SetColor(self:GetColor())
					elseif attCfg.color then
						prop:SetColor(attCfg.color)
					end

					self:DeleteOnRemove(prop)
					simfphys.SetOwner(self.EntityOwner, prop)
					self.AttachmentsEnts[i] = prop
				end
			end
		end
	end

	self:MeasureAndBuildChassis()
end

--[[---------------------------------------------------------------------------
	Замер геометрии подвески и сборка колёс
---------------------------------------------------------------------------]]
local function getWheelAttachmentPosAng(self, attName, fallbackLocal)
	local id = self:LookupAttachment(attName)
	local data = id and id > 0 and self:GetAttachment(id)
	if data and data.Pos then
		return data.Pos, data.Ang or self:GetAngles()
	end

	return self:LocalToWorld(fallbackLocal), self:GetAngles()
end

function ENT:MeasureAndBuildChassis()
	if self.CustomWheels then
		local fl = isvector(self.CustomWheelPosFL) and self.CustomWheelPosFL or Vector(60, 30, 15)
		local fr = isvector(self.CustomWheelPosFR) and self.CustomWheelPosFR or Vector(60, -30, 15)
		local rl = isvector(self.CustomWheelPosRL) and self.CustomWheelPosRL or Vector(-60, 30, 15)
		local rr = isvector(self.CustomWheelPosRR) and self.CustomWheelPosRR or Vector(-60, -30, 15)

		self.posepositions.Pose0_Pos_FL = self:LocalToWorld(fl)
		self.posepositions.Pose0_Pos_FR = self:LocalToWorld(fr)
		self.posepositions.Pose0_Pos_RL = self:LocalToWorld(rl)
		self.posepositions.Pose0_Pos_RR = self:LocalToWorld(rr)
		self.posepositions.Pose1_Pos_FL = self.posepositions.Pose0_Pos_FL
		self.posepositions.Pose1_Pos_FR = self.posepositions.Pose0_Pos_FR
		self.posepositions.Pose1_Pos_RL = self.posepositions.Pose0_Pos_RL
		self.posepositions.Pose1_Pos_RR = self.posepositions.Pose0_Pos_RR

		self.VehicleData.suspensiontravel_fl = self.FrontHeight
		self.VehicleData.suspensiontravel_fr = self.FrontHeight
		self.VehicleData.suspensiontravel_rl = self.RearHeight
		self.VehicleData.suspensiontravel_rr = self.RearHeight
		self.FrontSuspensionTravel = self.FrontHeight
		self.RearSuspensionTravel = self.RearHeight
		self.VehicleData.steerangle = tonumber(self.CustomSteerAngle) or 35

		self:FinishChassisSetup()
		return
	end

	-- Модели со встроенными колёсами на poseparameter
	self:SetPoseParameter("vehicle_steer", 1)
	self:SetPoseParameter("vehicle_wheel_fl_height", 1)
	self:SetPoseParameter("vehicle_wheel_fr_height", 1)
	self:SetPoseParameter("vehicle_wheel_rl_height", 1)
	self:SetPoseParameter("vehicle_wheel_rr_height", 1)

	timer.Simple(0.05, function()
		if not IsValid(self) then return end

		local fl0, ang0 = getWheelAttachmentPosAng(self, "wheel_fl", Vector(60, 30, 15))
		local fr0 = getWheelAttachmentPosAng(self, "wheel_fr", Vector(60, -30, 15))
		local rl0 = getWheelAttachmentPosAng(self, "wheel_rl", Vector(-60, 30, 15))
		local rr0 = getWheelAttachmentPosAng(self, "wheel_rr", Vector(-60, -30, 15))

		self.posepositions.Pose0_Steerangle = ang0
		self.posepositions.Pose0_Pos_FL = fl0
		self.posepositions.Pose0_Pos_FR = fr0
		self.posepositions.Pose0_Pos_RL = rl0
		self.posepositions.Pose0_Pos_RR = rr0

		self:SetPoseParameter("vehicle_steer", 0)
		self:SetPoseParameter("vehicle_wheel_fl_height", 0)
		self:SetPoseParameter("vehicle_wheel_fr_height", 0)
		self:SetPoseParameter("vehicle_wheel_rl_height", 0)
		self:SetPoseParameter("vehicle_wheel_rr_height", 0)

		timer.Simple(0.05, function()
			if not IsValid(self) then return end

			local fl1, ang1 = getWheelAttachmentPosAng(self, "wheel_fl", Vector(60, 30, 5))
			local fr1 = getWheelAttachmentPosAng(self, "wheel_fr", Vector(60, -30, 5))
			local rl1 = getWheelAttachmentPosAng(self, "wheel_rl", Vector(-60, 30, 5))
			local rr1 = getWheelAttachmentPosAng(self, "wheel_rr", Vector(-60, -30, 5))

			self.posepositions.Pose1_Steerangle = ang1
			self.posepositions.Pose1_Pos_FL = fl1
			self.posepositions.Pose1_Pos_FR = fr1
			self.posepositions.Pose1_Pos_RL = rl1
			self.posepositions.Pose1_Pos_RR = rr1

			local travelFL = math.max(math.Round((fl0 - fl1):Length(), 2), 1)
			local travelFR = math.max(math.Round((fr0 - fr1):Length(), 2), 1)
			local travelRL = math.max(math.Round((rl0 - rl1):Length(), 2), 1)
			local travelRR = math.max(math.Round((rr0 - rr1):Length(), 2), 1)

			self.VehicleData.suspensiontravel_fl = travelFL
			self.VehicleData.suspensiontravel_fr = travelFR
			self.VehicleData.suspensiontravel_rl = travelRL
			self.VehicleData.suspensiontravel_rr = travelRR
			self.FrontSuspensionTravel = travelFL
			self.RearSuspensionTravel = travelRL

			local dU = math.deg(math.acos(math.Clamp(ang0:Up():Dot(ang1:Up()), -1, 1)))
			local dF = math.deg(math.acos(math.Clamp(ang0:Forward():Dot(ang1:Forward()), -1, 1)))
			local dR = math.deg(math.acos(math.Clamp(ang0:Right():Dot(ang1:Right()), -1, 1)))
			local steer = math.max(dU, dF, dR)
			self.VehicleData.steerangle = steer > 1 and steer or 35

			self:FinishChassisSetup()
		end)
	end)
end

function ENT:FinishChassisSetup()
	if not IsValid(self) then return end

	local pFL = self.posepositions.Pose0_Pos_FL
	local pFR = self.posepositions.Pose0_Pos_FR
	local pRL = self.posepositions.Pose0_Pos_RL
	local pRR = self.posepositions.Pose0_Pos_RR

	local forwardLocal = self:WorldToLocalAngles(((pFL + pFR) * 0.5 - (pRL + pRR) * 0.5):Angle())
	forwardLocal.p = 0
	forwardLocal.r = 0
	self.VehicleData.LocalAngForward = forwardLocal

	local rightLocal = Angle(0, forwardLocal.y - 90, 0)
	rightLocal:Normalize()
	self.VehicleData.LocalAngRight = rightLocal

	self.VehicleData.pp_spin_1 = "vehicle_wheel_fl_spin"
	self.VehicleData.pp_spin_2 = "vehicle_wheel_fr_spin"
	self.VehicleData.pp_spin_3 = "vehicle_wheel_rl_spin"
	self.VehicleData.pp_spin_4 = "vehicle_wheel_rr_spin"

	self:RefreshForcedInduction(self:GetTurboCharged(), self:GetSuperCharged())
	self:SetNotSolid(false)

	-- Противовес центра масс
	local phys = self:GetPhysicsObject()
	local baseMass = IsValid(phys) and phys:GetMass() or (self.Mass * 0.75)
	local massOffsetLocal = isvector(self.CustomMassCenter) and self.CustomMassCenter or vector_origin
	local baseCenter = self:LocalToWorld((IsValid(phys) and phys:GetMassCenter() or vector_origin) - massOffsetLocal)
	local offsetMass = math.max(baseMass * 0.25, 10)
	local wheelsCenter = (self.posepositions.Pose1_Pos_FL + self.posepositions.Pose1_Pos_FR + self.posepositions.Pose1_Pos_RL + self.posepositions.Pose1_Pos_RR) * 0.25

	local delta = wheelsCenter - baseCenter
	local dist = delta:Length()
	local dir = dist > 0.001 and (delta / dist) or vector_origin
	local targetMassPos = baseCenter + dir * (dist + baseMass * dist / offsetMass)

	local massEnt = ents.Create("prop_physics")
	if IsValid(massEnt) then
		massEnt:SetModel(MASS_PLATE)
		massEnt:SetPos(targetMassPos)
		massEnt:SetAngles(angle_zero)
		massEnt:Spawn()
		massEnt:Activate()
		massEnt:SetOwner(self)
		massEnt:DrawShadow(false)
		massEnt:SetNotSolid(true)
		massEnt:SetNoDraw(true)
		massEnt.DoNotDuplicate = true
		self:DeleteOnRemove(massEnt)

		local mPhys = massEnt:GetPhysicsObject()
		if IsValid(mPhys) then
			mPhys:EnableMotion(false)
			mPhys:SetMass(offsetMass)
			mPhys:EnableDrag(false)
		end

		simfphys.SetOwner(self.EntityOwner, massEnt)

		local wConstraint = constraint.Weld(massEnt, self, 0, 0, 0, true, true)
		if wConstraint then wConstraint.DoNotDuplicate = true end

		-- onlyrotation = 1: угловая жёсткость без стягивания targetMassPos к (0,0,0) кузова (устраняет фантомную тягу VPhysics)
		local bsConstraint = constraint.AdvBallsocket(massEnt, self, 0, 0, vector_origin, vector_origin, 0, 0, -0.01, -0.01, -0.01, 0.01, 0.01, 0.01, 0, 0, 0, 1, 1)
		if bsConstraint then bsConstraint.DoNotDuplicate = true end

		self.MassOffset = massEnt
	end

	-- Рулевые мастера и колёса
	if self.CustomWheels then
		local wheelMdl = isstring(self.CustomWheelModel) and self.CustomWheelModel or DEFAULT_TIRE
		if not file.Exists(wheelMdl, "GAME") then
			wheelMdl = DEFAULT_TIRE
		end

		if self.SteerFront ~= false then
			self.SteerMaster = self:CreateSteerMaster(wheelMdl)
		end
		if self.SteerRear then
			self.SteerMaster2 = self:CreateSteerMaster(wheelMdl)
		end

		local refMaster = IsValid(self.SteerMaster) and self.SteerMaster or self.SteerMaster2
		local calcRad = 16
		if IsValid(refMaster) then
			local bounds = refMaster:OBBMaxs() - refMaster:OBBMins()
			calcRad = math.max(bounds.x, bounds.y, bounds.z) * 0.5
		end

		self.FrontWheelRadius = tonumber(self.FrontWheelRadius) or math.max(calcRad, 8)
		self.RearWheelRadius = tonumber(self.RearWheelRadius) or self.FrontWheelRadius

		local travel = self.CustomSuspensionTravel
		local halfLift = Vector(0, 0, travel * 0.5)
		local fl = self.CustomWheelPosFL or Vector(60, 30, 15)
		local fr = self.CustomWheelPosFR or Vector(60, -30, 15)
		local rl = self.CustomWheelPosRL or Vector(-60, 30, 15)
		local rr = self.CustomWheelPosRR or Vector(-60, -30, 15)

		self:SpawnWheelUnit(1, self:LocalToWorld(fl), self.FrontHeight, self.FrontWheelRadius, false, self:LocalToWorld(fl + halfLift), travel, self.FrontConstant, self.FrontDamping, self.FrontRelativeDamping)
		self:SpawnWheelUnit(2, self:LocalToWorld(fr), self.FrontHeight, self.FrontWheelRadius, true, self:LocalToWorld(fr + halfLift), travel, self.FrontConstant, self.FrontDamping, self.FrontRelativeDamping)
		self:SpawnWheelUnit(3, self:LocalToWorld(rl), self.RearHeight, self.RearWheelRadius, false, self:LocalToWorld(rl + halfLift), travel, self.RearConstant, self.RearDamping, self.RearRelativeDamping)
		self:SpawnWheelUnit(4, self:LocalToWorld(rr), self.RearHeight, self.RearWheelRadius, true, self:LocalToWorld(rr + halfLift), travel, self.RearConstant, self.RearDamping, self.RearRelativeDamping)

		if isvector(self.CustomWheelPosML) then
			self:SpawnWheelUnit(5, self:LocalToWorld(self.CustomWheelPosML), self.RearHeight, self.RearWheelRadius, false, self:LocalToWorld(self.CustomWheelPosML + halfLift), travel, self.RearConstant, self.RearDamping, self.RearRelativeDamping)
		end
		if isvector(self.CustomWheelPosMR) then
			self:SpawnWheelUnit(6, self:LocalToWorld(self.CustomWheelPosMR), self.RearHeight, self.RearWheelRadius, true, self:LocalToWorld(self.CustomWheelPosMR + halfLift), travel, self.RearConstant, self.RearDamping, self.RearRelativeDamping)
		end
	else
		self.FrontWheelRadius = tonumber(self.FrontWheelRadius) or 16
		self.RearWheelRadius = tonumber(self.RearWheelRadius) or self.FrontWheelRadius

		local flPos = getWheelAttachmentPosAng(self, "wheel_fl", Vector(60, 30, 15))
		local frPos = getWheelAttachmentPosAng(self, "wheel_fr", Vector(60, -30, 15))
		local rlPos = getWheelAttachmentPosAng(self, "wheel_rl", Vector(-60, 30, 15))
		local rrPos = getWheelAttachmentPosAng(self, "wheel_rr", Vector(-60, -30, 15))

		self:SpawnWheelUnit(1, flPos, self.FrontHeight, self.FrontWheelRadius, false, self.posepositions.Pose1_Pos_FL, self.VehicleData.suspensiontravel_fl, self.FrontConstant, self.FrontDamping, self.FrontRelativeDamping)
		self:SpawnWheelUnit(2, frPos, self.FrontHeight, self.FrontWheelRadius, true, self.posepositions.Pose1_Pos_FR, self.VehicleData.suspensiontravel_fr, self.FrontConstant, self.FrontDamping, self.FrontRelativeDamping)
		self:SpawnWheelUnit(3, rlPos, self.RearHeight, self.RearWheelRadius, false, self.posepositions.Pose1_Pos_RL, self.VehicleData.suspensiontravel_rl, self.RearConstant, self.RearDamping, self.RearRelativeDamping)
		self:SpawnWheelUnit(4, rrPos, self.RearHeight, self.RearWheelRadius, true, self.posepositions.Pose1_Pos_RR, self.VehicleData.suspensiontravel_rr, self.RearConstant, self.RearDamping, self.RearRelativeDamping)
	end

	-- Плавное включение физики колёс и кузова с обнулением паразитных скоростей при спавне
	timer.Simple(0.01, function()
		if not IsValid(self) or not istable(self.Wheels) then return end

		for i = 1, #self.Wheels do
			local w = self.Wheels[i]
			local wPhys = IsValid(w) and w:GetPhysicsObject()
			if IsValid(wPhys) then
				wPhys:EnableMotion(true)
				wPhys:SetVelocity(vector_origin)
				wPhys:AddAngleVelocity(-wPhys:GetAngleVelocity())
			end
		end

		timer.Simple(0.05, function()
			if not IsValid(self) then return end

			local cPhys = self:GetPhysicsObject()
			if IsValid(cPhys) then
				cPhys:EnableMotion(true)
				cPhys:SetVelocity(vector_origin)
				cPhys:AddAngleVelocity(-cPhys:GetAngleVelocity())
				cPhys:Wake()
			end

			if IsValid(self.MassOffset) then
				local mPhys = self.MassOffset:GetPhysicsObject()
				if IsValid(mPhys) then
					mPhys:EnableMotion(true)
					mPhys:SetVelocity(vector_origin)
					mPhys:AddAngleVelocity(-mPhys:GetAngleVelocity())
				end
			end
		end)
	end)

	self.VehicleData.filter = table.Copy(self.Wheels)
	self.VehicleData.filter[#self.VehicleData.filter + 1] = self
	if IsValid(self.MassOffset) then
		self.VehicleData.filter[#self.VehicleData.filter + 1] = self.MassOffset
	end
	if IsValid(self.SteerMaster) then
		self.VehicleData.filter[#self.VehicleData.filter + 1] = self.SteerMaster
	end
	if IsValid(self.SteerMaster2) then
		self.VehicleData.filter[#self.VehicleData.filter + 1] = self.SteerMaster2
	end

	self.EnableSuspension = 1
	self._simInitialized = true

	if isfunction(self.OnSpawn) then
		self:OnSpawn()
	end

	hook.Run("simfphysOnSpawn", self)
end

function ENT:CreateSteerMaster(model)
	local master = ents.Create("prop_physics")
	if not IsValid(master) then return nil end

	master:SetModel(model)
	master:SetPos(self:GetPos())
	master:SetAngles(self:GetAngles())
	master:Spawn()
	master:Activate()

	local phys = master:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableMotion(false)
	end

	master:SetOwner(self)
	master:DrawShadow(false)
	master:SetNotSolid(true)
	master:SetNoDraw(true)
	master.DoNotDuplicate = true
	self:DeleteOnRemove(master)
	simfphys.SetOwner(self.EntityOwner, master)

	return master
end

function ENT:SpawnWheelUnit(index, attachPos, height, radius, swapY, posePos, travel, constant, damping, rdamping)
	local fAng = self:LocalToWorldAngles(self.VehicleData.LocalAngForward)
	local rAng = self:LocalToWorldAngles(self.VehicleData.LocalAngRight)

	local forward = fAng:Forward()
	local right = swapY and -rAng:Forward() or rAng:Forward()
	local up = self:GetUp()

	local wheelMass = self.Mass / 32
	if self.FrontWheelMass and (index == 1 or index == 2) then
		wheelMass = self.FrontWheelMass
	elseif self.RearWheelMass and index >= 3 then
		wheelMass = self.RearWheelMass
	end

	local wheel = ents.Create("gmod_sent_vehicle_fphysics_wheel")
	if not IsValid(wheel) then return end

	wheel:SetPos(attachPos - up * height)
	wheel:SetAngles(fAng)
	wheel:Spawn()
	wheel:Activate()
	wheel:PhysicsInitSphere(radius, "jeeptire")
	wheel:SetCollisionBounds(Vector(-radius, -radius, -radius), Vector(radius, radius, radius))

	local wPhys = wheel:GetPhysicsObject()
	if IsValid(wPhys) then
		wPhys:EnableMotion(false)
		wPhys:SetMass(wheelMass)
	end

	wheel:SetBaseEnt(self)
	wheel:SetNoDraw(true)
	wheel.EntityOwner = self.EntityOwner
	wheel.Index = index
	wheel.Radius = radius
	wheel.dRadius = radius * 0.28
	wheel.poseposition = 0.5
	self:DeleteOnRemove(wheel)
	simfphys.SetOwner(self.EntityOwner, wheel)

	if self.CustomWheels then
		-- На мотоциклах/мопедах CustomGostsW скрывает вспомогательные балансировочные колёса
		local hideGhost = istable(self.CustomGostsW) and self.CustomGostsW[index]

		if not hideGhost then
			local mdl = (self.CustomWheelModel_R and index >= 3) and self.CustomWheelModel_R or self.CustomWheelModel
			if isstring(mdl) and mdl ~= "" then
				local ghostAng = right:Angle()
				local mir = swapY and 1 or -1
				local angOff = self.CustomWheelAngleOffset

				ghostAng:RotateAroundAxis(forward, angOff.p * mir)
				ghostAng:RotateAroundAxis(right, angOff.r * mir)
				ghostAng:RotateAroundAxis(up, -angOff.y)

				local camber = tonumber(self.CustomWheelCamber) or 0
				if camber ~= 0 then
					ghostAng:RotateAroundAxis(forward, camber * mir)
				end

				-- prop_physics нужен, так как wheel.lua при проколе обращается к GhostEnt:GetPhysicsObject()
				local ghost = ents.Create("prop_physics")
				if IsValid(ghost) then
					ghost:SetModel(mdl)
					ghost:SetPos(wheel:GetPos())
					ghost:SetAngles(ghostAng)
					ghost:SetOwner(self)
					ghost:Spawn()
					ghost:Activate()
					ghost:SetNotSolid(true)
					ghost:SetCollisionGroup(COLLISION_GROUP_IN_VEHICLE)
					ghost:DrawShadow(false)
					ghost:SetRenderMode(RENDERMODE_TRANSALPHA)
					ghost.DoNotDuplicate = true

					local gPhys = ghost:GetPhysicsObject()
					if IsValid(gPhys) then
						gPhys:EnableMotion(false)
					end

					ghost:SetParent(wheel)

					if istable(self.ModelInfo) and self.ModelInfo.WheelColor then
						ghost:SetColor(self.ModelInfo.WheelColor)
					end

					self:DeleteOnRemove(ghost)
					simfphys.SetOwner(self.EntityOwner, ghost)

					self.GhostWheels[index] = ghost
					wheel.GhostEnt = ghost
				end
			end
		end

		local nc = constraint.NoCollide(self, wheel, 0, 0)
		if nc then nc.DoNotDuplicate = true end
	end

	local steerTarget = self
	if self.CustomWheels then
		if index == 1 or index == 2 then
			steerTarget = self.SteerMaster or self
		elseif index == 3 or index == 4 then
			steerTarget = self.SteerMaster2 or self
		end
	end

	local ropeLen = 150
	local limiterLen = 60
	local limiterHyp = math.sqrt((travel * 0.5) ^ 2 + limiterLen ^ 2)
	local wheelAnchorLen = Vector(ropeLen * 0.5, ropeLen, 0):Length()

	local bs = constraint.AdvBallsocket(steerTarget, wheel, 0, 0, vector_origin, vector_origin, 0, 0, -0.01, -0.01, -0.01, 0.01, 0.01, 0.01, 0, 0, 0, 1, 1)
	local r1 = constraint.Rope(self, wheel, 0, 0, self:WorldToLocal(wheel:GetPos() + forward * (ropeLen * 0.5) + right * ropeLen), vector_origin, wheelAnchorLen, 0, 0, 0, "cable/cable2", true)
	local r2 = constraint.Rope(self, wheel, 0, 0, self:WorldToLocal(wheel:GetPos() - forward * (ropeLen * 0.5) + right * ropeLen), vector_origin, wheelAnchorLen, 0, 0, 0, "cable/cable2", true)

	if bs then bs.DoNotDuplicate = true end
	if r1 then r1.DoNotDuplicate = true end
	if r2 then r2.DoNotDuplicate = true end

	if self.StrengthenSuspension == true then
		local r3 = constraint.Rope(self, wheel, 0, 0, self:WorldToLocal(posePos - up * (travel * 0.5) + right * limiterLen), vector_origin, limiterHyp * 0.99, 0, 0, 0, "cable/cable2", false)
		local r4 = constraint.Rope(self, wheel, 0, 0, self:WorldToLocal(posePos - up * (travel * 0.5) - right * limiterLen), vector_origin, limiterHyp, 0, 0, 0, "cable/cable2", false)
		local e1 = constraint.Elastic(wheel, self, 0, 0, Vector(0, 0, height), self:WorldToLocal(wheel:GetPos()), constant * 0.5, damping * 0.5, rdamping * 0.5, "cable/cable2", 0, false)
		local e2 = constraint.Elastic(wheel, self, 0, 0, Vector(0, 0, height), self:WorldToLocal(wheel:GetPos()), constant * 0.5, damping * 0.5, rdamping * 0.5, "cable/cable2", 0, false)

		if r3 then r3.DoNotDuplicate = true end
		if r4 then r4.DoNotDuplicate = true end
		if e1 then e1.DoNotDuplicate = true end
		if e2 then e2.DoNotDuplicate = true end

		self.Elastics[index] = e1
		self.Elastics[index * 10] = e2
	else
		local r3 = constraint.Rope(self, wheel, 0, 0, self:WorldToLocal(posePos - up * (travel * 0.5) + right * limiterLen), vector_origin, limiterHyp, 0, 0, 0, "cable/cable2", false)
		local r4 = constraint.Rope(self, wheel, 0, 0, self:WorldToLocal(posePos - up * (travel * 0.5) - right * limiterLen), vector_origin, limiterHyp, 0, 0, 0, "cable/cable2", false)
		local el = constraint.Elastic(wheel, self, 0, 0, Vector(0, 0, height), self:WorldToLocal(wheel:GetPos()), constant, damping, rdamping, "cable/cable2", 0, false)

		if r3 then r3.DoNotDuplicate = true end
		if r4 then r4.DoNotDuplicate = true end
		if el then el.DoNotDuplicate = true end

		self.Elastics[index] = el
	end

	self.Wheels[index] = wheel

	if index == 2 and IsValid(self.Wheels[1]) then
		local ncPair = constraint.NoCollide(self.Wheels[1], wheel, 0, 0)
		if ncPair then ncPair.DoNotDuplicate = true end
	elseif index == 4 and IsValid(self.Wheels[3]) then
		local ncPair = constraint.NoCollide(self.Wheels[3], wheel, 0, 0)
		if ncPair then ncPair.DoNotDuplicate = true end
	elseif index == 6 and IsValid(self.Wheels[5]) then
		local ncPair = constraint.NoCollide(self.Wheels[5], wheel, 0, 0)
		if ncPair then ncPair.DoNotDuplicate = true end
	end
end

function ENT:SetSuspension(index, bDamaged)
	if not istable(self.Wheels) or not istable(self.Elastics) then return end

	local w = self.Wheels[index]
	if not IsValid(w) then return end

	local isFront = (index == 1 or index == 2)
	local baseH = isFront and self.FrontHeight or self.RearHeight
	local hMod = isFront and self:GetFrontSuspensionHeight() or self:GetRearSuspensionHeight()
	local dRad = bDamaged and (tonumber(w.dRadius) or ((w.Radius or 16) * 0.28)) or 0
	local len = math.max(baseH * (1 - hMod) - dRad * 0.5, 1)

	local e1 = self.Elastics[index]
	local e2 = self.Elastics[index * 10]
	if IsValid(e1) then e1:Fire("SetSpringLength", len, 0) end
	if IsValid(e2) then e2:Fire("SetSpringLength", len, 0) end
end

function ENT:UpdateSuspensionHeight(isFront, delta)
	local indices = isFront and {1, 2} or {3, 4, 5, 6}

	for _, idx in ipairs(indices) do
		local w = self.Wheels[idx]
		if IsValid(w) then
			self:SetSuspension(idx, w:GetDamaged())
		end
	end
end

--[[---------------------------------------------------------------------------
	Замки, дистанция до сиденья и использование [E]
---------------------------------------------------------------------------]]
function ENT:Lock()
	self.IsUnLocked = nil
	self:SetIsVehicleLocked(true)

	if not self.NoDoorSound then
		self:EmitSound("doors/latchlocked2.wav", 70, 100)
	end
end

function ENT:UnLock()
	self.IsUnLocked = true
	self:SetIsVehicleLocked(false)

	if not self.NoDoorSound then
		self:EmitSound("doors/latchunlocked1.wav", 70, 100)
	end
end

-- Ближайшее сиденье и квадрат расстояния для SWEP keys, lockpick и weapon_ram
function ENT:GetDriverSeatPos(ply)
	if not IsValid(ply) then return nil, nil end

	local pPos = ply:GetPos()
	local ePos = ply:EyePos()
	local bestSeat, bestDist

	local function checkSeat(seat)
		if not IsValid(seat) then return end
		local sPos = seat:GetPos()
		local d = math.min(sPos:DistToSqr(pPos), sPos:DistToSqr(ePos))
		if not bestDist or d < bestDist then
			bestSeat = seat
			bestDist = d
		end
	end

	checkSeat(self.DriverSeat)

	if istable(self.pSeat) then
		for i = 1, #self.pSeat do
			checkSeat(self.pSeat[i])
		end
	end

	return bestSeat, bestDist
end

local function findSeatForSuspect(self, plyPos)
	if not istable(self.pSeat) then return nil end

	local bestRear, bestRearDist
	local bestAny, bestAnyDist

	for i = 1, #self.pSeat do
		local pod = self.pSeat[i]
		if IsValid(pod) and not IsValid(pod:GetDriver()) and not (istable(self.npcinfo) and self.npcinfo[i]) then
			local d = pod:GetPos():DistToSqr(plyPos)
			if istable(self.SitChangeBlock) and not self.SitChangeBlock[i] then
				if not bestRearDist or d < bestRearDist then
					bestRear = pod
					bestRearDist = d
				end
			end

			if not bestAnyDist or d < bestAnyDist then
				bestAny = pod
				bestAnyDist = d
			end
		end
	end

	return bestRear or bestAny
end

function ENT:SetPassenger(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:InVehicle() then return end

	local driverSeat = self.DriverSeat
	local wantPassengerOnly = ply:KeyDown(IN_WALK)

	-- Если место водителя свободно и не зажат Alt (IN_WALK), сажаем за руль
	if not wantPassengerOnly and IsValid(driverSeat) and not IsValid(driverSeat:GetDriver()) then
		ply:EnterVehicle(driverSeat)
		return
	end

	local pPos = ply:GetPos()
	local ePos = ply:EyePos()
	local bestPod, bestPodDist

	if istable(self.pSeat) then
		for i = 1, #self.pSeat do
			local pod = self.pSeat[i]
			if IsValid(pod) and not IsValid(pod:GetDriver()) and not (istable(self.npcinfo) and self.npcinfo[i]) then
				local d = math.min(pod:GetPos():DistToSqr(pPos), pod:GetPos():DistToSqr(ePos))
				if not bestPodDist or d < bestPodDist then
					bestPod = pod
					bestPodDist = d
				end
			end
		end
	end

	if IsValid(bestPod) then
		ply:EnterVehicle(bestPod)
	elseif IsValid(driverSeat) and not IsValid(driverSeat:GetDriver()) then
		ply:EnterVehicle(driverSeat)
	end
end

function ENT:Use(ply)
	if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:InVehicle() then return end
	if not self._simInitialized then return end

	-- Без сознания, в наручниках или под арестом сам игрок машину не использует
	if ply.HandCuffed or ply.Restrained then return end
	if ply.getDarkRPVar and (ply:getDarkRPVar("unconscious") or ply:getDarkRPVar("HandCuffed")) then return end
	if isfunction(ply.IsFreeman) and not ply:IsFreeman() then return end

	local locked = self:GetIsVehicleLocked()

	-- Проверка обращения к багажнику McINV (если игрок стоит и смотрит на багажник)
	if istable(self.inv) and (tonumber(self.Trunk) or 0) > 0 and McINV and isfunction(McINV.Loot) then
		local trunkWorld = self:LocalToWorld(self:GetTrunkPosition())
		local pDist = ply:GetPos():DistToSqr(trunkWorld)

		if pDist <= TRUNK_USE_DIST then
			local tr = ply:GetEyeTrace()
			local aimDist = tr.HitPos:DistToSqr(trunkWorld)
			local _, seatDist = self:GetDriverSeatPos(ply)

			if aimDist <= TRUNK_AIM_DIST and (not seatDist or aimDist < seatDist) then
				if locked then
					if not self.NoDoorSound then
						self:EmitSound("doors/default_locked.wav", 65, 100)
					end
					return
				end

				if McINV.Loot(self, ply, "Багажник") and DarkRP and DarkRP.ForceAnimation then
					DarkRP.ForceAnimation(ply, "Open_door_towards_left", 1.6)
				end
				return
			end
		end
	end

	if locked then
		if not self.NoDoorSound then
			self:EmitSound("doors/default_locked.wav", 65, 100)
		end
		return
	end

	-- Если игрок ведёт задержанного в наручниках - сажаем задержанного в салон
	local dragged = ply.Dragging
	if IsValid(dragged) and dragged:IsPlayer() and dragged.HandCuffed and not dragged:InVehicle() then
		if dragged:GetPos():DistToSqr(self:GetPos()) <= DRAG_LOAD_DIST then
			local suspectSeat = findSeatForSuspect(self, ply:GetPos())
			if IsValid(suspectSeat) then
				if isfunction(dragged.ReleaseDrag) then
					dragged:ReleaseDrag()
				end
				dragged:EnterVehicle(suspectSeat)
				return
			end
		end
	end

	-- Высадка закованного с заднего сиденья снаружи по [E] по его двери
	if istable(self.pSeat) then
		local trPos = ply:GetEyeTrace().HitPos
		for i = 1, #self.pSeat do
			local pod = self.pSeat[i]
			local occ = IsValid(pod) and pod:GetDriver()
			if IsValid(occ) and occ.HandCuffed and pod:GetPos():DistToSqr(trPos) <= 2025 then
				occ:ExitVehicle()
				return
			end
		end
	end

	self:SetPassenger(ply)
end

-- В запертой машине или в наручниках при закрытых дверях выйти сам нельзя
hook.Add("CanExitVehicle", "simfphys_LockExitCheck", function(veh, ply)
	if not IsValid(veh) or not IsValid(ply) then return end

	local base = veh.SPHYSBaseEnt or veh:GetParent()
	if not simfphys.IsCar(base) then return end

	if base:GetIsVehicleLocked() then
		return false
	end

	-- Закованный в отсеке с перегородкой не выпрыгивает на ходу
	if ply.HandCuffed and istable(base.SitChangeBlock) then
		local idx0 = (veh == base:GetDriverSeat()) and 0 or math.max((veh:GetNW2Int("pPodIndex", 1) or 1) - 1, 0)
		if not base.SitChangeBlock[idx0] and base:GetVelocity():LengthSqr() > 4000 then
			return false
		end
	end
end)

--[[---------------------------------------------------------------------------
	Очистка при удалении
---------------------------------------------------------------------------]]
function ENT:OnRemove()
	timer.Remove("simfphys_crank_" .. self:EntIndex())
	timer.Remove("simfphys_fire_" .. self:EntIndex())

	if self.horn then self.horn:Stop() end
	if self.ems then self.ems:Stop() end
	if self.Turbo then self.Turbo:Stop() end
	if self.Blower then self.Blower:Stop() end
	if self.BlowerWhine then self.BlowerWhine:Stop() end
	if self.BlowOff then self.BlowOff:Stop() end
	if self.StarterSnd then self.StarterSnd:Stop() end

	if istable(self.sounds) then
		for _, snd in pairs(self.sounds) do
			if snd and snd.Stop then snd:Stop() end
		end
	end

	if istable(self.keys) then
		for i = 1, #self.keys do
			if self.keys[i] then
				numpad.Remove(self.keys[i])
			end
		end
	end

	if isfunction(self.OnDelete) then
		self:OnDelete()
	end

	hook.Run("simfphysOnDelete", self)
end
