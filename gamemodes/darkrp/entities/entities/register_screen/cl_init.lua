--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
include("shared.lua")

function ENT:Draw()
	self:DrawModel()
end

function ENT:ClearModel()
	if IsValid(self.model) then self.model:Remove() end
end

function ENT:OnRemove()
	self:ClearModel()
end

local nyn_regFrame

local nyn_C_READY   = Color(88, 186, 68)
local nyn_C_LOCKED  = Color(214, 62, 54)
local nyn_C_PENDING = Color(228, 162, 34)
local nyn_C_TRACK   = Color(8, 9, 12, 165)
local nyn_C_CARD    = Color(22, 24, 30, 235)
local nyn_C_EDGE    = Color(64, 68, 80, 140)

local function nyn_formatRemaining(sec)
	sec = math.max(0, math.ceil(tonumber(sec) or 0))
	local h = math.floor(sec / 3600)
	local m = math.ceil((sec % 3600) / 60)
	if m == 60 then
		h = h + 1
		m = 0
	end
	if h > 0 then
		return h .. " ч. " .. m .. " мин."
	end
	return m .. " мин."
end

local function nyn_drawCondRow(x, y, w, status, title, rightText, progress)
	local col = status == true and nyn_C_READY or (status == "wait" and nyn_C_PENDING or nyn_C_LOCKED)
	local icon = status == true and MSD.Icons48.check_bold or (status == "wait" and MSD.Icons48.alert or MSD.Icons48.close_thick)

	surface.SetDrawColor(nyn_C_CARD)
	surface.DrawRect(x, y, w, 32)
	surface.SetDrawColor(col)
	surface.DrawRect(x, y, 3, 32)

	if icon then
		surface.SetDrawColor(col)
		surface.SetMaterial(icon)
		surface.DrawTexturedRect(x + 10, y + 7, 18, 18)
	end

	draw.SimpleText(title, "MSDFont.19", x + 36, y + 15, MSD.Text.s, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
	draw.SimpleText(rightText, "MSDFont.19", x + w - 12, y + 15, col, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)

	if progress then
		surface.SetDrawColor(nyn_C_TRACK)
		surface.DrawRect(x + 36, y + 28, w - 48, 2)
		surface.SetDrawColor(col)
		surface.DrawRect(x + 36, y + 28, (w - 48) * math.Clamp(progress, 0, 1), 2)
	end
end

local function nyn_BuildWholesaleBlock(list, regEnt, summary)
	local function evalState()
		local minAge = tonumber(regEnt.BulkSellMinAge) or 2700
		local ageLeft = minAge - (CurTime() - regEnt:GetSpawnTime())
		local cdLeft = summary.cd - (CurTime() - summary.recv)
		local mult = regEnt:GetBulkSellMult(summary.sales)
		return {
			ageLeft = ageLeft,
			minAge = minAge,
			cdLeft = cdLeft,
			mult = mult,
			ready = (ageLeft <= 0) and (cdLeft <= 0) and (summary.count > 0),
		}
	end

	MSD.Header(list, "Оптовая ликвидация остатков")

	local BLOCK_H = 244
	local NOTE_TXT = "Итоговый тариф скупщика зависит от максимальной наценки кассы и активности розничных продаж."

	local card = vgui.Create("DPanel")
	card.StaticScale = {w = 1, fixed_h = BLOCK_H, minw = 260, minh = BLOCK_H}
	card.Paint = function(self, w, h)
		if not IsValid(regEnt) then return end
		local st = evalState()
		local cy = 0

		surface.SetDrawColor(nyn_C_CARD)
		surface.DrawRect(0, cy, w, 74)
		surface.SetDrawColor(st.ready and nyn_C_READY or nyn_C_EDGE)
		surface.DrawOutlinedRect(0, cy, w, 74, 1)

		draw.SimpleText("Расчётная выплата", "MSDFont.18", 14, cy + 8, MSD.Text.n, TEXT_ALIGN_LEFT)
		local sumLabel = summary.nodata and "—" or ("$" .. string.Comma(summary.total))
		draw.SimpleText(sumLabel, "MSDFont.32", 14, cy + 30, st.ready and nyn_C_READY or MSD.Text.l, TEXT_ALIGN_LEFT)

		local tierCol = st.mult > 1 and nyn_C_READY or (st.mult < 0.9 and nyn_C_LOCKED or nyn_C_PENDING)
		local tierTxt = st.mult > 1 and "Выгодный курс" or (st.mult < 0.9 and "Сниженный курс" or "Базовый курс")

		surface.SetDrawColor(ColorAlpha(tierCol, 34))
		surface.DrawRect(w - 168, cy + 11, 156, 52)
		surface.SetDrawColor(ColorAlpha(tierCol, 140))
		surface.DrawOutlinedRect(w - 168, cy + 11, 156, 52, 1)
		draw.SimpleText(tierTxt, "MSDFont.20", w - 90, cy + 25, tierCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		draw.SimpleText("оценка партии", "MSDFont.16", w - 90, cy + 46, MSD.Text.n, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

		if not summary.nodata then
			local cntInfo = summary.count .. " поз."
			if (summary.spoiled or 0) > 0 then
				cntInfo = cntInfo .. " (исп.: " .. summary.spoiled .. ")"
			end
			draw.SimpleText(cntInfo, "MSDFont.18", w - 180, cy + 37, MSD.Text.n, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		end

		cy = cy + 82
		draw.SimpleText("Требования для сдачи партии:", "MSDFont.18", 4, cy, MSD.Text.n, TEXT_ALIGN_LEFT)
		cy = cy + 24

		nyn_drawCondRow(
			0, cy, w,
			st.ageLeft <= 0 or "wait",
			"Точка отработала 45 минут",
			st.ageLeft <= 0 and "выполнено" or ("осталось " .. nyn_formatRemaining(st.ageLeft)),
			st.ageLeft > 0 and (1 - st.ageLeft / st.minAge) or nil
		)
		cy = cy + 36

		nyn_drawCondRow(
			0, cy, w,
			st.cdLeft <= 0 or "wait",
			"Интервал 3 часа между партиями",
			st.cdLeft <= 0 and "доступно" or ("через " .. nyn_formatRemaining(st.cdLeft))
		)
		cy = cy + 36

		nyn_drawCondRow(
			0, cy, w,
			summary.count > 0,
			"Ликвидный товар на витрине",
			summary.nodata and "нет сводки" or (summary.count > 0 and (summary.count .. " шт.") or "нет товара")
		)
		cy = cy + 40

		if self.nyn_wrapW ~= w then
			self.nyn_wrapW = w
			self.nyn_wrapTxt = MSD.TextWrap and MSD.TextWrap(NOTE_TXT, "MSDFont.17", w - 8) or NOTE_TXT
		end
		draw.DrawText(self.nyn_wrapTxt, "MSDFont.17", 4, cy, MSD.Text.n, TEXT_ALIGN_LEFT)
	end
	list:AddItem(card)

	local sellBtn = MSD.Button(list, "static", nil, 1, 48, "Сдать партию оптовому скупщику", function()
		if not evalState().ready then return end

		MSD.AskPopup(
			nil,
			"Сдать всю партию (" .. summary.count .. " шт.) оптом? Следующая сдача будет доступна через 3 ч.",
			nil,
			{"Подтвердить ($" .. string.Comma(summary.total) .. ")", function()
				if not IsValid(regEnt) then return end
				net.Start("nyn_register_ctrl")
					net.WriteUInt(3, 2)
					net.WriteEntity(regEnt)
				net.SendToServer()
				if IsValid(nyn_regFrame) then nyn_regFrame:Close() end
			end},
			{"Отмена", function() end}
		)
	end)

	if IsValid(sellBtn) then
		sellBtn.Think = function(self)
			if IsValid(regEnt) then
				self.disabled = not evalState().ready
			end
		end
	end
end

local function nyn_OpenManageUI(regEnt, screenEnt, summary)
	if not LocalPlayer():IsFreeman() then return end
	if IsValid(nyn_regFrame) then return end

	local SW, SH = math.max(ScrW() / 3, 460), 220
	if regEnt.BulkSell then
		SW = math.max(ScrW() / 2.45, 650)
		SH = math.min(58 + 3 * 52 + 52 + 244 + 52 + 12, ScrH() * 0.9)
	end

	nyn_regFrame = vgui.Create("MSDSimpleFrame")
	nyn_regFrame:SetSize(SW, SH)
	nyn_regFrame:SetDraggable(false)
	nyn_regFrame:Center()
	nyn_regFrame:MakePopup()
	nyn_regFrame:SetAlpha(1)
	nyn_regFrame:AlphaTo(255, 0.25)
	nyn_regFrame.Think = function(self)
		if not IsValid(regEnt) or not IsValid(screenEnt) or not LocalPlayer():IsFreeman() or LocalPlayer():GetPos():DistToSqr(screenEnt:GetPos()) > 90000 then
			self:Close()
		end
	end
	nyn_regFrame.Paint = function(self, w, h)
		Derma_DrawBackgroundBlur(self, self.startTime)
		MSDX.Draw(0, 0, 0, w, h, MSD.Theme.d)
		MSDX.Draw(0, 0, 0, w, 50, MSD.Theme.l)
		surface.SetDrawColor(MSD.Config.MainColor["p"])
		surface.DrawRect(0, 48, w, 2)
		draw.DrawText("Управление кассой — " .. regEnt:GetStorageName(), "MSDFont.24", 14, 12, color_white, TEXT_ALIGN_LEFT)
	end

	MSD.CloseButtonIcon(nyn_regFrame, SW - 160, 5, 150, 40, "Закрыть", function()
		nyn_regFrame:Close()
	end)

	nyn_regFrame.list = vgui.Create("MSDPanelList", nyn_regFrame)
	nyn_regFrame.list:SetSize(SW - 12, SH - 58)
	nyn_regFrame.list:SetPos(6, 54)
	nyn_regFrame.list:EnableVerticalScrollbar()
	nyn_regFrame.list:EnableHorizontal(true)
	nyn_regFrame.list:SetSpacing(3)
	nyn_regFrame.list.IgnoreVbar = true

	local storeTitle = regEnt:GetStorageName()
	MSD.TextEntry(nyn_regFrame.list, "static", nil, 1, 50, "", "Вывеска точки:", storeTitle, function(_, value)
		storeTitle = utf8.sub(value or "", 0, 20)
	end, true)

	local markupPct = math.Round(regEnt:GetCustomPrice() * 100)
	MSD.TextEntry(nyn_regFrame.list, "static", nil, 1, 50, "", "Торговая наценка в % (до 200%):", markupPct, function(_, value)
		markupPct = tonumber(value) or 0
	end, true, nil, nil, true)

	MSD.Button(nyn_regFrame.list, "static", nil, 1, 48, "Применить параметры", function()
		if not IsValid(regEnt) then return end
		net.Start("nyn_register_ctrl")
			net.WriteUInt(1, 2)
			net.WriteEntity(regEnt)
			net.WriteString(storeTitle)
			net.WriteFloat(math.Round(markupPct / 100, 2))
		net.SendToServer()
		nyn_regFrame:Close()
	end)

	if not regEnt.BulkSell then return end

	summary = summary or {cd = 0, total = 0, count = 0, sales = 0, spoiled = 0, recv = CurTime(), nodata = true}
	nyn_BuildWholesaleBlock(nyn_regFrame.list, regEnt, summary)
end

local function nyn_makeScrollList(parent, x, y, w, h)
	local plist = vgui.Create("MSDPanelList", parent)
	plist:SetSize(w, h)
	plist:SetPos(x, y)
	plist:EnableVerticalScrollbar()
	plist:EnableHorizontal(true)
	plist:SetSpacing(2)
	plist.sliderColor = Color(228, 162, 34, 80)
	plist.IgnoreVbar = true
	return plist
end

local function nyn_OpenGunRegUI(base, ent)
	if not LocalPlayer():IsFreeman() then return end
	if IsValid(nyn_regFrame) then return end

	local SW, SH = ScrW() * 0.6, ScrH() * 0.8

	DarkRP.ViewFocus = {
		ent = ent,
		ang = 180,
		point = Vector(4.47, 0.14, 3),
		drawp = true,
		fade = false
	}

	nyn_regFrame = vgui.Create("MSDSimpleFrame")
	nyn_regFrame:SetSize(SW, SH)
	nyn_regFrame:SetDraggable(false)
	nyn_regFrame:Center()
	nyn_regFrame:MakePopup()
	nyn_regFrame:SetAlpha(1)
	nyn_regFrame:AlphaTo(255, 0.25)
	nyn_regFrame.Think = function(self)
		if not IsValid(ent) or not IsValid(base) or not LocalPlayer():IsFreeman() or LocalPlayer():GetPos():DistToSqr(base:GetPos()) > 90000 then
			self:Close()
		end
	end
	nyn_regFrame.Paint = function(self, w, h)
		MSD.Blur(self, 5, 5, 255, 20, w, h)
		MSDX.Draw(0, 0, 0, w, h, MSD.Theme.d)
		MSDX.Draw(0, 0, 0, w, 50, MSD.Theme.l)
		surface.SetDrawColor(MSD.Config.MainColor["p"])
		surface.DrawRect(0, 48, w, 2)
		draw.DrawText("Реестр огнестрельного оружия", "MSDFont.25", 14, 12, color_white, TEXT_ALIGN_LEFT)
	end

	nyn_regFrame.OnClose = function()
		if DarkRP.ViewFocus then
			DarkRP.ViewFocus.fade = true
		end
	end

	MSD.CloseButtonIcon(nyn_regFrame, SW - 160, 5, 150, 40, "Закрыть", function()
		nyn_regFrame:Close()
	end)

	nyn_regFrame.list = nyn_makeScrollList(nyn_regFrame, SW / 2, 70, SW / 2 - 10, SH - 70)
	local dlist = nyn_makeScrollList(nyn_regFrame, 5, 70, SW / 2 - 10, SH - 70)

	nyn_regFrame.LoadData = function(id, item)
		dlist:Clear()
		MSD.Header(dlist, item.name or "Оружие")

		if item.register and item.register.id then
			MSD.InfoHeader(dlist, "Серийный номер: " .. item.register.id)
		else
			MSD.InfoHeader(dlist, "Оружия нет в базе данных US N.L.R.")
		end

		if item.register and item.register.passid ~= DarkRP.CharacterID(LocalPlayer()) then
			MSD.InfoHeader(dlist, "Оружие успешно зарегистрировано в базе данных US N.L.R.")
			return
		end

		local passes = {}
		for _, v in ipairs(player.GetAll()) do
			passes[DarkRP.PassId(v)] = true
		end

		if not item.register or item.register.passid == DarkRP.CharacterID(LocalPlayer()) then
			MSD.InfoHeader(dlist, "Введите номер паспорта получателя для оформления оружия")

			local passInput = ""
			MSD.TextEntry(dlist, "static", nil, 1, 50, "", "Номер паспорта:", "", function(self, value)
				value = tonumber(value)
				if not value then
					passInput = ""
					self.error = "Номер не верный"
					return
				end
				passInput = string.sub(tostring(value), 0, 12)
				self.error = nil

				if not passes[passInput] then
					self.error = "Номер не найден"
				end
			end, true, nil, nil, true)

			MSD.Button(dlist, "static", nil, 1, 50, "Подать заявление $" .. McINV.WeaponTax(item), function()
				if passInput == "" or not IsValid(base) then return end
				net.Start("nyn_register_ctrl")
					net.WriteUInt(2, 2)
					net.WriteEntity(base)
					net.WriteUInt(id, 10)
					net.WriteString(passInput)
				net.SendToServer()
				nyn_regFrame:Close()
			end)
		end
	end

	McINV.StorageUI = nyn_regFrame

	local invType = INV_WEAPON
	nyn_regFrame.Update = function(inv)
		nyn_regFrame.list:Clear()
		if not istable(inv) or not istable(inv[invType]) then return end

		for id, item in pairs(inv[invType]) do
			if not DarkRP.SingleWep.FireArms[item.class] then continue end
			local entt = McINV.GetItem(invType, item.class)
			if not entt then continue end

			local btn = McINV.InventoryItem(nyn_regFrame.list, entt, invType, item, function()
				nyn_regFrame.LoadData(id, item)
			end, nil, McINV.Tax(entt.price or 0, invType, item))
			btn.main.mat = MSD:Icon("file_document")

			hook.Call("InventoryStorageUI", nil, ent, invType, item, id, btn, nyn_regFrame.list)
		end
	end

	nyn_regFrame.Update(base.inv)
end

local nyn_CarParts = {
	{class = "parts_hull",    name = "Кузов / шасси"},
	{class = "parts_engine",  name = "Двигатель"},
	{class = "parts_glass",   name = "Стёкла"},
	{class = "parts_battery", name = "Аккумулятор", fixed = true},
}

local function nyn_OpenCarPartsUI(base, ent)
	if not LocalPlayer():IsFreeman() then return end
	if LocalPlayer():Team() ~= TEAM_CAR then return end
	if IsValid(nyn_regFrame) then return end

	local SW, SH = ScrW() * 0.6, ScrH() * 0.8

	DarkRP.ViewFocus = {
		ent = ent,
		ang = 180,
		point = Vector(4.47, 0.14, 3),
		drawp = true,
		fade = false
	}

	nyn_regFrame = vgui.Create("MSDSimpleFrame")
	nyn_regFrame:SetSize(SW, SH)
	nyn_regFrame:SetDraggable(false)
	nyn_regFrame:Center()
	nyn_regFrame:MakePopup()
	nyn_regFrame:SetAlpha(1)
	nyn_regFrame:AlphaTo(255, 0.25)
	nyn_regFrame.Think = function(self)
		if not IsValid(ent) or not IsValid(base) or not LocalPlayer():IsFreeman() or LocalPlayer():GetPos():DistToSqr(base:GetPos()) > 90000 then
			self:Close()
		end
	end
	nyn_regFrame.Paint = function(self, w, h)
		MSD.Blur(self, 5, 5, 255, 20, w, h)
		MSDX.Draw(0, 0, 0, w, h, MSD.Theme.d)
		MSDX.Draw(0, 0, 0, w, 50, MSD.Theme.l)
		surface.SetDrawColor(MSD.Config.MainColor["p"])
		surface.DrawRect(0, 48, w, 2)
		draw.DrawText("Заказ автозапчастей | Опыт: " .. LocalPlayer():JobXP("car"), "MSDFont.25", 14, 12, color_white, TEXT_ALIGN_LEFT)
	end

	nyn_regFrame.OnClose = function()
		if DarkRP.ViewFocus then
			DarkRP.ViewFocus.fade = true
		end
	end

	MSD.CloseButtonIcon(nyn_regFrame, SW - 160, 5, 150, 40, "Закрыть", function()
		nyn_regFrame:Close()
	end)

	local dlist = nyn_makeScrollList(nyn_regFrame, 5, 70, SW / 2 - 10, SH - 70)
	nyn_regFrame.list = nyn_makeScrollList(nyn_regFrame, SW / 2, 70, SW / 2 - 10, SH - 70)

	local function scanVehicles()
		local cars = {}
		for _, v in ipairs(ents.FindInSphere(base:GetPos(), base.CarPartScanRange or 1500)) do
			if v:GetClass() ~= "gmod_sent_vehicle_fphysics_base" then continue end
			cars[#cars + 1] = v
		end
		table.sort(cars, function(a, b)
			return a:GetPos():DistToSqr(base:GetPos()) < b:GetPos():DistToSqr(base:GetPos())
		end)
		return cars
	end

	nyn_regFrame.LoadParts = function(car)
		nyn_regFrame.list:Clear()
		MSD.Header(nyn_regFrame.list, "Запчасти")

		local cd
		if IsValid(car) and McCD and McCD.Cars then
			cd = McCD.Cars[car:GetSpawn_List()]
		end

		local carprice
		if cd and cd.price then
			carprice = cd.donate and cd.price * 150 or cd.price
		end

		if IsValid(car) then
			MSD.InfoHeader(nyn_regFrame.list, "Модель: " .. (cd and cd.name or car:GetSpawn_List() or "неизвестна"))
		else
			MSD.InfoHeader(nyn_regFrame.list, "Выберите авто для заказа запчастей")
		end

		local mults = base.CarPartMult or {}

		for _, part in ipairs(nyn_CarParts) do
			local data = DarkRP.Junk[part.class]
			if not data then continue end

			local raw
			if part.fixed then
				raw = data.price
			else
				if not IsValid(car) then continue end
				local mult = mults[part.class]
				if not mult then continue end
				raw = carprice and math.Round(carprice * mult) or data.price
			end

			local price = McINV.Tax(raw)

			MSD.Button(nyn_regFrame.list, "static", nil, 1, 50, part.name .. " — $" .. price, function()
				if not part.fixed and not IsValid(car) then return end
				if not IsValid(base) then return end

				net.Start("nyn_carparts_order")
					net.WriteEntity(base)
					net.WriteString(part.class)
					net.WriteEntity(part.fixed and NULL or car)
				net.SendToServer()
				nyn_regFrame:Close()
			end)
		end
	end

	nyn_regFrame.Update = function()
		dlist:Clear()
		MSD.Header(dlist, "Автотранспорт в радиусе")

		local cars = scanVehicles()
		if #cars == 0 then
			MSD.InfoHeader(dlist, "Рядом нет автотранспорта.")
		end

		for _, car in ipairs(cars) do
			local cd = McCD and McCD.Cars and McCD.Cars[car:GetSpawn_List()]
			if not cd then continue end
			local label = cd.name or car:GetSpawn_List() or "Авто"

			MSD.Button(dlist, "static", nil, 1, 50, label, function()
				nyn_regFrame.LoadParts(car)
			end)
		end

		MSD.Button(dlist, "static", nil, 1, 50, "Обновить список", function()
			nyn_regFrame.Update()
		end)

		nyn_regFrame.LoadParts(nil)
	end

	nyn_regFrame.Update()
end

net.Receive("nyn_register_ctrl", function()
	local base = net.ReadEntity()
	local ent = net.ReadEntity()
	local mode = net.ReadUInt(2)
	if not IsValid(base) or not IsValid(ent) then return end

	if mode == 2 then
		nyn_OpenCarPartsUI(base, ent)
		return
	end

	if mode == 1 then
		local bytes_number = net.ReadInt(32)
		if bytes_number <= 0 or bytes_number > 1048576 then return end
		local compressed_data = net.ReadData(bytes_number)
		local data = DarkRP.TableDecompress(compressed_data)
		base.inv = data

		nyn_OpenGunRegUI(base, ent)
		return
	end

	local summary
	if net.ReadBool() then
		summary = {
			cd = net.ReadUInt(16),
			total = net.ReadUInt(32),
			count = net.ReadUInt(16),
			sales = net.ReadUInt(16),
			spoiled = net.ReadUInt(16),
			recv = CurTime(),
		}
	end

	nyn_OpenManageUI(base, ent, summary)
end)
