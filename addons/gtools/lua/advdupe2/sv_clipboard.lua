--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

if not SERVER then return end

local MAX_GHOSTS_PACKET = 450
local MAX_COORD = 32768
local MAX_SCALE = 10
local MAX_MASS = 50000

local copyBlacklist = {
	worldspawn = true,
	player = true,
	gmod_anchor = true,
	predicted_viewmodel = true,
	gmod_hands = true
}

local function isFiniteNumber(n)
	return isnumber(n) and n == n and n > -math.huge and n < math.huge
end

local function clampCoord(n)
	if not isFiniteNumber(n) then return 0 end
	return math.Clamp(n, -MAX_COORD, MAX_COORD)
end

local function clampAngleComp(n)
	if not isFiniteNumber(n) then return 0 end
	n = n % 360
	if n > 180 then n = n - 360 end
	return n
end

function AdvDupe2.SanitizeVector(v)
	if not isvector(v) then return Vector(0, 0, 0) end
	return Vector(clampCoord(v.x), clampCoord(v.y), clampCoord(v.z))
end

function AdvDupe2.SanitizeAngle(a)
	if not isangle(a) then return Angle(0, 0, 0) end
	return Angle(clampAngleComp(a.p), clampAngleComp(a.y), clampAngleComp(a.r))
end

-- Оставляем в таблице только типы, сериализуемые sh_codec.lua (без живых Entity / PhysObj / функций)
local function cleanCodecTable(tbl, visited)
	if not istable(tbl) then return {} end
	visited = visited or {}
	if visited[tbl] then return visited[tbl] end

	local out = {}
	visited[tbl] = out

	for k, v in pairs(tbl) do
		local kt = type(k)
		if kt == "string" or (kt == "number" and isFiniteNumber(k)) or kt == "boolean" then
			local vt = type(v)
			if vt == "boolean" or vt == "string" then
				out[k] = v
			elseif vt == "number" then
				if isFiniteNumber(v) then
					out[k] = v
				end
			elseif isvector(v) then
				out[k] = AdvDupe2.SanitizeVector(v)
			elseif isangle(v) then
				out[k] = AdvDupe2.SanitizeAngle(v)
			elseif vt == "table" then
				out[k] = cleanCodecTable(v, visited)
			end
		end
	end

	return out
end

AdvDupe2.CleanCodecTable = cleanCodecTable

-- Можно ли копировать предмет дупликатором
function AdvDupe2.duplicator.IsCopyable(ent)
	if not IsValid(ent) then return false end
	if ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() then return false end
	if ent.IsWorld and ent:IsWorld() then return false end
	if ent.CreatedByMap and ent:CreatedByMap() then return false end
	if ent.MapCreationID and ent:MapCreationID() > 0 then return false end
	if ent.PermaProps or ent.PermaCar or ent.DoNotDuplicate then return false end
	if ent:IsWeapon() and IsValid(ent:GetOwner()) then return false end

	local cls = string.lower(ent:GetClass() or "")
	if cls == "" or copyBlacklist[cls] then return false end

	return true
end

-- Проверка владельца связанного предмета при обходе соединений: не захватывать чужие пропы
local function canIncludeLinkedEntity(rootOwner, ent)
	if not AdvDupe2.duplicator.IsCopyable(ent) then return false end
	if IsValid(rootOwner) and rootOwner:IsPlayer() and not rootOwner:IsSuperAdmin() then
		local owner = ent.CPPIGetOwner and ent:CPPIGetOwner() or nil
		if owner ~= rootOwner then
			return false
		end
	end
	return true
end

