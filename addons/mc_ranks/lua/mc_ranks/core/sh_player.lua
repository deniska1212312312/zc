--[[-------------------------------------------------------------------------
    Project: RPOCULUS - Core Framework Рефакторинг
    Author: Spoffer Dev Team
    Environment: Shared / Client / Server Core Modules
    Note: Чистая среда разработки. Локальная рабочая копия.
---------------------------------------------------------------------------]]

function MRS.ResolveGroup(grp)
	if not isstring(grp) or grp == "" or not istable(MRS.Ranks) then return nil end
	if MRS.Ranks[grp] then return grp end

	local needle = utf8 and utf8.lower and utf8.lower(grp) or string.lower(grp)
	for k in pairs(MRS.Ranks) do
		if isstring(k) then
			local hay = utf8 and utf8.lower and utf8.lower(k) or string.lower(k)
			if hay == needle then return k end
		end
	end

	return nil
end

function MRS.GetPlayerGroup(tm)
	if not istable(MRS.Ranks) then return nil end
	local tname = team.GetName(tm)

	for k, v in pairs(MRS.Ranks) do
		if istable(v.job) and v.job[tname] then
			return k
		end
	end

	local teams = (DarkRP and DarkRP.Teams) or RPExtraTeams
	local jobTbl = istable(teams) and teams[tm]
	if istable(jobTbl) then
		local hint = (istable(jobTbl.rank) and jobTbl.rank[1])
			or (istable(jobTbl.rank_max) and jobTbl.rank_max[1])
			or (istable(jobTbl.nlrank) and jobTbl.nlrank[1])
		if hint then
			return MRS.ResolveGroup(hint)
		end
	end
end

function MRS.GetActiveRankData(ply)
	local group = MRS.ResolveGroup(MRS.GetNWdata(ply, "Group"))
	local rank_id = tonumber(MRS.GetNWdata(ply, "Rank"))
	if not group or not rank_id then return nil end
	if not MRS.Ranks[group] or not MRS.Ranks[group].ranks[rank_id] then return nil end
	if rank_id < 1 then return end
	local rank = MRS.Ranks[group].ranks[rank_id]

	return group, rank, rank_id, MRS.Ranks[group]
end

function MRS.GetPlyRank(ply, grp)
	local realGrp = MRS.ResolveGroup(grp)
	if not realGrp then return 0 end

	local group = MRS.ResolveGroup(MRS.GetNWdata(ply, "Group"))

	if group and group == realGrp then
		return tonumber(MRS.GetNWdata(ply, "Rank")) or 1
	end

	if IsValid(ply) and ply.MRSdata and istable(ply.MRSdata.Stored) then
		local entry = ply.MRSdata.Stored[realGrp] or ply.MRSdata.Stored[grp]
		if not entry then
			local needle = string.lower(realGrp)
			for k, v in pairs(ply.MRSdata.Stored) do
				if isstring(k) and string.lower(k) == needle and istable(v) then
					entry = v
					break
				end
			end
		end
		if istable(entry) then
			return tonumber(entry.rank) or 1, entry.time
		end
	end

	return 1
end

function MRS.Notify(a, b, c, d)
	if SERVER then
		net.Start("MRS.Notify")
		net.WriteString(b)
		net.WriteString(c)
		net.WriteUInt(d, 2)
		net.Send(a)
	else
		MRS.DoNotify(a, b, c)
	end
end

function MRS.SmallNotify(message, ply, type)
	if SERVER then
		if DarkRP then
			DarkRP.notify(ply, type, 5, message)
		elseif ix then
			ix.util.Notify(message, ply)
		else
			ply:ChatPrint(message)
		end
	else
		if GAMEMODE.AddNotify then
			GAMEMODE:AddNotify(message, type, 5)
		elseif ix then
			ix.util.Notify(message)
		else
			ply:ChatPrint(message)
		end
	end
end

function MRS.IsAdministrator(ply)
	if ply:EntIndex() == 0 then return true end
	return MRS.Administrators[ply:GetUserGroup()]
end

