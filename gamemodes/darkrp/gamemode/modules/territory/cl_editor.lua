--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
local TR = Territories
local nyn_editorFrame
local nyn_previewZone

local nyn_WIRE_COL = Color(228, 162, 34, 220)
local nyn_FILL_COL = Color(228, 162, 34, 40)

hook.Add("PostDrawTranslucentRenderables", "nyn_TerritoryWireframe", function(depth, sky)
	if sky or not IsValid(nyn_editorFrame) or not istable(nyn_previewZone) then return end
	local coords = nyn_previewZone.coords
	if not istable(coords) or #coords < 1 then return end

	local h = tonumber(nyn_previewZone.height) or 200
	local minZ
	for _, pt in ipairs(coords) do
		if not minZ or pt.z < minZ then minZ = pt.z end
	end
	minZ = minZ or 0

	render.SetColorMaterial()
	for i = 1, #coords do
		local a = coords[i]
		local b = coords[(i % #coords) + 1]
		local p1 = Vector(a.x, a.y, minZ)
		local p2 = Vector(b.x, b.y, minZ)
		local u1 = Vector(a.x, a.y, minZ + h)
		local u2 = Vector(b.x, b.y, minZ + h)

		render.DrawLine(p1, u1, nyn_WIRE_COL, false)
		if #coords >= 2 then
			render.DrawLine(p1, p2, nyn_WIRE_COL, false)
			render.DrawLine(u1, u2, nyn_WIRE_COL, false)
		end
		render.DrawSphere(p1, 5, 8, 8, nyn_FILL_COL)
	end
end)

local function nyn_sendEditAction(action, id, payload)
	net.Start("nyn_ter_edit")
	net.WriteUInt(action, 2)
	net.WriteString(tostring(id or ""))
	if action == 1 and istable(payload) then
		local packed = TR.Pack(payload)
		net.WriteUInt(#packed, 32)
		net.WriteData(packed, #packed)
	end
	net.SendToServer()
end

local function nyn_openTerritoryEditor()
	local ply = LocalPlayer()
	if not TR.CanEdit(ply) then
		chat.AddText(Color(220, 60, 50), "[RPOCULUS] ", color_white, "Редактор территорий доступен только суперадминистраторам.")
		return
	end

	if IsValid(nyn_editorFrame) then
		nyn_editorFrame:Remove()
	end

	local sw, sh = math.min(ScrW() * 0.82, 1180), math.min(ScrH() * 0.84, 820)
	local frame = vgui.Create("DFrame")
	frame:SetSize(sw, sh)
	frame:Center()
	frame:SetTitle("RPOCULUS — Редактор территорий (" .. game.GetMap() .. ")")
	frame:MakePopup()
	frame.OnRemove = function()
		nyn_previewZone = nil
	end
	nyn_editorFrame = frame

	local leftPane = vgui.Create("DPanel", frame)
	leftPane:Dock(LEFT)
	leftPane:SetWide(310)
	leftPane:DockMargin(4, 4, 4, 4)

	local searchBox = vgui.Create("DTextEntry", leftPane)
	searchBox:Dock(TOP)
	searchBox:SetTall(28)
	searchBox:DockMargin(4, 4, 4, 4)
	searchBox:SetPlaceholderText("Поиск по ID или названию...")

	local topBtns = vgui.Create("DPanel", leftPane)
	topBtns:Dock(TOP)
	topBtns:SetTall(30)
	topBtns:DockMargin(4, 0, 4, 4)
	topBtns:SetPaintBackground(false)

	local btnNew = vgui.Create("DButton", topBtns)
	btnNew:Dock(LEFT)
	btnNew:SetWide(145)
	btnNew:SetText("+ Новая зона")

	local btnHere = vgui.Create("DButton", topBtns)
	btnHere:Dock(FILL)
	btnHere:DockMargin(4, 0, 0, 0)
	btnHere:SetText("Зона здесь")

	local zoneList = vgui.Create("DListView", leftPane)
	zoneList:Dock(FILL)
	zoneList:DockMargin(4, 0, 4, 4)
	zoneList:SetMultiSelect(false)
	zoneList:AddColumn("ID"):SetFixedWidth(120)
	zoneList:AddColumn("Название")

	local rightScroll = vgui.Create("DScrollPanel", frame)
	rightScroll:Dock(FILL)
	rightScroll:DockMargin(0, 4, 4, 4)

	local currentId = nil
	local draft = nil
	local buildForm

	local function refreshList(filterText)
		zoneList:Clear()
		local flt = string.lower(string.Trim(filterText or searchBox:GetValue() or ""))
		local rows = {}
		for id, ter in pairs(TR.list) do
			local pName = tostring(ter.printName or id)
			if flt == "" or string.find(string.lower(id), flt, 1, true) or string.find(string.lower(pName), flt, 1, true) then
				rows[#rows + 1] = {id = id, name = pName}
			end
		end
		table.sort(rows, function(a, b) return a.id < b.id end)
		for _, r in ipairs(rows) do
			local line = zoneList:AddLine(r.id, r.name)
			if r.id == currentId then
				zoneList:SelectItem(line)
			end
		end
	end

	searchBox.OnChange = function(s)
		refreshList(s:GetValue())
	end

	local function addLabeledRow(label, ctrlH)
		local row = vgui.Create("DPanel", rightScroll)
		row:Dock(TOP)
		row:SetTall(ctrlH or 28)
		row:DockMargin(6, 3, 6, 0)
		row:SetPaintBackground(false)

		local lbl = vgui.Create("DLabel", row)
		lbl:Dock(LEFT)
		lbl:SetWide(210)
		lbl:SetText(label)
		return row
	end

	buildForm = function(id, data, isNew)
		rightScroll:Clear()
		currentId = id
		draft = table.Copy(data)
		draft.coords = istable(draft.coords) and draft.coords or {}
		draft.funcs = istable(draft.funcs) and draft.funcs or {}
		nyn_previewZone = draft

		local rowId = addLabeledRow("ID зоны (латиница/цифры/_):")
		local teId = vgui.Create("DTextEntry", rowId)
		teId:Dock(FILL)
		teId:SetValue(id or "")
		teId:SetEditable(isNew == true)
		teId.OnChange = function(s) currentId = string.Trim(s:GetValue()) end

		local rowName = addLabeledRow("Название:")
		local teName = vgui.Create("DTextEntry", rowName)
		teName:Dock(FILL)
		teName:SetValue(draft.printName or "")
		teName.OnChange = function(s) draft.printName = s:GetValue() end

		local rowAddr = addLabeledRow("Адрес:")
		local teAddr = vgui.Create("DTextEntry", rowAddr)
		teAddr:Dock(FILL)
		teAddr:SetValue(draft.printStr or "")
		teAddr.OnChange = function(s) draft.printStr = s:GetValue() end

		local rowGrp = addLabeledRow("Группа (улица / двери):")
		local teGrp = vgui.Create("DTextEntry", rowGrp)
		teGrp:Dock(FILL)
		teGrp:SetValue(draft.group or "")
		teGrp.OnChange = function(s)
			local v = string.Trim(s:GetValue())
			draft.group = v ~= "" and v or nil
		end

		local rowType = addLabeledRow("Тип зоны:")
		local cbType = vgui.Create("DComboBox", rowType)
		cbType:Dock(FILL)
		cbType:SetSortItems(false)
		for _, t in ipairs(TR.TypeOrder) do
			cbType:AddChoice(TR.TypeNames[t], t, draft.m_type == t)
		end
		cbType.OnSelect = function(_, _, _, val) draft.m_type = val end

		local rowKind = addLabeledRow("Вид недвижимости:")
		local cbKind = vgui.Create("DComboBox", rowKind)
		cbKind:Dock(FILL)
		cbKind:SetSortItems(false)
		cbKind:AddChoice("— не указан —", "", not isstring(draft.type))
		for _, k in ipairs(TR.Kinds) do
			cbKind:AddChoice(k, k, draft.type == k)
		end
		cbKind.OnSelect = function(_, _, _, val)
			draft.type = (val ~= "") and val or nil
		end

		local rowPrice = addLabeledRow("Цена аренды ($):")
		local nwPrice = vgui.Create("DNumberWang", rowPrice)
		nwPrice:Dock(LEFT)
		nwPrice:SetWide(140)
		nwPrice:SetMinMax(0, 100000000)
		nwPrice:SetDecimals(0)
		nwPrice:SetValue(tonumber(draft.price) or 150)
		nwPrice.OnValueChanged = function(_, val) draft.price = math.floor(tonumber(val) or 0) end

		local rowHeight = addLabeledRow("Высота зоны (юниты):")
		local nwHeight = vgui.Create("DNumberWang", rowHeight)
		nwHeight:Dock(LEFT)
		nwHeight:SetWide(140)
		nwHeight:SetMinMax(1, 32768)
		nwHeight:SetDecimals(0)
		nwHeight:SetValue(tonumber(draft.height) or 200)
		nwHeight.OnValueChanged = function(_, val) draft.height = math.Clamp(math.floor(tonumber(val) or 200), 1, 32768) end

		local rowProp = addLabeledRow("Спавн пропов:")
		local cbProp = vgui.Create("DComboBox", rowProp)
		cbProp:Dock(FILL)
		cbProp:SetSortItems(false)
		for _, opt in ipairs(TR.PropSpawnNames) do
			cbProp:AddChoice(opt[2], opt[1], draft.propSpawn == opt[1])
		end
		cbProp.OnSelect = function(_, _, _, val) draft.propSpawn = val end

		local rowDoor = addLabeledRow("Двери при загрузке:")
		local cbDoor = vgui.Create("DComboBox", rowDoor)
		cbDoor:Dock(FILL)
		cbDoor:SetSortItems(false)
		for _, opt in ipairs(TR.DoorNames) do
			cbDoor:AddChoice(opt[2], opt[1], (draft.lockDoors or TERRITORY_DOOR_ACTION_DEFAULT) == opt[1])
		end
		cbDoor.OnSelect = function(_, _, _, val) draft.lockDoors = val end

		local rowDesc = addLabeledRow("Описание:", 64)
		local teDesc = vgui.Create("DTextEntry", rowDesc)
		teDesc:Dock(FILL)
		teDesc:SetMultiline(true)
		teDesc:SetValue(draft.terDescr or "")
		teDesc.OnChange = function(s)
			local v = s:GetValue()
			draft.terDescr = v ~= "" and v or nil
		end

		local boolFlags = {
			{"police_zone", "Полицейская зона (авто-арест за стрельбу всем)"},
			{"newbie_zone", "Зона новичков (< 1 дня наигранного времени — авто-арест за стрельбу)"},
			{"club_zone", "Зона клуба (выдворение охраной за стрельбу)"},
			{"peace", "Мирная зона без урона (для публичных зон)"},
			{"nozone", "Укрытие от осадков"},
			{"city_storage", "Городской склад"},
			{"noDoorAction", "Не открывать двери автоматически при покупке"},
		}
		for _, fl in ipairs(boolFlags) do
			local chkRow = vgui.Create("DCheckBoxLabel", rightScroll)
			chkRow:Dock(TOP)
			chkRow:DockMargin(8, 4, 6, 0)
			chkRow:SetText(fl[2])
			chkRow:SetChecked(tobool(draft[fl[1]]))
			chkRow.OnChange = function(_, val)
				draft[fl[1]] = val and true or nil
			end
		end

		if istable(TR.FuncList) and #TR.FuncList > 0 then
			local fnHeader = vgui.Create("DLabel", rightScroll)
			fnHeader:Dock(TOP)
			fnHeader:DockMargin(8, 10, 6, 2)
			fnHeader:SetText("Серверные функции зоны:")

			local activeSet = {}
			for _, fid in ipairs(draft.funcs) do activeSet[fid] = true end

			for _, fnInfo in ipairs(TR.FuncList) do
				if fnInfo.zone then
					local fchk = vgui.Create("DCheckBoxLabel", rightScroll)
					fchk:Dock(TOP)
					fchk:DockMargin(16, 2, 6, 0)
					fchk:SetText(fnInfo.name .. (fnInfo.desc ~= "" and (" — " .. fnInfo.desc) or ""))
					fchk:SetChecked(activeSet[fnInfo.id] == true)
					fchk.OnChange = function(_, val)
						activeSet[fnInfo.id] = val and true or nil
						local nextFuncs = {}
						for k in pairs(activeSet) do nextFuncs[#nextFuncs + 1] = k end
						table.sort(nextFuncs)
						draft.funcs = #nextFuncs > 0 and nextFuncs or nil
					end
				end
			end
		end

		local polyLbl = vgui.Create("DLabel", rightScroll)
		polyLbl:Dock(TOP)
		polyLbl:DockMargin(8, 10, 6, 2)
		local function updatePolyLabel()
			polyLbl:SetText("Полигон зоны: вершин — " .. tostring(#draft.coords) .. " (нужно минимум 3; контур подсвечен в мире)")
		end
		updatePolyLabel()

		local polyBar = vgui.Create("DPanel", rightScroll)
		polyBar:Dock(TOP)
		polyBar:SetTall(30)
		polyBar:DockMargin(6, 2, 6, 2)
		polyBar:SetPaintBackground(false)

		local bAddPt = vgui.Create("DButton", polyBar)
		bAddPt:Dock(LEFT)
		bAddPt:SetWide(210)
		bAddPt:SetText("+ Добавить мою позицию в полигон")
		bAddPt.DoClick = function()
			local p = LocalPlayer():GetPos()
			draft.coords[#draft.coords + 1] = Vector(math.Round(p.x, 1), math.Round(p.y, 1), math.Round(p.z, 1))
			updatePolyLabel()
		end

		local bPopPt = vgui.Create("DButton", polyBar)
		bPopPt:Dock(LEFT)
		bPopPt:DockMargin(4, 0, 0, 0)
		bPopPt:SetWide(170)
		bPopPt:SetText("Удалить последнюю точку")
		bPopPt.DoClick = function()
			table.remove(draft.coords)
			updatePolyLabel()
		end

		local bClrPt = vgui.Create("DButton", polyBar)
		bClrPt:Dock(LEFT)
		bClrPt:DockMargin(4, 0, 0, 0)
		bClrPt:SetWide(140)
		bClrPt:SetText("Очистить полигон")
		bClrPt.DoClick = function()
			draft.coords = {}
			updatePolyLabel()
		end

		local ptBar = vgui.Create("DPanel", rightScroll)
		ptBar:Dock(TOP)
		ptBar:SetTall(30)
		ptBar:DockMargin(6, 2, 6, 4)
		ptBar:SetPaintBackground(false)

		local bGps = vgui.Create("DButton", ptBar)
		bGps:Dock(LEFT)
		bGps:SetWide(175)
		bGps:SetText("GPS = моя позиция")
		bGps.DoClick = function()
			local p = LocalPlayer():GetPos()
			draft.gps_point = Vector(math.Round(p.x, 1), math.Round(p.y, 1), math.Round(p.z, 1))
			surface.PlaySound("buttons/button14.wav")
		end

		local bCam = vgui.Create("DButton", ptBar)
		bCam:Dock(LEFT)
		bCam:DockMargin(4, 0, 0, 0)
		bCam:SetWide(175)
		bCam:SetText("Камера = мой взгляд")
		bCam.DoClick = function()
			local ep = LocalPlayer():EyePos()
			local ea = LocalPlayer():EyeAngles()
			draft.camPos = Vector(math.Round(ep.x, 1), math.Round(ep.y, 1), math.Round(ep.z, 1))
			draft.camAng = Angle(math.Round(ea.p, 1), math.Round(ea.y, 1), 0)
			surface.PlaySound("buttons/button14.wav")
		end

		local bTp = vgui.Create("DButton", ptBar)
		bTp:Dock(LEFT)
		bTp:DockMargin(4, 0, 0, 0)
		bTp:SetWide(175)
		bTp:SetText("Телепорт в центр зоны")
		bTp.DoClick = function()
			if not currentId or currentId == "" then return end
			nyn_sendEditAction(3, currentId)
		end

		local actBar = vgui.Create("DPanel", rightScroll)
		actBar:Dock(TOP)
		actBar:SetTall(36)
		actBar:DockMargin(6, 10, 6, 8)
		actBar:SetPaintBackground(false)

		local bSave = vgui.Create("DButton", actBar)
		bSave:Dock(LEFT)
		bSave:SetWide(240)
		bSave:SetText("Сохранить зону в JSON")
		bSave.DoClick = function()
			if not currentId or not string.match(currentId, "^[%w_%-]+$") then
				Derma_Message("Укажите корректный латинский ID зоны (буквы, цифры, _).", "Ошибка", "OK")
				return
			end
			if #draft.coords < 3 then
				Derma_Message("В полигоне зоны должно быть минимум 3 точки.", "Ошибка", "OK")
				return
			end
			nyn_sendEditAction(1, currentId, draft)
		end

		if not isNew then
			local bDel = vgui.Create("DButton", actBar)
			bDel:Dock(RIGHT)
			bDel:SetWide(180)
			bDel:SetText("Удалить зону")
			bDel.DoClick = function()
				Derma_Query("Удалить территорию '" .. tostring(currentId) .. "'?", "Подтверждение",
					"Удалить", function()
						nyn_sendEditAction(2, currentId)
						rightScroll:Clear()
						nyn_previewZone = nil
					end,
					"Отмена", function() end)
			end
		end
	end

	zoneList.OnRowSelected = function(_, _, row)
		local id = row:GetColumnText(1)
		local ter = TR.list[id]
		if ter then
			buildForm(id, TR.Serialize(ter), false)
		end
	end

	btnNew.DoClick = function()
		local p = LocalPlayer():GetPos()
		buildForm("zone_" .. math.random(100, 999), {
			m_type = TERRITORY_TYPE_PUBLIC,
			printName = "Новая территория",
			height = 220,
			propSpawn = TERRITORY_PROPSPAWN_ALLOWED_NOONE,
			lockDoors = TERRITORY_DOOR_ACTION_DEFAULT,
			coords = {
				Vector(math.Round(p.x - 128), math.Round(p.y - 128), math.Round(p.z - 8)),
				Vector(math.Round(p.x + 128), math.Round(p.y - 128), math.Round(p.z - 8)),
				Vector(math.Round(p.x + 128), math.Round(p.y + 128), math.Round(p.z - 8)),
				Vector(math.Round(p.x - 128), math.Round(p.y + 128), math.Round(p.z - 8)),
			},
		}, true)
	end

	btnHere.DoClick = function()
		if CURRENT_TERRITORY and TR.list[CURRENT_TERRITORY.name] then
			buildForm(CURRENT_TERRITORY.name, TR.Serialize(CURRENT_TERRITORY), false)
			refreshList()
		end
	end

	refreshList()
	if CURRENT_TERRITORY and TR.list[CURRENT_TERRITORY.name] then
		buildForm(CURRENT_TERRITORY.name, TR.Serialize(CURRENT_TERRITORY), false)
	end
end

hook.Add("TerritoriesUpdated", "nyn_EditorRefresh", function()
	if IsValid(nyn_editorFrame) then
		-- мягкое обновление без сброса текущей открытой формы
	end
end)

concommand.Add("rpoculus_teredit", nyn_openTerritoryEditor)
concommand.Add("territory_editor", nyn_openTerritoryEditor)
