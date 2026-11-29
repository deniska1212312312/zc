--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
SW = SW or {}

local replace_mats = {
	["tools/toolsnodraw"] = "phoenix_storms/trains/track_plateside",
	["unioncity/misc/pd_wallsticker"] = "replace/pdsticker2",
	["unioncity2/decals/courtstuff"] = "replace/courtstuff",
	["models/uc2/propper/gas_station_logo"] = "replace/gas_station_logo",
	["models/uc2/propper/gas_station_prices"] = "replace/gas_station_prices",
	["models/uc2/props_rooftop/billboard_a"] = "replace/billboard_a",
	["models/uc2/props_rooftop/billboard_b"] = "replace/billboard_b",
	["models/uc2/props_rooftop/billboard_e"] = "replace/billboard_e",
	["models/uc2/props_rooftop/billboard_c"] = "replace/billboard_c",
	["models/uc2/props_rooftop/billboard_h"] = "replace/billboard_h",
	["models/uc2/props_rooftop/billboard_g"] = "replace/billboard_g",
	["models/uc2/props_rooftop/billboard_f"] = "replace/billboard_f",
	["models/uc2/props_fastfood/kitchen03"] = "replace/kitchen03",
	["models/uc2/props_stores/magazinerack"] = "gbskins/magazinerack",
	["models/uc2/propper/votebane"] = "replace/votebane",
	["models/uc2/propper/standingbill02"] = "replace/standingbill02",
	["models/props/commercial/cigarettedisplay"] = "replace/cigarettedisplay",
	["models/noirrebuild/signimpound/impoundsign"] = "replace/impoundsign",
	["models/props_stores/candyboxes"] = "replace/candyboxes",
	--fall
	["models/uc2/props_skybox/distanttrees"] = "replace/fall/distanttrees",
	["models/uc2/props_skybox/treelinedistant"] = "replace/fall/treelinedistant",
	["models/uc2/propper/treeline_a"] = "replace/fall/treeline_a",
	["models/uc2/props_skybox/treeline_a"] = "replace/fall/treeline_a",
	["models/uc2/props_foliage/oaktreeleaves_d"] = "replace/fall/oaktreeleaves_s",
	["models/uc2/props_foliage/bush02"] = "replace/fall/bush02",
	["models/uc2/props_skybox/grass"] = "replace/fall/grass",
	["unioncity2/floors/grass"] = "replace/fall/grass",
	["unioncity2/floors/parkcobbles"] = "replace/fall/grass",
	["unioncity2/floors/parkdirttograss"] = "unioncity2/floors/dirt",
	["models/uc2/propper/hedgerow"] = "replace/fall/hedgerow",
	["models/uc2/propper/bush01"] = "replace/fall/hedgerow",
	["models/uc2/props_unioncity/ground_detail"] = "replace/fall/ground_detail",
	["models/props_junk/garbage003a_01"] = "Models/props_junk/newspaper001b_03",
}

local second_mats = {
	["unioncity2/floors/parkdirttograss"] = "replace/fall/grass",
}

local color_mats = {}

local mod_mat = {
	["unioncity2/floors/checkered_floor"] = function(mat)
		mat = Material(mat)
		mat:SetVector("$reflectivity", Vector(1, 1, 1))
	end
}

SW.Leaves = SW.Leaves or {}
if SW.Sound then SW.Sound:Stop() end
SW.Sound = nil
SW.VolumeMultiplier = 0.4
SW.SoundVolume = 0
SW.SkyboxVisible = false
SW.IsOutsideFrame = false
SW.Frame = 0

--[[---------------------------------------------------------------------------
Random weather
0 - clear
1 - wind
2 - wind with snow
3 - wind with heavy snow
All cold types make players freeze faster outside (cold = {comfort 0 rate, comfort 1 rate})
---------------------------------------------------------------------------]]
SW.WEATHER_CLEAR = 0
SW.WEATHER_WIND = 1
SW.WEATHER_SNOW = 2
SW.WEATHER_HEAVYSNOW = 3

SW.ColdChance = 0.35 -- chance to start cold weather on every check while clear
SW.CheckInterval = {600, 1200} -- seconds between weather checks while clear

