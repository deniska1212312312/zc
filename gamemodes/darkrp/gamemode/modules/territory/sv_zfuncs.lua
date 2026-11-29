--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
local TR = Territories

TR.RegisterFunc("scene_shelter", {
	name = "Сцена приюта (MQS)",
	desc = "Подгружает сцены shelter и hoboland при входе игроков и выгружает при пустой зоне",
	OnEnter = function(ter)
		if ter.loadedScene then return end
		ter.loadedScene = true
		if MQS and MQS.Scenes and MQS.Scenes.Load then
			MQS.Scenes.Load("shelter")
			MQS.Scenes.Load("hoboland")
		end
	end,
	OnExit = function(ter)
		if not ter:IsEmpty() or not ter.loadedScene then return end
		ter.loadedScene = nil
		if MQS and MQS.Scenes and MQS.Scenes.UnLoad then
			MQS.Scenes.UnLoad("shelter")
			MQS.Scenes.UnLoad("hoboland")
		end
	end,
})

TR.RegisterFunc("scene_dumpco", {
	name = "Сцена свалки (MQS)",
	desc = "Подгружает сцену dumpco при входе игроков и выгружает при пустой зоне",
	OnEnter = function(ter)
		if ter.loadedScene then return end
		ter.loadedScene = true
		if MQS and MQS.Scenes and MQS.Scenes.Load then
			MQS.Scenes.Load("dumpco")
		end
	end,
	OnExit = function(ter)
		if not ter:IsEmpty() or not ter.loadedScene then return end
		ter.loadedScene = nil
		if MQS and MQS.Scenes and MQS.Scenes.UnLoad then
			MQS.Scenes.UnLoad("dumpco")
		end
	end,
})

TR.RegisterFunc("cafe_stove", {
	name = "Кухонная плита кафе (100 кг + метка кафе)",
	desc = "Выставляет объём плиты 100 кг и помечает помещение как точку питания на карте",
	OnSpawn = function(ent, ter)
		if IsValid(ent) and ent.SetSpace then
			ent:SetSpace(100)
		end
		if istable(ter) then
			ter.propetytype = "food"
			if TerritoriesInfoUpdate then
				TerritoriesInfoUpdate()
			end
		end
	end,
})
