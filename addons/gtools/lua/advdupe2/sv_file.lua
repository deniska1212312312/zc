--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

if not SERVER then return end

local MAX_UPLOAD_BYTES = 2 * 1024 * 1024 -- 2 МБ на сжатый файл дубликата

-- Приведение старого формата AdvDupe 1 к формату PhysicsObjects[k].Pos / Angle
local function normalizeLegacyAD1(dupe)
	local z = tonumber(dupe.HeadEnt and dupe.HeadEnt.Z) or 0
	if istable(dupe.HeadEnt) and isvector(dupe.HeadEnt.Pos) then
		dupe.HeadEnt.Pos = Vector(dupe.HeadEnt.Pos.x, dupe.HeadEnt.Pos.y, dupe.HeadEnt.Pos.z + z)
	end

	for _, entData in pairs(dupe.Entities) do
		if istable(entData) then
			local pPos, pAng
			if entData.SavedParentIdx then
				entData.BuildDupeInfo = istable(entData.BuildDupeInfo) and entData.BuildDupeInfo or {}
				entData.BuildDupeInfo.DupeParentID = entData.SavedParentIdx
				pPos = entData.LocalPos
				pAng = entData.LocalAngle
			end

			if istable(entData.PhysicsObjects) then
				for _, phys in pairs(entData.PhysicsObjects) do
					if istable(phys) then
						local basePos = pPos or phys.LocalPos or phys.Pos or Vector(0, 0, 0)
						phys.Pos = AdvDupe2.SanitizeVector(Vector(basePos.x, basePos.y, basePos.z - z))
						phys.Angle = AdvDupe2.SanitizeAngle(pAng or phys.LocalAngle or phys.Angle or Angle(0, 0, 0))
						phys.LocalPos = nil
						phys.LocalAngle = nil
					end
				end
			end

			if istable(entData.PhysicsObjects) and istable(entData.PhysicsObjects[0]) then
				entData.Pos = Vector(entData.PhysicsObjects[0].Pos.x, entData.PhysicsObjects[0].Pos.y, entData.PhysicsObjects[0].Pos.z)
				entData.Angle = Angle(entData.PhysicsObjects[0].Angle.p, entData.PhysicsObjects[0].Angle.y, entData.PhysicsObjects[0].Angle.r)
			end

			entData.LocalPos = nil
			entData.LocalAngle = nil
		end
	end
end

