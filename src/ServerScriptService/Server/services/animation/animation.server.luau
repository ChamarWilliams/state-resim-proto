local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local AnimationPermissions = require(script.Parent.permissions.permissions)
local Remote = require(ServerScriptService.Server.services.NetworkService.network.remotes)
local ServerNetworkService

local _remotes = {
	replicate = Remote:GetEvent("AnimationBroadcast"),
}

local ActiveAnimations = {}

local function ExtractAnimId(animId)
	if typeof(animId) == "string" then
		local num = string.match(animId, "%d+")
		return tonumber(num) or 0
	end
	return 0
end

local function AddActiveAnimation(player, character, animData, trackId, looped, priority, speed)
    local playerName = player.Name
    if not ActiveAnimations[playerName] then
        ActiveAnimations[playerName] = { Player = player, Animations = {} }
    end
    
    local payload = {
        AnimationId = animData.AnimationId,
        Character = character,
        Data = animData,
        TrackId = trackId,
        Looped = looped,
        Priority = priority,
        Speed = speed,
        Name = animData.Name,
        StartTime = os.time(),
		Action = "Play",
		
    }
    
    ActiveAnimations[playerName].Animations[trackId] = payload
	
	ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server) 
    ServerNetworkService:AddPersistentAction(
        player, 
        "Anim_" .. tostring(trackId), 
        nil, 
        payload, 
        looped and -1 or 10
    )
end

local function RemoveActiveAnimation(player, trackId)
    local playerName = player.Name
    if ActiveAnimations[playerName] and ActiveAnimations[playerName].Animations[trackId] then
        ActiveAnimations[playerName].Animations[trackId] = nil
        
		ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server) 
        ServerNetworkService:RemovePersistentAction(player, "Anim_" .. tostring(trackId))

        if next(ActiveAnimations[playerName].Animations) == nil then
            ActiveAnimations[playerName] = nil
        end
    end
end

local function SyncAnimationsForNewPlayer(newPlayer)
    for _, group in pairs(ActiveAnimations) do
        local originalPlayer = group.Player
        if originalPlayer == newPlayer then continue end
        
        for trackId, animEntry in pairs(group.Animations) do
            _remotes.replicate:FireClient(newPlayer, animEntry, originalPlayer)
        end
    end
end

Players.PlayerAdded:Connect(function(player)
    player.CharacterAdded:Wait()
    task.wait(1) 
    SyncAnimationsForNewPlayer(player)
end)

Players.PlayerRemoving:Connect(function(player)
    ActiveAnimations[player.Name] = nil
end)

_remotes.replicate.OnServerEvent:Connect(function(player, data)
    if not player or not data or typeof(data) ~= "table" then return end
    if not data.Character or data.Character.Parent ~= workspace.Alive then return end
    if player.Character ~= data.Character then return end

    local numericId = ExtractAnimId(data.AnimationId)
    local permissions = AnimationPermissions.GetAnimationPermissions(player, numericId)
	if not permissions then
		print("No Perms")
        return
    end

    local animData = {
        Name = data.Name or "Animation",
        AnimationId = data.AnimationId,
        Category = permissions.AllowedCategories[1] or "Movement",
        SubCategory = "General"
    }

	if not AnimationPermissions.ValidateAnimation(player, animData) then
		print("Not Valid")
        return
    end

    if data.Action == "Play" then
        AddActiveAnimation(
            player, 
            data.Character, 
            animData, 
            data.TrackId, 
            data.Looped, 
            data.Priority, 
            data.Speed
        )
    elseif data.Action == "Completed" or data.Action == "Stop" then
        RemoveActiveAnimation(player, data.TrackId)
    end

    for _, otherPlayer in ipairs(Players:GetPlayers()) do
        if otherPlayer ~= player then
            _remotes.replicate:FireClient(otherPlayer, data, player)
        end
    end
end)