--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
--[[---------------------------------------------------------------------------
	FPP: модели, заблокированные по умолчанию (серверная часть)

	Список попадает в базу при первой загрузке данных FPP (server/settings.lua),
	дальше им управляют администраторы из меню FPP («Blocked models options»).
	Если модель из этого списка убрать через меню, в базе остаётся отметка,
	и после рестарта модель в список не возвращается.

	Сюда входят только модели, которых нет в списке разрешённых для спавна
	(allowed_spawnlist): взрывающиеся бочки и баллоны, бомбы и снаряды PHX,
	огромные пропы PHX, кран, поезда и контейнеры. Игроки без права propspawn
	их и так не заспавнят, список нужен для тех, у кого право есть.
---------------------------------------------------------------------------]]
FPP = FPP or {}

FPP.DefaultBlockedModels = {
	-- взрывается от выстрела
	["models/props_c17/oildrum001_explosive.mdl"] = true,
	["models/props_junk/propane_tank001a.mdl"] = true,
	["models/props_explosive/explosive_butane_can.mdl"] = true,
	["models/props_explosive/explosive_butane_can02.mdl"] = true,
	["models/props_c17/canister_propane01a.mdl"] = true,
	["models/props_phx/oildrum001_explosive.mdl"] = true,

	-- бомбы и снаряды PHX
	["models/props_phx/mk-82.mdl"] = true,
	["models/props_phx/ww2bomb.mdl"] = true,
	["models/props_phx/torpedo.mdl"] = true,
	["models/props_phx/amraam.mdl"] = true,
	["models/props_phx/misc/flakshell_big.mdl"] = true,
	["models/props_phx/ball.mdl"] = true,
	["models/props_phx/cannonball.mdl"] = true,
	["models/props_phx/misc/smallcannonball.mdl"] = true,

	-- огромные пропы
	["models/props_phx/huge/evildisc_corp.mdl"] = true,
	["models/props_phx/playfield.mdl"] = true,
	["models/props_phx/huge/tower.mdl"] = true,
	["models/cranes/crane_frame.mdl"] = true,
	["models/props_combine/combine_train02a.mdl"] = true,
	["models/props_combine/combine_train02b.mdl"] = true,
	["models/props_trainstation/train001.mdl"] = true,
	["models/props_trainstation/train002.mdl"] = true,
	["models/props_trainstation/train003.mdl"] = true,
	["models/props_wasteland/cargo_container01.mdl"] = true,
	["models/props_wasteland/cargo_container01b.mdl"] = true,
	["models/props_wasteland/cargo_container01c.mdl"] = true,
}
