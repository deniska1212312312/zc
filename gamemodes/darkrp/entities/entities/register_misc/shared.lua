--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]
ENT.Type = "anim"
ENT.Base = "base_gmodentity"
ENT.PrintName = "Касса (разное)"
ENT.Author = "RPOCULUS"
ENT.Spawnable = true
ENT.AdminSpawnable = false
ENT.CanPack = true
ENT.ShowOnHud = true

function ENT:SetupDataTables()
	self:NetworkVar("Entity", 0, "owning_ent")
	self:NetworkVar("Entity", 1, "screen")
	self:NetworkVar("Float", 0, "CustomPrice")
	self:NetworkVar("Float", 1, "Space")
	self:NetworkVar("Float", 2, "SpawnTime")
	self:NetworkVar("Float", 3, "MaxPrice")
	self:NetworkVar("String", 0, "StorageName")
end

ENT.SellTypes = {
	[INV_FOOD] = true,
	[INV_JUNK] = true,
	[INV_ENTITY] = true,
}

ENT.BulkSell = true
ENT.BulkSellMinAge = 45 * 60
ENT.BulkSellCooldown = 3 * 60 * 60
ENT.BulkSellBonusBelow = 0.3
ENT.BulkSellSalesNeeded = 25
ENT.BulkSellSalesWindow = 45 * 60
ENT.BulkSellPenaltyAbove = 1
ENT.BulkSellBase = 0.95
ENT.BulkSellBonus = 1.05
ENT.BulkSellPenalty = 0.7

function ENT:GetBulkSellMult(sales)
	local maxp = self:GetMaxPrice()
	if maxp > self.BulkSellPenaltyAbove then return self.BulkSellPenalty end
	if maxp < self.BulkSellBonusBelow and (sales or 0) >= self.BulkSellSalesNeeded then return self.BulkSellBonus end
	return self.BulkSellBase
end

if SERVER then
	function ENT:AddBulkSale()
		self.nyn_bulkSales = self.nyn_bulkSales or {}
		self.nyn_bulkSales[#self.nyn_bulkSales + 1] = CurTime()
	end

	function ENT:GetRecentSales()
		local sales = self.nyn_bulkSales or {}
		local cutoff = CurTime() - self.BulkSellSalesWindow
		local fresh = {}
		for _, t in ipairs(sales) do
			if t >= cutoff then
				fresh[#fresh + 1] = t
			end
		end
		self.nyn_bulkSales = fresh
		return #fresh
	end
end
