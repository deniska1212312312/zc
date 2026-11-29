--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

if MSD and MSD.nyn_booted then return end

MSD = MSD or {}
MSD.nyn_booted = true
MSD.Version = "1.0.3"
MSD.Config = MSD.Config or {}
MSD.Modules = MSD.Modules or {}
MSD.AdminModules = MSD.AdminModules or {}
MSD.ModuleIds = MSD.ModuleIds or {}
MSD.Language = MSD.Language or {}

if SERVER then
	util.AddNetworkString( "MSD.GetConfigData" )
	util.AddNetworkString( "MSD.SaveConfig" )
end

function MSD.Load()
	if not file.Exists("msd_data", "DATA") then
		file.CreateDir("msd_data")
	end

	if SERVER then
		include("msd/sh_config.lua")
		include("msd/sh_language.lua")
		AddCSLuaFile("msd/sh_config.lua")
		AddCSLuaFile("msd/sh_language.lua")

		local f = file.Find( "msd/ui/*", "LUA" )
		for k,v in ipairs( f ) do
			AddCSLuaFile( "msd/ui/" .. v )
		end

	else
		include("msd/sh_config.lua")
		include("msd/sh_language.lua")
		MSDX = include("msd/ui/rndx.lua")

		local f = file.Find( "msd/ui/*", "LUA" )
		for k,v in ipairs( f ) do
			if v ~= "rndx.lua" then
				include( "msd/ui/" .. v )
			end
		end

		list.Set( "DesktopWindows", "MSDModulesSetup", {
			title		= "Настройки",
			icon		= "cyberhud/guard.png",
			width		= 960,
			height		= 700,
			onewindow	= true,
			init		= function( icon, window )
				window:Close()
				icon.Window = MSD.OpenMenuManager(g_ContextMenu)
			end
		} )

		list.Set( "DesktopWindows", "MSDAdminMenu", {
			title		= "Панель MM",
			icon		= "cyberhud/guard.png",
			width		= 960,
			height		= 700,
			onewindow	= true,
			init		= function( icon, window )
				window:Close()
				icon.Window = MSD.OpenAdminMenu(g_ContextMenu)
			end
		} )
	end

	MsgC( Color(174, 0, 255), "[MSD] Initialization done\n" )
end

MSD.Load()