--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

function ENT:Initialize()
	if not self:GetModel() or self:GetModel() == "" or self:GetModel() == "models/error.mdl" then
		self:SetModel("models/props_c17/oildrum001.mdl")
	end

	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)

	self.ActiveSpawns = {}
	self.NextSpawnTime = 0
end

function ENT:SetOptions(ply, delay, undoDelay, key, undoKey, disgrav, disdrag, addvel, hideprops)
	if self.SpawnDownID then
		numpad.Remove(self.SpawnDownID)
		self.SpawnDownID = nil
	end
	if self.UndoDownID then
		numpad.Remove(self.UndoDownID)
		self.UndoDownID = nil
	end

	self.ply = ply
	self.delay = tonumber(delay) or 0.2
	self.undo_delay = tonumber(undoDelay) or 10
	self.key = tonumber(key) or -1
	self.undo_key = tonumber(undoKey) or -1
	self.disgrav = tobool(disgrav)
	self.disdrag = tobool(disdrag)
	self.addvel = tobool(addvel)
	self.hideprops = tobool(hideprops)

	if IsValid(ply) then
		if self.key >= 0 then
			self.SpawnDownID = numpad.OnDown(ply, self.key, "AdvDupe2_ContrSpawnerSpawn", self)
		end
		if self.undo_key >= 0 then
			self.UndoDownID = numpad.OnDown(ply, self.undo_key, "AdvDupe2_ContrSpawnerUndo", self)
		end
	end
end

function ENT:SetDupeInfo(headEnt, entityTable, constraintTable)
	self.HeadEnt = istable(headEnt) and table.Copy(headEnt) or nil
	self.EntityTable = istable(entityTable) and table.Copy(entityTable) or {}
	self.ConstraintTable = istable(constraintTable) and table.Copy(constraintTable) or {}
	self.BaseSpawnerAng = self:GetAngles()
end

function ENT:AddGhosts(ply)
	-- Совместимость со старым вызовом MakeContraptionSpawner из stools/advdupe2.lua
	if not IsValid(ply) then return end
end

function ENT:ClearOldestBatch()
	local batch = table.remove(self.ActiveSpawns, 1)
	if not istable(batch) then return end

	for i = 1, #batch do
		if IsValid(batch[i]) then
			batch[i]:Remove()
		end
	end
end

function ENT:ClearAllBatches()
	for i = #self.ActiveSpawns, 1, -1 do
		local batch = self.ActiveSpawns[i]
		if istable(batch) then
			for k = 1, #batch do
				if IsValid(batch[k]) then
					batch[k]:Remove()
				end
			end
		end
		self.ActiveSpawns[i] = nil
	end
end

