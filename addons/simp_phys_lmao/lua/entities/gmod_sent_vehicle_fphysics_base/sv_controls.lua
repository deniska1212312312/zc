--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

--[[---------------------------------------------------------------------------
	Управление автомобилем с клавиатуры - сервер
	(клиентские настройки клавиш: a_config_gmodla/lua/autorun/esc_init.lua,
	 HUD: simp_phys_lmao/lua/simfphys/client/hud.lua)

	Читает пользовательские FCVAR_USERINFO переменные noire_car_* (с запасным
	откатом на стандартные константы KEY_*), связывает их через numpad и
	контролирует:
	  - газ, тормоз/задний ход, руль, ускорение (WOT), ручник, сцепление, КПП;
	  - кнопку [R] двигателя: заглушенный мотор заводится только УДЕРЖАНИЕМ
	    (стартер крутит, пока кнопка зажата), работающий глушится нажатием;
	  - кнопку [F] фар (0 выкл -> габариты -> ближний -> дальний -> выкл);
	  - кнопку [B] противотуманных фар и неона (FogLightsEnabled);
	  - кнопку [H] звукового сигнала (требует заряд АКБ > 15%);
	  - кнопку [/] круиз-контроля;
	  - кнопку [T] спецдействий (PressedKeys["Lock"]: двери скорой, опоры и
	    лестница пожарной машины, сцепка прицепов и лебёдка эвакуатора).

	Полная блокировка управления при открытом чате/меню Q/C (ply.blockcontrols),
	потере сознания, наручниках и аресте.
---------------------------------------------------------------------------]]

local KEY_BINDS = {
	{"fwd",    "noire_car_keyforward",      "cl_simfphys_keyforward",      KEY_W},
	{"bck",    "noire_car_keyreverse",      "cl_simfphys_keyreverse",      KEY_S},
	{"left",   "noire_car_keyleft",         "cl_simfphys_keyleft",         KEY_A},
	{"right",  "noire_car_keyright",        "cl_simfphys_keyright",        KEY_D},
	{"wot",    "noire_car_keywot",          "cl_simfphys_keywot",          KEY_LSHIFT},
	{"hbrk",   "noire_car_keyhandbrake",    "cl_simfphys_keyhandbrake",    KEY_SPACE},
	{"clutch", "noire_car_keyclutch",       "cl_simfphys_keyclutch",       KEY_LALT},
	{"gup",    "noire_car_keygearup",       "cl_simfphys_keygearup",       MOUSE_LEFT},
	{"gdn",    "noire_car_keygeardown",     "cl_simfphys_keygeardown",     MOUSE_RIGHT},
	{"eng",    "noire_car_keyengine",       "cl_simfphys_keyengine",       KEY_R},
	{"lgts",   "noire_car_lights",          "cl_simfphys_lights",          KEY_F},
	{"flkl",   "noire_car_foglights",       "cl_simfphys_foglights",       KEY_B},
	{"hrn",    "noire_car_keyhorn",         "cl_simfphys_keyhorn",         KEY_H},
	{"cc",     "noire_car_cruisecontrol",   "cl_simfphys_cruisecontrol",   KEY_SLASH},
	{"lock",   "noire_car_key_lock",        "cl_simfphys_key_lock",        KEY_T},
	{"afwd",   "noire_car_key_air_forward", "cl_simfphys_key_air_forward", KEY_PAD_8},
	{"abck",   "noire_car_key_air_reverse", "cl_simfphys_key_air_reverse", KEY_PAD_2},
	{"aleft",  "noire_car_key_air_left",    "cl_simfphys_key_air_left",    KEY_A},
	{"aright", "noire_car_key_air_right",   "cl_simfphys_key_air_right",   KEY_D},
}

local function readPlayerKey(ply, primaryCvar, fallbackCvar, defaultKey)
	local v = ply:GetInfoNum(primaryCvar, -1)
	if v and v > 0 then return math.floor(v) end

	local fb = ply:GetInfoNum(fallbackCvar, -1)
	if fb and fb > 0 then return math.floor(fb) end

	return defaultKey
end

local function isDriverBlocked(ply)
	if not IsValid(ply) or not ply:Alive() then return true end
	if ply.blockcontrols then return true end
	if ply.HandCuffed or ply.Restrained then return true end
	if ply.getDarkRPVar and (ply:getDarkRPVar("unconscious") or ply:getDarkRPVar("HandCuffed")) then return true end
	if isfunction(ply.IsFreeman) and not ply:IsFreeman() then return true end

	return false