SW.WeatherTypes = {
	[SW.WEATHER_CLEAR] = {
		name = "Ясно",
		cold = {4, 2},
		wind = {0, 0},
		gust = {0, 0},
		snow = 0,
		sound = 0,
	},
	[SW.WEATHER_WIND] = {
		name = "Ветер",
		weight = 40, -- pick chance among cold types
		duration = {600, 1200},
		cold = {7, 4},
		env = {minwind = 90, maxwind = 110, mingust = 160, maxgust = 260, mingustdelay = 4, maxgustdelay = 12, gustduration = 4, gustdirchange = 30},
		wind = {90, 110},
		gust = {160, 260},
		gustchance = 0.25,
		snow = 0,
		sound = 0.8,
	},
	[SW.WEATHER_SNOW] = {
		name = "Снег",
		weight = 40,
		duration = {600, 1500},
		cold = {9, 5},
		env = {minwind = 90, maxwind = 110, mingust = 160, maxgust = 260, mingustdelay = 4, maxgustdelay = 12, gustduration = 4, gustdirchange = 30},
		wind = {90, 110},
		gust = {160, 260},
		gustchance = 0.25,
		snow = 1, -- snow particle multiplier
		sound = 0.8,
	},
	[SW.WEATHER_HEAVYSNOW] = {
		name = "Метель",
		weight = 20,
		duration = {300, 900},
		cold = {12, 7},
		env = {minwind = 130, maxwind = 170, mingust = 240, maxgust = 340, mingustdelay = 2, maxgustdelay = 8, gustduration = 5, gustdirchange = 45},
		wind = {130, 170},
		gust = {240, 340},
		gustchance = 0.35,
		snow = 3,
		sound = 1,
	},
}

function SW.GetWeather()
	return GetGlobalInt("SW_Weather", SW.WEATHER_CLEAR)
end

function SW.GetWeatherData(id)
	return SW.WeatherTypes[id or SW.GetWeather()] or SW.WeatherTypes[SW.WEATHER_CLEAR]
end

-- any wind/snow type
function SW.IsColdWeather()
	return SW.GetWeather() ~= SW.WEATHER_CLEAR
end

function SW.IsSnowing()
	return SW.GetWeatherData().snow > 0
end

function SW.GetWind()
	return GetGlobalVector("SW_Wind", vector_origin)
end

if SERVER then
	local wind_yaw

	local function getEnvWinds()
		local winds = ents.FindByClass("env_wind")

		if #winds == 0 then
			local w = ents.Create("env_wind")
			if IsValid(w) then
				w:SetKeyValue("minwind", 10)
				w:SetKeyValue("maxwind", 20)
				w:SetKeyValue("mingust", 20)
				w:SetKeyValue("maxgust", 40)
				w:SetKeyValue("windradius", -1)
				w:Spawn()
				w:Activate()
				winds = {w}
			end
		end

		return winds
	end

	local calm_fallback = {
		minwind = 10,
		maxwind = 20,
		mingust = 20,
		maxgust = 40,
		mingustdelay = 10,
		maxgustdelay = 20,
		gustduration = 5,
		gustdirchange = 20,
	}

	-- env = keyvalues table, nil restores map values
	function SW.ApplyEnvWind(env)
		if not SW.MapReady then return end

		for _, w in ipairs(getEnvWinds()) do
			if not w.SWOriginal then
				local kv = w:GetKeyValues()
				w.SWOriginal = {}

				for k in pairs(calm_fallback) do
					w.SWOriginal[k] = kv[k] or calm_fallback[k]
				end
			end

			for k, v in pairs(env or w.SWOriginal) do
				if v ~= nil then
					w:SetKeyValue(k, tostring(v))
				end
			end

			if not wind_yaw then
				wind_yaw = w:GetAngles().y
			end
		end
	end

	local function updateWind()
		local data = SW.GetWeatherData()

		if not data.env then
			SetGlobalVector("SW_Wind", vector_origin)
			return
		end

		wind_yaw = (wind_yaw or math.random(0, 360)) + math.Rand(-15, 15)

		local range = math.random() < (data.gustchance or 0) and data.gust or data.wind
		local speed = math.Rand(range[1], range[2])
		local dir = Angle(0, wind_yaw, 0):Forward()

		SetGlobalVector("SW_Wind", dir * speed)
	end

	timer.Create("SW.WindUpdate", 4, 0, updateWind)

	hook.Add("InitPostEntity", "SW.EnvWind", function()
		SW.MapReady = true
		SW.ApplyEnvWind(SW.GetWeatherData().env)
	end)

	hook.Add("PostCleanupMap", "SW.EnvWind", function()
		SW.ApplyEnvWind(SW.GetWeatherData().env)
	end)

	if GAMEMODE and #ents.GetAll() > 0 then
		SW.MapReady = true
	end

	local function pickColdWeather()
		local total = 0

		for id, data in pairs(SW.WeatherTypes) do
			total = total + (data.weight or 0)
		end

		local roll = math.Rand(0, total)

		for id, data in SortedPairs(SW.WeatherTypes) do
			if not data.weight then continue end
			roll = roll - data.weight
			if roll <= 0 then return id end
		end

		return SW.WEATHER_SNOW
	end

	function SW.SetWeather(id, duration)
		if not SW.WeatherTypes[id] then id = SW.WEATHER_CLEAR end

		local data = SW.WeatherTypes[id]
		SetGlobalInt("SW_Weather", id)
		SW.ApplyEnvWind(data.env)
		updateWind()
		timer.Remove("SW.WeatherCycle")

		local range = data.duration or SW.CheckInterval
		local delay = duration or math.random(range[1], range[2])

		timer.Create("SW.WeatherCycle", delay, 1, function()
			if SW.IsColdWeather() then
				SW.SetWeather(SW.WEATHER_CLEAR)
			elseif math.random() < SW.ColdChance then
				SW.SetWeather(pickColdWeather())
			else
				SW.SetWeather(SW.WEATHER_CLEAR)
			end
		end)
	end

	if not timer.Exists("SW.WeatherCycle") then
		SW.SetWeather(SW.WEATHER_CLEAR)
	end

	-- sw_weather [0-3] [seconds]; no args cycles to the next type
	concommand.Add("sw_weather", function(ply, _, args)
		if IsValid(ply) and not ply:IsSuperAdmin() then return end
		local id = tonumber(args[1] or "") or ((SW.GetWeather() + 1) % (SW.WEATHER_HEAVYSNOW + 1))
		SW.SetWeather(id, tonumber(args[2] or ""))
		print("[SW] Weather set to " .. SW.GetWeatherData(id).name .. " (" .. id .. ")")
	end)
