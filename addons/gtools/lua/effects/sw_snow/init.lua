--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
SW = SW or {}

SW.SnowHeightMax = 700
SW.SnowRadius = 1200
SW.SnowCount = 20 -- flakes per second at snow multiplier 1
SW.SnowDieTime = 15
SW.MaxParticles = 4500
SW.SnowFallSpeed = 80
SW.SnowLandFade = {1, 3} -- seconds a landed flake lies still before it is gone

local vector_zero = Vector(0, 0, 0)

-- stop on the ground and fade out
local function onLand(pa)
	pa:SetVelocity(vector_zero)
	pa:SetGravity(vector_zero)
	pa:SetRollDelta(0)
	pa:SetLifeTime(0)
	pa:SetDieTime(math.Rand(SW.SnowLandFade[1], SW.SnowLandFade[2]))
	pa:SetStartAlpha(200)
	pa:SetEndAlpha(0)
end

function EFFECT:Init(data)
	if not SW.Emitter2D then return end
	if SW.Emitter2D:GetNumActiveParticles() + SW.Emitter3D:GetNumActiveParticles() > SW.MaxParticles then return end

	local mult = data:GetMagnitude()
	if not mult or mult <= 0 then mult = 1 end

	local heavy = mult > 1
	local wind = SW.WindVel or Vector(20, 20, 0)
	-- spawn upwind so drifting snow passes over the viewer
	local upwind = Vector(-wind.x, -wind.y, 0) * (SW.SnowHeightMax / SW.SnowFallSpeed) * 0.5

	for i = 1, math.Round(SW.SnowCount * mult) do
		local r = math.random(0, SW.SnowRadius)
		local t = math.Rand(-math.pi, math.pi)
		local pos = data:GetOrigin() + upwind + Vector(math.cos(t) * r, math.sin(t) * r, SW.SnowHeightMax)

		if DarkRP.IsOutside(pos) then
			local p = SW.Emitter2D:Add("particle/particle_smokegrenade", pos)
			if not p then break end

			local flutter = math.Rand(0.7, 1.3) -- lighter flakes get carried more
			local size = heavy and math.Rand(1, 2) or 1

			p:SetVelocity(Vector(wind.x * flutter + math.random(-5, 5), wind.y * flutter + math.random(-5, 5), -SW.SnowFallSpeed * (heavy and 1.2 or 1)))
			p:SetRoll(math.random(-360, 360))
			p:SetRollDelta(math.Rand(-1, 1))
			p:SetDieTime(SW.SnowDieTime)
			p:SetStartAlpha(200)
			p:SetEndAlpha(200)
			p:SetStartSize(size)
			p:SetEndSize(size)
			p:SetColor(255, 255, 255)
			p:SetCollide(true)
			p:SetBounce(0)

			local landed = false

			p:SetCollideCallback(function(pa)
				if landed then return end
				landed = true
				onLand(pa)
			end)

			-- follow wind changes (gusts) while falling
			p:SetThinkFunction(function(pa)
				if landed then return end

				local w = SW.WindVel
				if w then
					local v = pa:GetVelocity()
					v.x = Lerp(0.3, v.x, w.x * flutter + math.random(-10, 10))
					v.y = Lerp(0.3, v.y, w.y * flutter + math.random(-10, 10))
					pa:SetVelocity(v)
				end

				pa:SetNextThink(CurTime() + 0.25)
			end)
			p:SetNextThink(CurTime() + 0.25)
		end
	end
end

function EFFECT:Think()
	return false
end

function EFFECT:Render()
end