function MRS.RankPermissions(ply)
	if MRS.IsAdministrator(ply) then
		return true, true
	end

	local group = MRS.GetNWdata(ply, "Group")
	local rank = MRS.GetNWdata(ply, "Rank")

	if not MRS.Ranks[group] or not MRS.Ranks[group].ranks[rank] then return false end

	local rank_tbl = MRS.Ranks[group].ranks[rank]

	return rank_tbl.can_promote, rank_tbl.can_demote
end

function MRS.GetNWdata(ply, id)
	if IsValid(ply) and ply.MRSdata and ply.MRSdata[id] then
		return ply.MRSdata[id]
	end

	if CLIENT and IsValid(ply) and ply.GetNWString then
		if id == "Group" then
			local grp = ply:GetNWString("MRS_Group", "")
			if grp ~= "" then return grp end
		elseif id == "Rank" then
			local rnk = ply:GetNWInt("MRS_Rank", 0)
			if rnk > 0 then return rnk end
		end
	end

	return false
end

function MRS.GetSelfNWdata(ply, id)
	if not ply.MRSdata_self or not ply.MRSdata_self[id] then return false end

	return ply.MRSdata_self[id]
end

function MRS.DataShare(ply)
	if SERVER then
		MRS.SendDataToClient({
			index = "Ranks",
			data = table.Copy(MRS.Ranks)
		}, ply)
	else
		net.Start("MRS.DataShare")
		net.SendToServer()
	end
end

function MRS.GetSData(ply, data, def)
	if CLIENT and not ply then
		ply = LocalPlayer()
	end

	if not ply.MRSdata or not ply.MRSdata.Stored or not ply.MRSdata.Stored[data] then return def end

	return ply.MRSdata.Stored[data]
end

if CLIENT then
	net.Receive("MRS.GetBigData", function(l, ply)
		local bytes_number = net.ReadUInt(32)
		local compressed_data = net.ReadData(bytes_number)
		local real_data = MRS.TableDecompress(compressed_data)

		if real_data.isplayerdata then
			local pl_d = Player(real_data.isplayerdata)
			if not IsValid(pl_d) then return end

			if not pl_d.MRSdata then
				pl_d.MRSdata = {}
				pl_d.MRSdata.Stored = {}
			end

			if not pl_d.MRSdata.Stored then
				pl_d.MRSdata.Stored = {}
			end

			if real_data.index == "none" then
				pl_d.MRSdata = real_data.data
			else
				pl_d.MRSdata.Stored[real_data.index] = real_data.data
			end

			return
		end

		MRS[real_data.index] = real_data.data

		if real_data.mod then
			for k, v in pairs(MRS[real_data.index]) do
				if v[real_data.mod] then
					v[real_data.mod] = Player(v[real_data.mod])
				end
			end
		end
	end)

	net.Receive("MRS.SetPData", function()
		local id = net.ReadString()
		local data = net.ReadString()
		local ply = net.ReadEntity()

		if tonumber(data) then data = tonumber(data) end

		if ply and IsValid(ply) and ply:IsPlayer() then
			if not ply.MRSdata then
				ply.MRSdata = {}
			end

			if data == "" then
				ply.MRSdata[id] = nil
			else
				ply.MRSdata[id] = data
			end

		elseif IsValid(LocalPlayer()) then
			if not LocalPlayer().MRSdata_self then
				LocalPlayer().MRSdata_self = {}
			end

			if data == "" then
				LocalPlayer().MRSdata_self[id] = nil
			else
				LocalPlayer().MRSdata_self[id] = data
			end
		end
	end)

	net.Receive("MRS.RanksUpdate", function()
		local id = net.ReadString()
		local data = net.ReadTable()
		if not id then return end
		MRS.Ranks[id] = data

		if MRS.SetupMenu then
			MRS.SetupMenu.OnRanksUpdate(id)
		end
	end)

	net.Receive("MRS.RanksRemove", function()
		local id = net.ReadString()
		MRS.Ranks[id] = nil

		if MRS.SetupMenu then
			MRS.SetupMenu.OnRanksUpdate(id)
		end
	end)

	net.Start("MRS.GetPData")
	net.SendToServer()
	MRS.DataShare()

	hook.Add("InitPostEntity", "MRS.InitSync", function()
		net.Start("MRS.GetPData")
		net.SendToServer()
		MRS.DataShare()
	end)

end