-- Снимок одного предмета в локальных координатах относительно (originPos, Angle(0, 0, 0))
local function captureEntityData(ent, originPos)
	originPos = AdvDupe2.SanitizeVector(originPos or Vector(0, 0, 0))
	local zeroAng = Angle(0, 0, 0)

	local raw = nil
	if duplicator and duplicator.CopyEntTable then
		raw = duplicator.CopyEntTable(ent)
	end

	local data = istable(raw) and cleanCodecTable(raw) or {}
	data.Class = ent:GetClass()
	data.Model = ent:GetModel() or "models/error.mdl"
	data.Skin = ent:GetSkin() or 0
	data.ColGroup = ent:GetCollisionGroup() or 0
	data.Name = ent:GetName() or ""

	local scale = ent:GetModelScale() or 1
	if isFiniteNumber(scale) and scale ~= 1 then
		data.ModelScale = math.Clamp(scale, 0.1, MAX_SCALE)
	end

	local mat = ent:GetMaterial() or ""
	if mat ~= "" then
		data.Material = mat
	end

	local col = ent:GetColor()
	if istable(col) then
		data.Color = {
			r = math.Clamp(tonumber(col.r) or 255, 0, 255),
			g = math.Clamp(tonumber(col.g) or 255, 0, 255),
			b = math.Clamp(tonumber(col.b) or 255, 0, 255),
			a = math.Clamp(tonumber(col.a) or 255, 0, 255)
		}
	end

	local lpos, lang = WorldToLocal(ent:GetPos(), ent:GetAngles(), originPos, zeroAng)
	data.Pos = AdvDupe2.SanitizeVector(lpos)
	data.Angle = AdvDupe2.SanitizeAngle(lang)

	-- Снимок всех физик-костей (минимум [0], как требует AdvDupe2.CheckValidDupe)
	local physTable = {}
	local physCount = ent.GetPhysicsObjectCount and ent:GetPhysicsObjectCount() or 0

	if physCount and physCount > 0 then
		for k = 0, physCount - 1 do
			local phys = ent.GetPhysicsObjectNum and ent:GetPhysicsObjectNum(k) or (k == 0 and ent:GetPhysicsObject() or nil)
			if IsValid(phys) then
				local pPos, pAng = WorldToLocal(phys:GetPos(), phys:GetAngles(), originPos, zeroAng)
				physTable[k] = {
					Pos = AdvDupe2.SanitizeVector(pPos),
					Angle = AdvDupe2.SanitizeAngle(pAng),
					Frozen = not phys:IsMoveable(),
					Sleep = phys.IsAsleep and phys:IsAsleep() or false
				}
			else
				physTable[k] = {
					Pos = Vector(data.Pos.x, data.Pos.y, data.Pos.z),
					Angle = Angle(data.Angle.p, data.Angle.y, data.Angle.r),
					Frozen = true
				}
			end
		end
	end

	if not physTable[0] then
		local phys = ent:GetPhysicsObject()
		if IsValid(phys) then
			local pPos, pAng = WorldToLocal(phys:GetPos(), phys:GetAngles(), originPos, zeroAng)
			physTable[0] = {
				Pos = AdvDupe2.SanitizeVector(pPos),
				Angle = AdvDupe2.SanitizeAngle(pAng),
				Frozen = not phys:IsMoveable()
			}
		else
			physTable[0] = {
				Pos = Vector(data.Pos.x, data.Pos.y, data.Pos.z),
				Angle = Angle(data.Angle.p, data.Angle.y, data.Angle.r),
				Frozen = true
			}
		end
	end

	data.PhysicsObjects = physTable

	-- Родительская связь для опции advdupe2_paste_parents
	local parent = ent:GetParent()
	if IsValid(parent) and AdvDupe2.duplicator.IsCopyable(parent) then
		data.BuildDupeInfo = istable(data.BuildDupeInfo) and data.BuildDupeInfo or {}
		data.BuildDupeInfo.DupeParentID = parent:EntIndex()
	end

	return data
end