function ENT:TriggerSpawn(ply)
	ply = IsValid(ply) and ply or self.ply
	if not IsValid(ply) then return false end
	if not istable(self.EntityTable) or next(self.EntityTable) == nil then return false end

	local now = CurTime()
	if now < (self.NextSpawnTime or 0) then return false end
	self.NextSpawnTime = now + math.max(tonumber(self.delay) or 0.2, 0.2)

	-- Полная проверка антиспама FPP
	if FPP and FPP.AntiSpam and FPP.AntiSpam.DuplicatorAllowed then
		if not FPP.AntiSpam.DuplicatorAllowed(ply) then
			return false
		end
	end

	local spawnerVel = Vector(0, 0, 0)
	local spawnerPhys = self:GetPhysicsObject()
	if self.addvel and IsValid(spawnerPhys) then
		spawnerVel = spawnerPhys:GetVelocity()
	end

	local originPos = self:GetPos()
	local originAng = self:GetAngles() - (self.BaseSpawnerAng or Angle(0, 0, 0))

	local createdByOld = {}
	local batch = {}

	for oldIdx, entData in pairs(self.EntityTable) do
		if istable(entData) and isstring(entData.Class) and entData.Class ~= "" then
			local entCopy = table.Copy(entData)
			local wPos, wAng = LocalToWorld(
				AdvDupe2.SanitizeVector(entData.Pos or Vector(0, 0, 0)),
				AdvDupe2.SanitizeAngle(entData.Angle or Angle(0, 0, 0)),
				originPos,
				originAng
			)

			entCopy.Pos = AdvDupe2.SanitizeVector(wPos)
			entCopy.Angle = AdvDupe2.SanitizeAngle(wAng)
			entCopy.Ang = Angle(entCopy.Angle.p, entCopy.Angle.y, entCopy.Angle.r)

			if istable(entCopy.PhysicsObjects) then
				for _, pd in pairs(entCopy.PhysicsObjects) do
					if istable(pd) then
						local pPos, pAng = LocalToWorld(
							AdvDupe2.SanitizeVector(pd.Pos or entData.Pos or Vector(0, 0, 0)),
							AdvDupe2.SanitizeAngle(pd.Angle or entData.Angle or Angle(0, 0, 0)),
							originPos,
							originAng
						)
						pd.Pos = AdvDupe2.SanitizeVector(pPos)
						pd.Angle = AdvDupe2.SanitizeAngle(pAng)
					end
				end
			end

			if not (AdvDupe2.IsModelBlockedByFPP and AdvDupe2.IsModelBlockedByFPP(entCopy.Class, entCopy.Model)) and AdvDupe2.CanPasteAtPos(ply, entCopy.Pos) then
				local ent = duplicator.CreateEntityFromTable(ply, entCopy)
				if IsValid(ent) then
					createdByOld[oldIdx] = ent
					batch[#batch + 1] = ent

					if self.hideprops then
						ent:SetNoDraw(true)
					end

					local phys = ent:GetPhysicsObject()
					if IsValid(phys) then
						if self.disgrav then phys:EnableGravity(false) end
						if self.disdrag then phys:EnableDrag(false) end
						phys:EnableMotion(true)
						phys:Wake()
						if self.addvel then
							phys:AddVelocity(spawnerVel)
						end
					end

					ply:AddCleanup("AdvDupe2", ent)
				end
			end
		end
	end

	if istable(self.ConstraintTable) and duplicator and duplicator.CreateConstraintFromTable then
		local function applyConstraints()
			for i = 1, #self.ConstraintTable do
				local cData = self.ConstraintTable[i]
				if istable(cData) and isstring(cData.Type) and istable(cData.Entity) then
					local cCopy = table.Copy(cData)
					local okRefs = true

					for _, ref in pairs(cCopy.Entity) do
						if istable(ref) then
							if ref.World or ref.Index == 0 then
								ref.Entity = game.GetWorld()
							else
								local mapped = createdByOld[ref.Index]
								if not IsValid(mapped) then
									okRefs = false
									break
								end
								ref.Entity = mapped
							end
						end
					end

					if okRefs then
						pcall(duplicator.CreateConstraintFromTable, cCopy, createdByOld)
					end
				end
			end
		end

		if FPP and FPP.WithDupe then
			FPP.WithDupe(applyConstraints)
		else
			applyConstraints()
		end
	end

	if #batch > 0 then
		self.ActiveSpawns[#self.ActiveSpawns + 1] = batch
		local uDelay = tonumber(self.undo_delay) or 0
		if uDelay > 0 then
			timer.Simple(uDelay, function()
				if not istable(batch) then return end
				for i = 1, #batch do
					if IsValid(batch[i]) then
						batch[i]:Remove()
					end
				end
			end)
		end
	end

	return #batch > 0
end

function ENT:OnRemove()
	if self.SpawnDownID then
		numpad.Remove(self.SpawnDownID)
		self.SpawnDownID = nil
	end
	if self.UndoDownID then
		numpad.Remove(self.UndoDownID)
		self.UndoDownID = nil
	end
	self:ClearAllBatches()
end

numpad.Register("AdvDupe2_ContrSpawnerSpawn", function(ply, spawner)
	if not IsValid(spawner) then return end
	spawner:TriggerSpawn(ply)
end)

numpad.Register("AdvDupe2_ContrSpawnerUndo", function(_, spawner)
	if not IsValid(spawner) then return end
	spawner:ClearOldestBatch()
end)
