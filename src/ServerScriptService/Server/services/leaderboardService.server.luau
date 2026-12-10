--!strict
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteRegistry = require(ServerScriptService.Server.services.NetworkService.network.remotes)
local GetLeaderboardSnapshot = RemoteRegistry:GetFunction("GetLeaderboardSnapshot")

local DataService = require(ServerScriptService.Server.services.data.data)

local function buildEntry(player: Player)
    local charData = DataService:GetActiveCharacterData(player)
    if not charData then return nil end

    local info = charData.Info or {}

    local charName = info.Name or ""
    local surname = info.Surname or ""
    local alias = info.Alias or ""

    local characterName = alias ~= "" and alias or charName ~= "" and charName or player.Name

    return {
        userId  = player.UserId,
        name    = characterName,
        surname = surname,
        username = player.Name,
        alias   = alias,
        stat    = info.Kills or 0,
        level   = info.Level or 1,
        rank    = info.Rank or 0,
    }
end

GetLeaderboardSnapshot.OnServerInvoke = function(requestingPlayer: Player)
    local entries = {}

    for _, plr in ipairs(Players:GetPlayers()) do
        local record = buildEntry(plr)
        if record then
            table.insert(entries, record)
        end
    end

    table.sort(entries, function(a, b)
        if a.stat ~= b.stat then
            return a.stat > b.stat
        end
        return a.name < b.name
    end)

    local maxEntries = 20
    if #entries > maxEntries then
        for i = #entries, maxEntries + 1, -1 do
            table.remove(entries, i)
        end
    end

    return entries
end