-- Извлечение соединений между скопированными предметами в сериализуемом формате
local function captureConstraintsForSet(entLookup, existingConstraints)
	local out = existingConstraints or {}
	local seenConstraintEnts = {}

	for idx, entObj in pairs(entLookup) do
		if IsValid(entObj) and constraint and constraint.GetTable then
			local cList = constraint.GetTable(entObj)
			if istable(cList) then
				for _, c in pairs(cList) do
					local cEnt = c.Constraint
					local key = (IsValid(cEnt) and cEnt.EntIndex and cEnt:EntIndex()) or tostring(cEnt or c)
					if not seenConstraintEnts[key] and isstring(c.Type) and c.Type ~= "" then
						seenConstraintEnts[key] = true

						-- Все участники соединения должны входить в набор копирования (или быть миром)
						local allIncluded = true
						local entRefs = {}

						if istable(c.Entity) then
							for slot, ref in pairs(c.Entity) do
								if istable(ref) then
									local rIdx = tonumber(ref.Index)
									local isWorld = ref.World == true or rIdx == 0
									if not isWorld and (not rIdx or not entLookup[rIdx]) then
										allIncluded = false
										break
									end
									entRefs[slot] = {
										Index = isWorld and 0 or rIdx,
										Bone = tonumber(ref.Bone) or 0,
										WPos = ref.WPos and AdvDupe2.SanitizeVector(ref.WPos) or nil,
										LPos = ref.LPos and AdvDupe2.SanitizeVector(ref.LPos) or nil,
										Length = isFiniteNumber(ref.Length) and ref.Length or nil,
										World = isWorld or nil
									}
								end
							end
						end

						if allIncluded and next(entRefs) ~= nil then
							local cClean = cleanCodecTable(c)
							cClean.Constraint = nil
							cClean.Entity = entRefs
							out[#out + 1] = cClean
						end
					end
				end
			end
		end
	end

	return out
end

-- Копирование одного предмета и всей связанной с ним конструкции
function AdvDupe2.duplicator.Copy(ent, Entities, Constraints, originPos)
	Entities = Entities or {}
	Constraints = Constraints or {}
	if not AdvDupe2.duplicator.IsCopyable(ent) then
		return Entities, Constraints
	end

	local rootOwner = ent.CPPIGetOwner and ent:CPPIGetOwner() or nil
	local liveSet = {}

	local function collect(target)
		if not IsValid(target) then return end
		local id = target:EntIndex()
		if liveSet[id] then return end
		if target ~= ent and not canIncludeLinkedEntity(rootOwner, target) then return end

		liveSet[id] = target

		if constraint and constraint.GetAllConstrainedEntities then
			local linked = constraint.GetAllConstrainedEntities(target)
			if istable(linked) then
				for _, other in pairs(linked) do
					if other ~= target and canIncludeLinkedEntity(rootOwner, other) then
						collect(other)
					end
				end
			end
		end

		if target.GetChildren then
			local children = target:GetChildren()
			if istable(children) then
				for _, child in pairs(children) do
					if canIncludeLinkedEntity(rootOwner, child) then
						collect(child)
					end
				end
			end
		end
	end

	collect(ent)

	for id, e in pairs(liveSet) do
		Entities[id] = captureEntityData(e, originPos)
	end

	-- Если в таблице уже были ранее добавленные через Alt пропы, учитываем их для общих соединений
	local allLive = {}
	for id, _ in pairs(Entities) do
		local liveEnt = liveSet[id] or Entity(id)
		if IsValid(liveEnt) then
			allLive[id] = liveEnt
		end
	end

	local rebuiltConstraints = captureConstraintsForSet(allLive, {})
	for i = 1, #Constraints do
		Constraints[i] = nil
	end
	for i = 1, #rebuiltConstraints do
		Constraints[i] = rebuiltConstraints[i]
	end

	return Entities, Constraints
end

-- Зональное копирование набора предметов (с опцией захвата внешних связанных предметов)
function AdvDupe2.duplicator.AreaCopy(Ents, originPos, copyOutside)
	local Entities = {}
	local liveSet = {}

	if istable(Ents) then
		for _, ent in pairs(Ents) do
			if AdvDupe2.duplicator.IsCopyable(ent) then
				liveSet[ent:EntIndex()] = ent
			end
		end
	end

	if copyOutside and constraint and constraint.GetAllConstrainedEntities then
		local initial = {}
		for _, ent in pairs(liveSet) do
			initial[#initial + 1] = ent
		end

		for i = 1, #initial do
			local root = initial[i]
			local rootOwner = root.CPPIGetOwner and root:CPPIGetOwner() or nil
			local linked = constraint.GetAllConstrainedEntities(root)
			if istable(linked) then
				for _, other in pairs(linked) do
					if canIncludeLinkedEntity(rootOwner, other) then
						liveSet[other:EntIndex()] = other
					end
				end
			end
		end
	end

	for id, ent in pairs(liveSet) do
		Entities[id] = captureEntityData(ent, originPos)
	end

	local Constraints = captureConstraintsForSet(liveSet, {})
	return Entities, Constraints
end

local function maxContiguousPhysBone(physObjects)
	if not istable(physObjects) or not physObjects[0] then return 0 end
	local maxK = 0
	while physObjects[maxK + 1] and maxK < 126 do
		maxK = maxK + 1
	end
	return maxK
end

-- Отправка одного дополнительного призрака (Alt + ПКМ)
function AdvDupe2.SendGhost(ply, entData)
	if not IsValid(ply) or not istable(entData) then return end
	if not istable(entData.PhysicsObjects) or not entData.PhysicsObjects[0] then return end

	local maxK = maxContiguousPhysBone(entData.PhysicsObjects)
	net.Start("AdvDupe2_AddGhost")
	net.WriteString(isstring(entData.Model) and entData.Model or "models/error.mdl")
	net.WriteInt(maxK, 8)
	for k = 0, maxK do
		local p = entData.PhysicsObjects[k]
		net.WriteAngle(p and p.Angle or Angle(0, 0, 0))
		net.WriteVector(p and p.Pos or Vector(0, 0, 0))
	end
	net.Send(ply)
end

-- Отправка полного списка призраков предпросмотра клиенту
function AdvDupe2.SendGhosts(ply)
	if not IsValid(ply) then return end
	local st = AdvDupe2.EnsurePlayerState(ply)
	if not st or not istable(st.Entities) or not istable(st.HeadEnt) then return end

	local headID = st.HeadEnt.Index
	local headData = st.Entities[headID]
	if not istable(headData) or not istable(headData.PhysicsObjects) or not headData.PhysicsObjects[0] then
		return
	end

	local ordered = {headData}
	local headSeq = 1

	for id, entData in pairs(st.Entities) do
		if id ~= headID and istable(entData) and istable(entData.PhysicsObjects) and entData.PhysicsObjects[0] then
			if #ordered < MAX_GHOSTS_PACKET then
				ordered[#ordered + 1] = entData
			end
		end
	end

	local modelCache = {}
	local modelLookup = {}

	for i = 1, #ordered do
		local mdl = isstring(ordered[i].Model) and ordered[i].Model ~= "" and ordered[i].Model or "models/error.mdl"
		if not modelLookup[mdl] then
			modelCache[#modelCache + 1] = mdl
			modelLookup[mdl] = #modelCache
		end
	end

	net.Start("AdvDupe2_SendGhosts")
	net.WriteInt(headSeq, 16)
	net.WriteFloat(tonumber(st.HeadEnt.Z) or 0)
	net.WriteVector(AdvDupe2.SanitizeVector(st.HeadEnt.Pos or Vector(0, 0, 0)))

	net.WriteInt(#modelCache, 16)
	for i = 1, #modelCache do
		net.WriteString(modelCache[i])
	end

	net.WriteInt(#ordered, 16)
	for i = 1, #ordered do
		local entData = ordered[i]
		local mdl = isstring(entData.Model) and entData.Model ~= "" and entData.Model or "models/error.mdl"
		local maxK = maxContiguousPhysBone(entData.PhysicsObjects)

		net.WriteInt(modelLookup[mdl], 16)
		net.WriteInt(maxK, 8)
		for k = 0, maxK do
			local p = entData.PhysicsObjects[k]
			net.WriteAngle(p and p.Angle or Angle(0, 0, 0))
			net.WriteVector(p and p.Pos or Vector(0, 0, 0))
		end
	end

	net.Send(ply)
end

-- Проверка территории RPOCULUS: без прав propspawn/админа вставка разрешена только внутри своего помещения
function AdvDupe2.CanPasteAtPos(ply, worldPos)
	if not IsValid(ply) then return false end
	if checkRights and checkRights(ply) then return true end

	if Territories and istable(Territories.list) then
		local cur = ply.currentTerritory
		if cur and cur.AllowedPropSpawn and cur:AllowedPropSpawn(ply) and cur.IsInsideV and cur:IsInsideV(worldPos) then
			return true
		end

		for _, t in pairs(Territories.list) do
			if t and t.IsInsideV and t:IsInsideV(worldPos) then
				return (t.AllowedPropSpawn and t:AllowedPropSpawn(ply)) and true or false
			end
		end

		return false
	end

	return true
end

-- Санитизация параметров одного предмета перед вызовом duplicator.CreateEntityFromTable
local function buildWorldEntCopy(entData, pasteOriginPos, pasteOriginAng)
	local entCopy = table.Copy(entData)
	local wPos, wAng = LocalToWorld(
		AdvDupe2.SanitizeVector(entData.Pos or Vector(0, 0, 0)),
		AdvDupe2.SanitizeAngle(entData.Angle or Angle(0, 0, 0)),
		pasteOriginPos,
		pasteOriginAng
	)

	entCopy.Pos = AdvDupe2.SanitizeVector(wPos)
	entCopy.Angle = AdvDupe2.SanitizeAngle(wAng)
	entCopy.Ang = Angle(entCopy.Angle.p, entCopy.Angle.y, entCopy.Angle.r)

	if entCopy.ModelScale ~= nil then
		entCopy.ModelScale = math.Clamp(tonumber(entCopy.ModelScale) or 1, 0.1, MAX_SCALE)
	end

	if istable(entCopy.EntityMods) and istable(entCopy.EntityMods.mass) and entCopy.EntityMods.mass.Mass then
		entCopy.EntityMods.mass.Mass = math.Clamp(tonumber(entCopy.EntityMods.mass.Mass) or 1, 1, MAX_MASS)
	end

	if istable(entCopy.PhysicsObjects) then
		for k, phys in pairs(entCopy.PhysicsObjects) do
			if istable(phys) then
				local pPos, pAng = LocalToWorld(
					AdvDupe2.SanitizeVector(phys.Pos or entData.Pos or Vector(0, 0, 0)),
					AdvDupe2.SanitizeAngle(phys.Angle or entData.Angle or Angle(0, 0, 0)),
					pasteOriginPos,
					pasteOriginAng
				)
				phys.Pos = AdvDupe2.SanitizeVector(pPos)
				phys.Angle = AdvDupe2.SanitizeAngle(pAng)
			end
		end
	end

	return entCopy
end

-- Проверка блокировки модели в FPP (пропы проверяются всегда, остальные классы — если propsonly == 0)
function AdvDupe2.IsModelBlockedByFPP(cls, model)
	if not (FPP and FPP.IsBlockedModel) then return false end
	cls = string.lower(tostring(cls or ""))
	local isProp = cls == "prop_physics" or cls == "prop_physics_multiplayer"
	if not isProp then
		local bmSettings = FPP.Settings and FPP.Settings.FPP_BLOCKMODELSETTINGS1
		if bmSettings and tonumber(bmSettings.propsonly) ~= 0 then
			return false
		end
	end
	return FPP.IsBlockedModel(model) == true
end

local function applySpawnedPhysics(ent, entCopy, unfreezeAll, preserveFreeze, holdFrozenNow, skipTransform)
	if not IsValid(ent) then return end
	local physMap = istable(entCopy.PhysicsObjects) and entCopy.PhysicsObjects or {}
	local count = ent.GetPhysicsObjectCount and ent:GetPhysicsObjectCount() or 0

	if count and count > 0 then
		for k = 0, count - 1 do
			local phys = ent.GetPhysicsObjectNum and ent:GetPhysicsObjectNum(k) or (k == 0 and ent:GetPhysicsObject() or nil)
			if IsValid(phys) then
				local pd = physMap[k] or physMap[0]
				if not skipTransform and istable(pd) then
					if pd.Pos then phys:SetPos(pd.Pos) end
					if pd.Angle then phys:SetAngles(pd.Angle) end
				end

				if holdFrozenNow then
					phys:EnableMotion(false)
				elseif unfreezeAll then
					phys:EnableMotion(true)
					phys:Wake()
				elseif preserveFreeze and istable(pd) then
					local movable = pd.Frozen == false
					phys:EnableMotion(movable)
					if movable then phys:Wake() end
				else
					phys:EnableMotion(false)
				end
			end
		end
	else
		local phys = ent:GetPhysicsObject()
		if IsValid(phys) then
			local pd = physMap[0]
			if not skipTransform and istable(pd) then
				if pd.Pos then phys:SetPos(pd.Pos) end
				if pd.Angle then phys:SetAngles(pd.Angle) end
			end

			if holdFrozenNow then
				phys:EnableMotion(false)
			elseif unfreezeAll then
				phys:EnableMotion(true)
				phys:Wake()
			elseif preserveFreeze and istable(pd) then
				phys:EnableMotion(pd.Frozen == false)
			else
				phys:EnableMotion(false)
			end
		end
	end
end

-- Прямой (синхронный или пошаговый) спавн набора предметов с полной защитой FPP
function AdvDupe2.SpawnEntitiesAndConstraints(job)
	local ply = job.Player
	if not IsValid(ply) then return {}, {} end

	local createdEnts = {}
	local createdConstraints = {}

	local unfreezeAll = job.UnfreezeAll
	local preserveFreeze = job.PreserveFreeze
	local holdDuringPaste = not job.ProtectOverride

	for i = 1, #job.Order do
		local oldIdx = job.Order[i]
		local entData = job.Entities[oldIdx]
		if istable(entData) and isstring(entData.Class) and entData.Class ~= "" then
			local entCopy = buildWorldEntCopy(entData, job.OriginPos, job.OriginAng)
			if AdvDupe2.CanPasteAtPos(ply, entCopy.Pos) then
				if duplicator and duplicator.SetLocalPos then
					duplicator.SetLocalPos(Vector(0, 0, 0))
					duplicator.SetLocalAng(Angle(0, 0, 0))
				end

				local ent = duplicator.CreateEntityFromTable(ply, entCopy)
				if IsValid(ent) then
					createdEnts[oldIdx] = ent
					job.CreatedByOld[oldIdx] = ent
					job.CreatedList[#job.CreatedList + 1] = ent

					if duplicator and duplicator.ApplyEntityModifiers then
						duplicator.ApplyEntityModifiers(ply, ent)
					end
					if duplicator and duplicator.ApplyBoneModifiers then
						duplicator.ApplyBoneModifiers(ply, ent)
					end

					applySpawnedPhysics(ent, entCopy, unfreezeAll, preserveFreeze, holdDuringPaste)
					ply:AddCleanup("AdvDupe2", ent)
				end
			end
		end
	end

	return createdEnts, createdConstraints
end

local function finalizePasteJob(job)
	local ply = job.Player
	if not IsValid(ply) then return end

	-- Привязка родителей (опции advdupe2_paste_parents и advdupe2_paste_disparents)
	if job.PasteParents then
		for oldIdx, ent in pairs(job.CreatedByOld) do
			local entData = job.Entities[oldIdx]
			local parentOldIdx = entData and entData.BuildDupeInfo and entData.BuildDupeInfo.DupeParentID
			local parentEnt = parentOldIdx and job.CreatedByOld[parentOldIdx] or nil
			if IsValid(ent) and IsValid(parentEnt) and parentEnt ~= ent then
				ent:SetParent(parentEnt)
				if job.DisParents then
					local phys = ent:GetPhysicsObject()
					if IsValid(phys) then
						phys:EnableCollisions(false)
						phys:EnableMotion(false)
					end
				end
			end
		end
	end

	-- Создание соединений (Weld, Rope, NoCollide и т.д.) под защитой FPP.WithDupe
	if job.PasteConstraints and istable(job.Constraints) and duplicator and duplicator.CreateConstraintFromTable then
		local function createAllConstraints()
			for i = 1, #job.Constraints do
				local cData = job.Constraints[i]
				if istable(cData) and isstring(cData.Type) and istable(cData.Entity) then
					local cCopy = table.Copy(cData)
					local validRefs = true

					for slot, ref in pairs(cCopy.Entity) do
						if istable(ref) then
							if ref.World or ref.Index == 0 then
								ref.Entity = game.GetWorld()
							else
								local mapped = job.CreatedByOld[ref.Index]
								if not IsValid(mapped) then
									validRefs = false
									break
								end
								ref.Entity = mapped
							end
						end
					end

					if validRefs then
						local ok, cEnt = pcall(duplicator.CreateConstraintFromTable, cCopy, job.CreatedByOld)
						if ok and IsValid(cEnt) then
							job.ConstraintEnts[#job.ConstraintEnts + 1] = cEnt
						end
					end
				end
			end
		end

		if FPP and FPP.WithDupe then
			FPP.WithDupe(createAllConstraints)
		else
			createAllConstraints()
		end
	end

	-- Вызов PostEntityPaste для совместимых скриптов
	for oldIdx, ent in pairs(job.CreatedByOld) do
		if IsValid(ent) and ent.PostEntityPaste then
			pcall(ent.PostEntityPaste, ent, ply, ent, job.CreatedByOld)
		end
	end

	-- Если была включена защита во время вставки (protectOverride == false), применяем только целевую заморозку после сварки (без перезаписи мировых координат!)
	if not job.ProtectOverride then
		for oldIdx, ent in pairs(job.CreatedByOld) do
			local entData = job.Entities[oldIdx]
			if IsValid(ent) and istable(entData) then
				applySpawnedPhysics(ent, entData, job.UnfreezeAll, job.PreserveFreeze, false, true)
			end
		end
	end

	-- Регистрация Undo для всей вставленной постройки
	if #job.CreatedList > 0 then
		undo.Create("AdvDupe2")
		undo.SetPlayer(ply)
		for i = 1, #job.CreatedList do
			if IsValid(job.CreatedList[i]) then
				undo.AddEntity(job.CreatedList[i])
			end
		end
		undo.Finish("AdvDupe2 (" .. tostring(#job.CreatedList) .. ")")
	end

	if AdvDupe2.FinishPasting then
		AdvDupe2.FinishPasting(ply, #job.CreatedList > 0)
	else
		local st = AdvDupe2.EnsurePlayerState(ply)
		if st then st.Pasting = false end
	end
end

local function stepPastingQueue()
	if #AdvDupe2.PastingQueue == 0 then
		timer.Remove("AdvDupe2.PasteWorker")
		return
	end

	local job = AdvDupe2.PastingQueue[1]
	local ply = job.Player

	if not IsValid(ply) or job.Cancelled then
		table.remove(AdvDupe2.PastingQueue, 1)
		if #AdvDupe2.PastingQueue == 0 then
			timer.Remove("AdvDupe2.PasteWorker")
		end
		return
	end

	local perTick = math.max(GetConVar("AdvDupe2_EntitiesPerTick"):GetInt(), 1)
	local total = #job.Order
	local unfreezeAll = job.UnfreezeAll
	local preserveFreeze = job.PreserveFreeze
	local holdDuringPaste = not job.ProtectOverride

	for step = 1, perTick do
		job.Cursor = job.Cursor + 1
		if job.Cursor > total then break end

		local oldIdx = job.Order[job.Cursor]
		local entData = job.Entities[oldIdx]
		if istable(entData) and isstring(entData.Class) and entData.Class ~= "" then
			local entCopy = buildWorldEntCopy(entData, job.OriginPos, job.OriginAng)
			if AdvDupe2.IsModelBlockedByFPP(entCopy.Class, entCopy.Model) then
				net.Start("AdvDupe2_ReportModel")
				net.WriteString(tostring(entCopy.Model or ""))
				net.Send(ply)
			elseif AdvDupe2.CanPasteAtPos(ply, entCopy.Pos) then
				if duplicator and duplicator.SetLocalPos then
					duplicator.SetLocalPos(Vector(0, 0, 0))
					duplicator.SetLocalAng(Angle(0, 0, 0))
				end

				local ent = duplicator.CreateEntityFromTable(ply, entCopy)
				if IsValid(ent) then
					job.CreatedByOld[oldIdx] = ent
					job.CreatedList[#job.CreatedList + 1] = ent

					if duplicator and duplicator.ApplyEntityModifiers then
						duplicator.ApplyEntityModifiers(ply, ent)
					end
					if duplicator and duplicator.ApplyBoneModifiers then
						duplicator.ApplyBoneModifiers(ply, ent)
					end

					applySpawnedPhysics(ent, entCopy, unfreezeAll, preserveFreeze, holdDuringPaste)
					ply:AddCleanup("AdvDupe2", ent)
				else
					-- Сообщаем в консоль клиента причину пропуска, если класс запрещён
					if FPP and FPP.CanDuplicate and not FPP.CanDuplicate(ply, entCopy.Class) then
						net.Start("AdvDupe2_ReportClass")
						net.WriteString(tostring(entCopy.Class))
						net.Send(ply)
					end
				end
			end
		end
	end

	if total > 0 and AdvDupe2.UpdateProgressBar then
		local pct = math.Clamp((math.min(job.Cursor, total) / total) * 100, 0, 100)
		AdvDupe2.UpdateProgressBar(ply, pct)
	end

	if job.Cursor >= total then
		table.remove(AdvDupe2.PastingQueue, 1)
		finalizePasteJob(job)

		-- Запуск следующей задачи в очереди и снятие флага Queued
		local nextJob = AdvDupe2.PastingQueue[1]
		if nextJob and IsValid(nextJob.Player) then
			local nst = AdvDupe2.EnsurePlayerState(nextJob.Player)
			if nst then nst.Queued = false end
			if AdvDupe2.InitProgressBar then
				AdvDupe2.InitProgressBar(nextJob.Player, "Pasting: ")
			end
		elseif #AdvDupe2.PastingQueue == 0 then
			timer.Remove("AdvDupe2.PasteWorker")
		end
	end
end

-- Постановка дубликата игрока в очередь вставки с проверкой антиспама FPP
function AdvDupe2.InitPastingQueue(ply, pos, ang, origin, pasteConstraints, pasteParents, disParents, protectOverride)
	if not IsValid(ply) then return false end
	local st = AdvDupe2.EnsurePlayerState(ply)
	if not st or not istable(st.Entities) then
		if st then st.Pasting = false end
		return false
	end

	-- Проверка антиспама дупликатора FPP (3 вставки подряд, спад 0.5/сек)
	if FPP and FPP.AntiSpam and FPP.AntiSpam.DuplicatorAllowed then
		if not FPP.AntiSpam.DuplicatorAllowed(ply) then
			st.Pasting = false
			if AdvDupe2.RemoveProgressBar then
				AdvDupe2.RemoveProgressBar(ply)
			end
			AdvDupe2.Notify(ply, "Слишком частая вставка дубликатов! Подождите немного.", NOTIFY_ERROR)
			return false
		end
	end

	local order = {}
	local maxEnts = ply:IsSuperAdmin() and 2000 or math.max(GetConVar("AdvDupe2_MaxEntities"):GetInt(), 1)

	for oldIdx, entData in pairs(st.Entities) do
		if istable(entData) then
			order[#order + 1] = oldIdx
			if #order >= maxEnts then break end
		end
	end

	table.sort(order, function(a, b)
		if isnumber(a) and isnumber(b) then return a < b end
		return tostring(a) < tostring(b)
	end)

	if #order == 0 then
		if AdvDupe2.FinishPasting then
			AdvDupe2.FinishPasting(ply, false)
		else
			st.Pasting = false
		end
		return false
	end

	local originPos = origin and AdvDupe2.SanitizeVector(origin) or AdvDupe2.SanitizeVector(pos or Vector(0, 0, 0))
	local originAng = origin and Angle(0, 0, 0) or AdvDupe2.SanitizeAngle(ang or Angle(0, 0, 0))

	-- Если у обычного игрока даже центральная точка вне его помещения, проверяем хотя бы наличие доступа к территории
	if not (checkRights and checkRights(ply)) and Territories and istable(Territories.list) then
		local cur = ply.currentTerritory
		if not cur or not (cur.AllowedPropSpawn and cur:AllowedPropSpawn(ply)) then
			if AdvDupe2.FinishPasting then
				AdvDupe2.FinishPasting(ply, false)
			else
				st.Pasting = false
			end
			AdvDupe2.Notify(ply, "Вставлять дубликаты можно только в своём помещении!", NOTIFY_ERROR)
			return false
		end
	end

	local job = {
		Player = ply,
		Entities = table.Copy(st.Entities),
		Constraints = istable(st.Constraints) and table.Copy(st.Constraints) or {},
		Order = order,
		Cursor = 0,
		OriginPos = originPos,
		OriginAng = originAng,
		PasteConstraints = pasteConstraints and true or false,
		PasteParents = pasteParents and true or false,
		DisParents = disParents and true or false,
		ProtectOverride = protectOverride and true or false,
		UnfreezeAll = tobool(ply:GetInfo("advdupe2_paste_unfreeze")),
		PreserveFreeze = tobool(ply:GetInfo("advdupe2_preserve_freeze")),
		CreatedByOld = {},
		CreatedList = {},
		ConstraintEnts = {}
	}

	local wasBusy = #AdvDupe2.PastingQueue > 0
	st.Pasting = true
	st.Queued = wasBusy

	if AdvDupe2.InitProgressBar then
		AdvDupe2.InitProgressBar(ply, wasBusy and "Queued: " or "Pasting: ")
	end

	AdvDupe2.PastingQueue[#AdvDupe2.PastingQueue + 1] = job

	local interval = math.Clamp(GetConVar("AdvDupe2_PasteInterval"):GetFloat(), 0.01, 1)
	if not timer.Exists("AdvDupe2.PasteWorker") then
		timer.Create("AdvDupe2.PasteWorker", interval, 0, stepPastingQueue)
	end

	return true
end

hook.Add("PlayerDisconnected", "AdvDupe2.CleanupPasteQueue", function(ply)
	for i = #AdvDupe2.PastingQueue, 1, -1 do
		local job = AdvDupe2.PastingQueue[i]
		if job.Player == ply then
			job.Cancelled = true
			for k = 1, #job.CreatedList do
				if IsValid(job.CreatedList[k]) then
					job.CreatedList[k]:Remove()
				end
			end
			table.remove(AdvDupe2.PastingQueue, i)
		end
	end

	AdvDupe2.AutoSaveList[ply] = nil
	timer.Remove("AdvDupe2.AutoSave." .. ply:SteamID64())
end)