end

--[[---------------------------------------------------------------------------
	Запуск двигателя удержанием [R]

	Пока водитель держит [R], крутится стартер. Мотор схватывает только после
	удержания CRANK_MIN..CRANK_MAX секунд (время случайное на каждую попытку).
	Холодный мотор, повреждённый двигатель (EHP < 50 / startdelay) и слабый
	АКБ (< 35%) удлиняют прокрутку, прогретый мотор заводится быстрее.
	Отпустил [R] раньше - мотор не завёлся, нужно крутить заново.
	Долгая прокрутка постепенно сажает аккумулятор.
---------------------------------------------------------------------------]]
local CRANK_MIN = 1.2          -- минимальное время удержания [R], сек
local CRANK_MAX = 2.8          -- максимальное время удержания [R], сек
local CRANK_WARM_MUL = 0.5     -- прогретый мотор (>= 50 градусов) заводится в 2 раза быстрее
local CRANK_DRAIN_EVERY = 1.5  -- каждые N сек прокрутки стартер забирает 1% АКБ
local CRANK_SOUND = "vehicles/v8/v8_start_loop1.wav"

function ENT:CalcCrankTime()
	local need = math.Rand(CRANK_MIN, CRANK_MAX)

	if self:GetEngineTemp() >= 50 then
		need = need * CRANK_WARM_MUL
	end

	-- Повреждённый кузов/мотор увеличивает время схватывания
	if self.startdelay then
		need = need + (tonumber(self.startdelay) or 0)
	elseif self:GetEngineHP() < 50 then
		need = need + (50 - self:GetEngineHP()) * 0.04
	end

	-- Слабый аккумулятор крутит вяло
	local bat = self:GetBattery()
	if bat < 35 then
		need = need + (35 - bat) * 0.04
	end

	return need
end

function ENT:StopCranking()
	if self.StarterSnd then
		self.StarterSnd:Stop()
		self.StarterSnd = nil
	end

	self._crankStart = nil
	self._crankNeed = nil
	self._crankNextDrain = nil
end

function ENT:BeginCranking()
	if self:EngineActive() or self._crankStart then return end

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

	local ct = CurTime()
	self._crankStart = ct
	self._crankNeed = self:CalcCrankTime()
	self._crankNextDrain = ct + CRANK_DRAIN_EVERY

	if self.StarterSnd then
		self.StarterSnd:Stop()
	end
	self.StarterSnd = CreateSound(self, self.snd_crank or CRANK_SOUND)
	self.StarterSnd:SetSoundLevel(75)
	self.StarterSnd:PlayEx(0.85, 100)
end

function ENT:UpdateCranking(ct, keyHeld)
	if not self._crankStart then return end

	-- Отпустил [R] раньше времени, вышел из машины или мотор уже работает
	if not keyHeld or not IsValid(self:GetDriver()) or self:EngineActive() then
		self:StopCranking()
		return
	end

	-- Долгая прокрутка сажает аккумулятор
	if ct >= self._crankNextDrain then
		self._crankNextDrain = ct + CRANK_DRAIN_EVERY
		self:SetBattery(math.max(self:GetBattery() - 1, 5))
	end

	if self:GetBattery() < 16 or not self:CanStartEngine() then
		self:StopCranking()
		self:EmitSound(self.snd_starter_bad or "vehicles/v8/v8_stop1.wav", 70, 90)
		return
	end

	-- Лёгкое "качание" тона стартера, чтобы прокрутка звучала живо
	if self.StarterSnd then
		self.StarterSnd:ChangePitch(95 + math.sin(ct * 9) * 6, 0.05)
	end

	if ct - self._crankStart >= self._crankNeed then
		self:StopCranking()
		-- Успешный запуск тратит 1% пускового тока
		self:SetBattery(math.max(self:GetBattery() - 1, 5))
		self:StartEngine()
	end
end

function ENT:ClearNumpadBinds()
	if istable(self.keys) then
		for i = 1, #self.keys do
			if self.keys[i] then
				numpad.Remove(self.keys[i])
			end
		end
	end

	self.keys = {}
	self._rawNumpad = {}
end