-- Санитизация декодированного дубликата, присланного клиентом с диска
local function sanitizeUploadedDupe(ply, dupe)
	if not istable(dupe) or not istable(dupe.HeadEnt) or not istable(dupe.Entities) then
		return false, "Некорректная структура дубликата"
	end

	dupe.HeadEnt.Pos = AdvDupe2.SanitizeVector(dupe.HeadEnt.Pos)
	dupe.HeadEnt.Z = math.Clamp(tonumber(dupe.HeadEnt.Z) or 0, -32000, 32000)

	local maxEnts = ply:IsSuperAdmin() and 2000 or math.max(GetConVar("AdvDupe2_MaxEntities"):GetInt(), 1)
	local maxConsts = ply:IsSuperAdmin() and 4000 or math.max(GetConVar("AdvDupe2_MaxConstraints"):GetInt(), 1)

	local cleanEnts = {}
	local count = 0

	-- Гарантируем сохранение главного предмета HeadEnt
	local headIdx = dupe.HeadEnt.Index
	if not istable(dupe.Entities[headIdx]) then
		return false, "Отсутствует корневой предмет HeadEnt"
	end

	local function sanitizeOne(idx, entData)
		if not istable(entData) or not isstring(entData.Class) or entData.Class == "" then
			return nil
		end
		if not istable(entData.PhysicsObjects) or not istable(entData.PhysicsObjects[0]) then
			return nil
		end

		entData.Model = isstring(entData.Model) and entData.Model ~= "" and entData.Model or "models/error.mdl"
		entData.Pos = AdvDupe2.SanitizeVector(entData.Pos or entData.PhysicsObjects[0].Pos)
		entData.Angle = AdvDupe2.SanitizeAngle(entData.Angle or entData.PhysicsObjects[0].Angle)

		for k, phys in pairs(entData.PhysicsObjects) do
			if istable(phys) then
				phys.Pos = AdvDupe2.SanitizeVector(phys.Pos)
				phys.Angle = AdvDupe2.SanitizeAngle(phys.Angle)
			else
				entData.PhysicsObjects[k] = nil
			end
		end

		return entData
	end

	local headClean = sanitizeOne(headIdx, dupe.Entities[headIdx])
	if not headClean then
		return false, "Повреждён корневой предмет HeadEnt"
	end

	cleanEnts[headIdx] = headClean
	count = 1

	for idx, entData in pairs(dupe.Entities) do
		if idx ~= headIdx then
			if count >= maxEnts then
				return false, "Дубликат превышает лимит предметов (" .. tostring(maxEnts) .. ")"
			end
			local cleaned = sanitizeOne(idx, entData)
			if cleaned then
				cleanEnts[idx] = cleaned
				count = count + 1
			end
		end
	end

	local cleanConsts = {}
	if istable(dupe.Constraints) then
		for _, c in pairs(dupe.Constraints) do
			if istable(c) and isstring(c.Type) and istable(c.Entity) then
				if #cleanConsts >= maxConsts then
					break
				end
				cleanConsts[#cleanConsts + 1] = c
			end
		end
	end

	dupe.Entities = cleanEnts
	dupe.Constraints = cleanConsts
	return true
end

-- Приём файла дубликата от клиента (кнопка Open в браузере AdvDupe2)
net.Receive("AdvDupe2_ReceiveFile", function(_, ply)
	if not IsValid(ply) then return end
	local st = AdvDupe2.EnsurePlayerState(ply)
	if not st then return end

	if st.Uploading or st.Pasting then
		AdvDupe2.Notify(ply, "Advanced Duplicator 2 занят, подождите завершения операции.", NOTIFY_ERROR)
		return
	end

	local rawName = net.ReadString() or ""
	local cleanName = string.sub(string.gsub(rawName, "[^%w_%- ]", ""), 1, 64)

	-- Сначала дочитываем заголовок входящего пакета (net.ReadStream), и только затем шлём исходящие net.Start!
	local callbackFired = false
	local stream = net.ReadStream(ply, function(data)
		callbackFired = true
		if not IsValid(ply) then return end
		local pst = AdvDupe2.EnsurePlayerState(ply)
		if pst then pst.Uploading = false end
		if AdvDupe2.RemoveProgressBar then
			AdvDupe2.RemoveProgressBar(ply)
		end

		if not isstring(data) or data == "" then
			AdvDupe2.Notify(ply, "Не удалось загрузить файл дубликата.", NOTIFY_ERROR)
			return
		end

		if #data > MAX_UPLOAD_BYTES then
			AdvDupe2.Notify(ply, "Файл дубликата слишком велик!", NOTIFY_ERROR)
			return
		end

		local ok, dupe, info = AdvDupe2.Decode(data)
		if not ok or not istable(dupe) then
			AdvDupe2.Notify(ply, "Ошибка чтения дубликата: " .. tostring(dupe), NOTIFY_ERROR)
			return
		end

		if istable(info) and info.ad1 then
			normalizeLegacyAD1(dupe)
		end

		local validOk, validErr = sanitizeUploadedDupe(ply, dupe)
		if not validOk then
			AdvDupe2.Notify(ply, tostring(validErr), NOTIFY_ERROR)
			return
		end

		pst.Name = cleanName
		pst.HeadEnt = dupe.HeadEnt
		pst.Entities = dupe.Entities
		pst.Constraints = dupe.Constraints or {}

		if AdvDupe2.ResetOffsets then
			AdvDupe2.ResetOffsets(ply, true)
		end

		AdvDupe2.Notify(ply, "Дубликат загружен (" .. tostring(table.Count(pst.Entities)) .. " предм.)")
	end)

	if stream and not callbackFired then
		st.Uploading = true
		if AdvDupe2.InitProgressBar then
			AdvDupe2.InitProgressBar(ply, "Opening: ")
		end
	else
		st.Uploading = false
	end
end)

-- Отправка скопированного на сервере дубликата клиенту для сохранения в DATA/advdupe2/
function AdvDupe2.SendSaveToClient(ply, fileName, description, isAutoSave)
	if not IsValid(ply) then return false end
	local st = AdvDupe2.EnsurePlayerState(ply)
	if not st or not istable(st.Entities) or next(st.Entities) == nil or not istable(st.HeadEnt) then
		AdvDupe2.Notify(ply, "Буфер дупликатора пуст — сначала скопируйте постройку (ПКМ).", NOTIFY_ERROR)
		return false
	end

	if st.Downloading or st.Pasting then
		AdvDupe2.Notify(ply, "Advanced Duplicator 2 занят.", NOTIFY_ERROR)
		return false
	end

	local cleanName = string.sub(string.gsub(tostring(fileName or "dupe"), "[^%w_%- ]", ""), 1, 64)
	local cleanDesc = string.sub(tostring(description or ""), 1, 256)

	local dupeTable = {
		HeadEnt = st.HeadEnt,
		Entities = st.Entities,
		Constraints = st.Constraints or {},
		Description = cleanDesc
	}

	local info = AdvDupe2.GenerateDupeStamp(ply)
	local ok, err = pcall(AdvDupe2.Encode, dupeTable, info, function(encoded)
		if not IsValid(ply) then return end
		st.Downloading = true
		st.Name = cleanName

		if AdvDupe2.InitProgressBar then
			AdvDupe2.InitProgressBar(ply, "Saving: ")
		end

		local guardTimer = "AdvDupe2.DownloadGuard." .. ply:SteamID64()
		net.Start("AdvDupe2_ReceiveFile")
		net.WriteUInt(isAutoSave and 1 or 0, 8)
		local stream = net.WriteStream(encoded, function()
			timer.Remove(guardTimer)
			if IsValid(ply) then
				local pst = AdvDupe2.EnsurePlayerState(ply)
				if pst then pst.Downloading = false end
				if AdvDupe2.RemoveProgressBar then
					AdvDupe2.RemoveProgressBar(ply)
				end
			end
		end)
		net.Send(ply)

		if not stream then
			st.Downloading = false
			if AdvDupe2.RemoveProgressBar then
				AdvDupe2.RemoveProgressBar(ply)
			end
			return
		end

		-- Страховка: если клиент оборвал загрузку по таймауту WriteStream, снимаем флаг Downloading
		local streamTimeout = (net.Stream and tonumber(net.Stream.Timeout) or 30) + 1
		timer.Create(guardTimer, streamTimeout, 1, function()
			if IsValid(ply) then
				local pst = AdvDupe2.EnsurePlayerState(ply)
				if pst and pst.Downloading then
					pst.Downloading = false
					if AdvDupe2.RemoveProgressBar then
						AdvDupe2.RemoveProgressBar(ply)
					end
				end
			end
		end)

		net.Start("AdvDupe2_SetDupeInfo")
		net.WriteString(cleanName)
		net.WriteString(info.name or ply:Nick())
		net.WriteString(info.date or "")
		net.WriteString(info.time or "")
		net.WriteString(string.NiceSize(#encoded))
		net.WriteString(cleanDesc)
		net.WriteString(tostring(table.Count(st.Entities)))
		net.WriteString(tostring(#(st.Constraints or {})))
		net.Send(ply)
	end)

	if not ok then
		st.Downloading = false
		AdvDupe2.Notify(ply, "Ошибка кодирования дубликата: " .. tostring(err), NOTIFY_ERROR)
		return false
	end

	return true
end

concommand.Add("AdvDupe2_SaveFile", function(ply, _, args)
	if not IsValid(ply) then return end
	if ply.AdvDupe2_NextSaveCmd and ply.AdvDupe2_NextSaveCmd > CurTime() then return end
	ply.AdvDupe2_NextSaveCmd = CurTime() + 1

	local name = args and args[1] or "dupe"
	local desc = args and args[2] or ""
	AdvDupe2.SendSaveToClient(ply, name, desc, false)
end)

concommand.Add("AdvDupe2_SetStage", function(ply)
	if not IsValid(ply) then return end
	local tool = ply.GetTool and ply:GetTool("advdupe2") or nil
	if tool and tool.SetStage then
		tool:SetStage(1)
		if AdvDupe2.DrawSelectBox then
			AdvDupe2.DrawSelectBox(ply)
		end
	end
end)

concommand.Add("AdvDupe2_RemoveAutoSave", function(ply)
	if not IsValid(ply) then return end
	AdvDupe2.AutoSaveList[ply] = nil
	timer.Remove("AdvDupe2.AutoSave." .. ply:SteamID64())
	AdvDupe2.Notify(ply, "Автосохранение зоны отключено.")
end)

net.Receive("AdvDupe2_CanAutoSave", function(_, ply)
	if not IsValid(ply) then return end
	local desc = string.sub(net.ReadString() or "", 1, 256)
	local entIdx = net.ReadInt(16)

	local minutes = math.Clamp(tonumber(ply:GetInfo("advdupe2_auto_save_time")) or 5, 2, 30)
	local timerID = "AdvDupe2.AutoSave." .. ply:SteamID64()

	AdvDupe2.AutoSaveList[ply] = {
		Desc = desc,
		EntIndex = entIdx
	}

	timer.Create(timerID, minutes * 60, 0, function()
		if not IsValid(ply) then
			timer.Remove(timerID)
			return
		end

		local territory = ply.currentTerritory
		if not territory then return end

		local entMap = {}
		for _, ent in ipairs(ents.GetAll()) do
			if AdvDupe2.duplicator.IsCopyable(ent) then
				if (ply:IsSuperAdmin() or ent:GetClass() == "prop_physics") and territory:IsInside(ent) then
					if ent.CPPIGetOwner and ent:CPPIGetOwner() == ply then
						entMap[ent:EntIndex()] = ent
					end
				end
			end
		end

		local _, firstEnt = next(entMap)
		if not IsValid(firstEnt) then return end

		local originPos = firstEnt:GetPos()
		local entsCopy, constsCopy = AdvDupe2.duplicator.AreaCopy(entMap, originPos, false)

		local st = AdvDupe2.EnsurePlayerState(ply)
		if not st or st.Downloading or st.Pasting then return end

		st.HeadEnt = {
			Index = firstEnt:EntIndex(),
			Pos = originPos,
			Z = 0
		}
		st.Entities = entsCopy
		st.Constraints = constsCopy

		AdvDupe2.SendSaveToClient(ply, "autosave", desc, true)
	end)
end)