end

if CLIENT then
	local CubemapMats
	local rot = 0

	local function ChangeSkyTexture(skybox)
		CubemapMats = {Material(skybox .. "ft"), Material(skybox .. "rt"), Material(skybox .. "bk"), Material(skybox .. "lf"), Material(skybox .. "up"), Material(skybox .. "dn"),}

		local rt = GetRenderTarget("skybox_foggation_renderation", ScrW(), ScrH())
		render.PushRenderTarget(rt)
		render.Clear(0, 0, 0, 0)
		cam.Start2D()
		surface.SetDrawColor(255, 255, 255, 255)
		surface.SetMaterial(CubemapMats[1])
		surface.DrawTexturedRect(0, 0, ScrW() * 0.25, ScrH())
		surface.SetMaterial(CubemapMats[2])
		surface.DrawTexturedRect(ScrW() * 0.25, 0, ScrW() * 0.25, ScrH())
		surface.SetMaterial(CubemapMats[3])
		surface.DrawTexturedRect(ScrW() * 0.5, 0, ScrW() * 0.25, ScrH())
		surface.SetMaterial(CubemapMats[4])
		surface.DrawTexturedRect(ScrW() * 0.75, 0, ScrW() * 0.25, ScrH())
		cam.End2D()
		render.CapturePixels()
		render.PopRenderTarget()
	end

	local sblist = {
		{"skybox/sky_fema_hdr", -130},
		{"skybox/sky_benzyn_hdr", 0},
		{"skybox/sky_day03_04_hdr", 45},
		{"skybox/sky_day01_01_hdr", -60},
		{"skybox/sky_day02_06_hdr", 160},
		{"skybox/sky_day02_07_hdr", 210},
	}

	local size = 16
	local matr = Matrix()
	local sky = 1
	local rainfx = false

	local function RaplaceTextures()
		for k, v in pairs(mod_mat) do
			v(k)
		end

		for k, v in pairs(replace_mats) do
			local mat = Material(k)
			mat:SetTexture("$basetexture", v)

			if second_mats[k] then
				mat:SetTexture("$basetexture2", second_mats[k] or "")
			end

			if color_mats[k] then
				mat:SetVector("$color2", color_mats[k])
			end
		end

		sky = GetGlobalVar("Sky_Box", 1)

		if sky > 0 and sblist[sky] then
			ChangeSkyTexture(sblist[sky][1])
			rot = sblist[sky][2]
		end
	end

	if GAMEMODE then
		RaplaceTextures()
	end

	hook.Add("InitPostEntity", "second_mats_replacer", function()
		RaplaceTextures()

		timer.Simple(10, function()
			RaplaceTextures()
		end)

		timer.Simple(60, function()
			RaplaceTextures()
		end)
	end)

	hook.Add("PostDraw2DSkyBox", "SkyRandomizer", function()
		if not CubemapMats then return end
		matr:SetAngles(Angle(0, rot, 0))
		matr:SetTranslation(EyePos())
		cam.Start3D(EyePos(), RenderAngles())
		cam.PushModelMatrix(matr)
		render.OverrideDepthEnable(false, true)
		render.SetMaterial(CubemapMats[1])
		render.DrawQuadEasy(Vector(1, 0, 0) * size, Vector(-1, 0, 0), size * 2, size * 2, color_white, 180)
		render.SetMaterial(CubemapMats[4])
		render.DrawQuadEasy(Vector(0, -1, 0) * size, Vector(0, 1, 0), size * 2, size * 2, color_white, 180)
		render.SetMaterial(CubemapMats[3])
		render.DrawQuadEasy(Vector(-1, 0, 0) * size, Vector(1, 0, 0), size * 2, size * 2, color_white, 180)
		render.SetMaterial(CubemapMats[2])
		render.DrawQuadEasy(Vector(0, 1, 0) * size, Vector(0, -1, 0), size * 2, size * 2, color_white, 180)
		render.SetMaterial(CubemapMats[5])
		render.DrawQuadEasy(Vector(0, 0, 1) * size, Vector(0, 0, -1), size * 2, size * 2, color_white, 270)
		render.SetMaterial(CubemapMats[6])
		render.DrawQuadEasy(Vector(0, 0, -1) * size, Vector(0, 0, 1), size * 2, size * 2, color_white, 90)
		render.OverrideDepthEnable(false, false)
		cam.PopModelMatrix()
		cam.End3D()
	end)

	local skyeffects = {
		[1] = function()
			DrawBloom(0, 0.12, 5, 11.28, 2, 3.27, 1, 1, 1)
		end,
		[2] = function()
			DrawBloom(0, 0.17, 3.6, 1.8, 1, 1.32, 0.9, 0.57, 0.01)
		end,
	}

	hook.Add("RenderScreenspaceEffects", "SkyRandomizer", function()
		if skyeffects[sky] then
			skyeffects[sky]()
		end
	end)

	CreateClientConVar("fall_rain", "1", true, false)
	CreateClientConVar("fall_maxleaves", "3", true, false)
	CreateClientConVar("fall_timer", "10", true, false)

	net.Receive("S2C_Union_Spawn", function()
		local lply = LocalPlayer()
		if not IsValid(lply) or not GetConVar("fall_rain"):GetBool() then return end

		for i = 1, 5 do
			ParticleEffect("rain_player", lply:GetPos(), Angle(0, 0, 0), lply)
		end
	end)

	timer.Create("PlayerBreath", 5, 0, function()
		local lply = LocalPlayer()
		if not IsValid(lply) then return end

		for _, ent in ipairs(player.GetAll()) do
			if not IsValid(ent) or not DarkRP.InRange(ent, lply, 300) then continue end

			timer.Simple(math.Rand(0, 2), function()
				if not IsValid(ent) or not ent:Alive() or ent:getDarkRPVar("unconscious") or ent:WaterLevel() > 0 or not DarkRP.IsOutside(ent:GetPos()) then return end
				if ent:GetMoveType() == MOVETYPE_NOCLIP or IsValid(ent.pk_pill_ent) then return end
				local i = ent:LookupAttachment("mouth")
				if not i then return end
				local att = ent:GetAttachment(i)
				if not att then return end
				local pos, ang = att.Pos, att.Ang

				if not ent.hookah_ef then
					ent.hookah_ef = ParticleEmitter(ent:GetPos())
				end

				if ent.hookah_ef then
					local particle = ent.hookah_ef:Add("particle/particle_smokegrenade", pos)
					if not particle then return end
					particle:SetVelocity(ang:Forward() * 5)
					particle:SetDieTime(math.Rand(2, 3))
					particle:SetStartAlpha(77)
					particle:SetEndAlpha(0)
					particle:SetColor(255, 255, 255)
					particle:SetStartSize(math.random(1, 2))
					particle:SetEndSize(math.random(3, 6))
					particle:SetRoll(math.Rand(0, 360))
					particle:SetAirResistance(90)
					particle:SetGravity(VectorRand() * 2 + ang:Forward() * math.random(3, 5))
				end
			end)
		end
	end)

	local function updateView()
		local lply = LocalPlayer()
		local view = lply:GetViewEntity()

		if view == lply then
			local s = hook.Call("CalcView", GAMEMODE, lply, lply:EyePos(), lply:EyeAngles(), 75)
			SW.ViewPos = s and s.origin
			SW.ViewAng = s and s.angles
		elseif IsValid(view) then
			SW.ViewPos = view:GetPos()
			SW.ViewAng = view:GetAngles()
		end

		if not SW.ViewPos or not SW.ViewAng then
			SW.ViewPos = lply:EyePos()
			SW.ViewAng = lply:EyeAngles()
		end
	end

	-- Snowfall particles + smoothed wind
	SW.WindVel = SW.WindVel or Vector(0, 0, 0)

	hook.Add("Think", "SW.WindSmooth", function()
		local target = SW.GetWind()
		local ft = math.min(FrameTime() * 0.6, 1)
		SW.WindVel.x = Lerp(ft, SW.WindVel.x, target.x)
		SW.WindVel.y = Lerp(ft, SW.WindVel.y, target.y)
	end)

	timer.Create("SW.Snow", 1, 0, function()
		local lply = LocalPlayer()
		rainfx = SW.IsSnowing()
		if not rainfx or not IsValid(lply) then return end
		if not GetConVar("fall_rain"):GetBool() then return end

		updateView()

		if not IsValid(SW.Emitter2D) then SW.Emitter2D = ParticleEmitter(SW.ViewPos) end
		if not IsValid(SW.Emitter3D) then SW.Emitter3D = ParticleEmitter(SW.ViewPos, true) end
		SW.Emitter2D:SetPos(SW.ViewPos)
		SW.Emitter3D:SetPos(SW.ViewPos)

		local drop = EffectData()
		drop:SetOrigin(SW.ViewPos)
		drop:SetMagnitude(SW.GetWeatherData().snow) -- heavy snow spawns more flakes
		util.Effect("sw_snow", drop)
	end)

	-- Wind sound outside while windy/snowing
	local wind_sound = "ambient/wind/wind_rooftop1.wav"
	local gust_sounds = {"ambient/wind/windgust.wav", "ambient/wind/windgust_strong.wav", "ambient/wind/wind_med1.wav", "ambient/wind/wind_med2.wav"}
	local next_gust = 0

	timer.Create("SW.WindSound", 0.2, 0, function()
		local lply = LocalPlayer()
		if not IsValid(lply) then return end

		local target = 0
		local wvol = SW.GetWeatherData().sound or 0

		if wvol > 0 and not (CURRENT_TERRITORY and CURRENT_TERRITORY.nozone) then
			local veh = lply:GetVehicle()
			local outside = DarkRP.IsOutside(lply:EyePos())

			if outside then
				target = IsValid(veh) and wvol * 0.3 or wvol
			else
				target = wvol * 0.12
			end
		end

		target = target * SW.VolumeMultiplier
		SW.SoundVolume = math.Approach(SW.SoundVolume, target, 0.05)

		if SW.SoundVolume <= 0 then
			if SW.Sound and SW.Sound:IsPlaying() then
				SW.Sound:Stop()
			end
			return
		end

		if not SW.Sound then
			SW.Sound = CreateSound(lply, wind_sound)
			SW.Sound:SetSoundLevel(0)
		end

		if not SW.Sound:IsPlaying() then
			SW.Sound:PlayEx(SW.SoundVolume, 100)
		end

		SW.Sound:ChangeVolume(SW.SoundVolume, 0.2)

		if target >= 0.5 and next_gust < CurTime() then
			next_gust = CurTime() + math.Rand(8, 25)
			lply:EmitSound(gust_sounds[math.random(#gust_sounds)], 0, math.random(90, 110), SW.SoundVolume * 0.6)
		end
	end)

	local fog = 155

	hook.Remove("SetupWorldFog", "SW.SetupWorldFog", function()
		if not rainfx or (CURRENT_TERRITORY and CURRENT_TERRITORY.nozone) then return end
		render.FogMode(MATERIAL_FOG_LINEAR)
		render.FogStart(0)
		render.FogEnd(3250)
		render.FogMaxDensity(.3)
		render.FogColor(fog, fog, fog)

		return true
	end)

	hook.Remove("SetupSkyboxFog", "SW.SetupSkyboxFog", function()
		if not rainfx or (CURRENT_TERRITORY and CURRENT_TERRITORY.nozone) then return end
		render.FogMode(MATERIAL_FOG_LINEAR)
		render.FogStart(0)
		render.FogEnd(1)
		render.FogMaxDensity(.3)
		render.FogColor(fog, fog, fog)

		return true
	end)
end