function ENT:BindDriverNumpad(ply)
	self:ClearNumpadBinds()
	if not IsValid(ply) or not ply:IsPlayer() then return end

	for i = 1, #KEY_BINDS do
		local slot, cvar1, cvar2, defKey = KEY_BINDS[i][1], KEY_BINDS[i][2], KEY_BINDS[i][3], KEY_BINDS[i][4]
		local code = readPlayerKey(ply, cvar1, cvar2, defKey)

		if code and code > 0 then
			self.keys[#self.keys + 1] = numpad.OnDown(ply, code, "simfphys_key", self, slot, true)
			self.keys[#self.keys + 1] = numpad.OnUp(ply, code, "simfphys_key", self, slot, false)
		end
	end
end

function ENT:OnDriverChanged(newDriver)
	self:ResetExternalInputs()
	self:StopCranking()

	if self.HornKeyIsDown then
		self.HornKeyIsDown = false
		self:ControlHorn()
	end

	if IsValid(newDriver) and newDriver:IsPlayer() then
		self._driverAutoTrans = newDriver:GetInfoNum("noire_car_automatic", 1) ~= 0
		self:BindDriverNumpad(newDriver)
	else
		self:ClearNumpadBinds()
		self:SetIsBraking(false)
		self:SetThrottle(0)
	end
end

function ENT:CycleHeadlights(forceOff)
	if not forceOff and self:GetBattery() < 16 then
		self:EmitSound("buttons/lightswitch2.wav", 65, 90)
		return
	end

	local cur = self.LightsState or 0
	if not self:GetLightsEnabled() and self:GetLampsEnabled() == 0 then
		cur = 0
	end

	local nxt = forceOff and 0 or ((cur + 1) % 4)
	self.LightsState = nxt

	self:EmitSound("buttons/lightswitch2.wav", 65, nxt == 0 and 92 or 105)

	if nxt == 0 then
		self:SetLightsEnabled(false)
		self:SetLampsEnabled(0)
	elseif nxt == 1 then
		-- Габаритные огни
		self:SetLightsEnabled(true)
		self:SetLampsEnabled(0)
	elseif nxt == 2 then
		-- Ближний свет
		self:SetLightsEnabled(true)
		self:SetLampsEnabled(1)
	else
		-- Дальний свет
		self:SetLightsEnabled(true)
		self:SetLampsEnabled(2)
	end
end

function ENT:ToggleFogLights()
	if not self:GetFogLightsEnabled() and self:GetBattery() < 16 then
		self:EmitSound("buttons/lightswitch2.wav", 65, 90)
		return
	end

	self:EmitSound("buttons/lightswitch2.wav", 65, 100)
	self:SetFogLightsEnabled(not self:GetFogLightsEnabled())
end

function ENT:ToggleCruiseControl()
	if self:GetIsCruiseModeOn() then
		self:SetIsCruiseModeOn(false)
		return
	end

	if not self:EngineActive() or self.CurrentGear <= 2 or self.ForwardSpeed < 80 then return end

	self.cc_speed = self.ForwardSpeed
	self:SetIsCruiseModeOn(true)
end

function ENT:ControlHorn()
	local active = tobool(self.HornKeyIsDown) and self:GetBattery() >= 16

	if active then
		if not self.horn then
			self.horn = CreateSound(self, self.snd_horn or "simulated_vehicles/horn_1.wav")
		end
		if not self.horn:IsPlaying() then
			self.horn:PlayEx(1, 100)
		else
			self.horn:ChangeVolume(1, 0.02)
		end
	elseif self.horn then
		self.horn:ChangeVolume(0, 0.02)
		self.horn:Stop()
	end
end

function ENT:HandleNumpadEvent(ply, slot, isDown)
	if not IsValid(ply) or ply ~= self:GetDriver() then return end

	self._rawNumpad = self._rawNumpad or {}

	if isDriverBlocked(ply) then
		self._rawNumpad[slot] = false
		return
	end

	self._rawNumpad[slot] = isDown

	-- Кнопки однократного нажатия (двигатель, фары, ПТФ/неон, круиз)
	if isDown then
		if slot == "eng" then
			-- Работающий мотор глушится нажатием, заглушенный заводится только удержанием [R]
			if self:EngineActive() then
				self:StopEngine()
			else
				self:BeginCranking()
			end
		elseif slot == "lgts" then
			self._lgtsHoldStart = CurTime()
			self:CycleHeadlights(false)
		elseif slot == "flkl" then
			self:ToggleFogLights()
		elseif slot == "cc" then
			self:ToggleCruiseControl()
		end
	else
		if slot == "lgts" and self._lgtsHoldStart and (CurTime() - self._lgtsHoldStart) > 0.45 then
			-- Удержание [F] сразу гасит весь свет
			self:CycleHeadlights(true)
		end
		if slot == "lgts" then
			self._lgtsHoldStart = nil
		end
	end
end

numpad.Register("simfphys_key", function(ply, ent, slot, isDown)
	if not IsValid(ent) or not ent.HandleNumpadEvent then return end

	ent:HandleNumpadEvent(ply, slot, tobool(isDown))
end)

function ENT:ReadControlState(driver, ct)
	if not IsValid(driver) or not driver:IsPlayer() or isDriverBlocked(driver) then
		-- Прокрутка стартера обрывается, если водитель вышел или потерял управление
		self:UpdateCranking(ct, false)

		-- Если водитель вышел, открыл меню/чат или потерял сознание - сбрасываем педали и гудок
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
		self.PressedKeys["Alt"] = false
		self.PressedKeys["Lock"] = false

		-- Без водителя при заглушенном двигателе машина автоматически ставится на стояночный тормоз
		if not IsValid(driver) then
			if not self:EngineActive() then
				self:SetHandBrakeEnabled(true)
			end
			self.PressedKeys["Space"] = self:GetHandBrakeEnabled()
		else
			self.PressedKeys["Space"] = false
		end

		if self.HornKeyIsDown then
			self.HornKeyIsDown = false
			self:ControlHorn()
		end

		return
	end

	-- Раз в секунду сверяем переключатель АКПП из настроек ESC
	if (self._nextAutoCheck or 0) <= ct then
		self._nextAutoCheck = ct + 1
		self._driverAutoTrans = driver:GetInfoNum("noire_car_automatic", 1) ~= 0
	end

	local raw = self._rawNumpad or {}

	-- Стартер крутит, пока зажата [R]
	self:UpdateCranking(ct, tobool(raw["eng"]))

	self.PressedKeys["W"] = raw["fwd"] and 1 or 0
	self.PressedKeys["S"] = raw["bck"] and 1 or 0
	self.PressedKeys["A"] = raw["left"] and 1 or 0
	self.PressedKeys["D"] = raw["right"] and 1 or 0
	self.PressedKeys["aW"] = raw["afwd"] and 1 or 0
	self.PressedKeys["aS"] = raw["abck"] and 1 or 0
	self.PressedKeys["aA"] = raw["aleft"] and 1 or 0
	self.PressedKeys["aD"] = raw["aright"] and 1 or 0
	self.PressedKeys["M1"] = raw["gup"] and 1 or 0
	self.PressedKeys["M2"] = raw["gdn"] and 1 or 0
	self.PressedKeys["Shift"] = tobool(raw["wot"])
	self.PressedKeys["Space"] = tobool(raw["hbrk"])
	self.PressedKeys["Alt"] = tobool(raw["clutch"])
	self.PressedKeys["Lock"] = tobool(raw["lock"])

	local hornDown = tobool(raw["hrn"])
	if hornDown ~= self.HornKeyIsDown then
		self.HornKeyIsDown = hornDown
		self:ControlHorn()
	end
end

hook.Add("PlayerEnteredVehicle", "simfphys_DriverImmediateBind", function(ply, pod)
	if not IsValid(ply) or not IsValid(pod) then return end
	local base = pod.SPHYSBaseEnt or pod.base
	if IsValid(base) and base.IsSimfphyscar and pod == base.DriverSeat then
		base:SetDriver(ply)
		base._boundDriver = ply
		base:BindDriverNumpad(ply)
	end
end)

hook.Add("PlayerLeaveVehicle", "simfphys_DriverImmediateUnbind", function(ply, pod)
	if not IsValid(pod) then return end
	local base = pod.SPHYSBaseEnt or pod.base
	if IsValid(base) and base.IsSimfphyscar and pod == base.DriverSeat and base:GetDriver() == ply then
		base:SetDriver(NULL)
		base._boundDriver = nil
		base:ClearNumpadBinds()
	end
end)
