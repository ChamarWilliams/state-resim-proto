--!strict
local CombatProcessor = {}
local Styles = {}
local InitializedPlayers = {}

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local function Init()
	local stylesFolder = script.Parent:FindFirstChild("styles")
	if not stylesFolder then return end

	for _, categoryFolder in ipairs(stylesFolder:GetChildren()) do
		if categoryFolder:IsA("Folder") then
			Styles[categoryFolder.Name] = {}
			for _, moduleScript in ipairs(categoryFolder:GetChildren()) do
				if moduleScript:IsA("ModuleScript") then
					Styles[categoryFolder.Name][moduleScript.Name] = require(moduleScript)
				end
			end
		end
	end
end

Init()

local function recordResult(networkService: any?, actionId: string?, result: any)
	if not networkService or not actionId then
		return
	end

	if typeof(result) == "table" then
		networkService:RecordUnifiedActionResult(actionId, {
			accepted = result.accepted ~= false,
			result = result,
			error = result.error,
		})
	elseif result ~= nil then
		networkService:RecordUnifiedActionResult(actionId, {
			accepted = result == true,
			result = {
				accepted = result == true,
				raw = result,
			},
		})
	end
end

local function reject(networkService: any?, actionId: string?, message: string)
	if networkService and actionId then
		networkService:RecordUnifiedActionResult(actionId, {
			accepted = false,
			error = message,
		})
	end
	warn(message)
end

local function makeNetworkContext(player: Player, char: Model, action: string, data: any, tick: number, networkService: any?, actionId: string?)
	local context = {
		player = player,
		character = char,
		action = action,
		data = data,
		clientTick = tick,
		serverTick = networkService and networkService:GetTick() or nil,
		category = data.Category,
		style = data.Style or "Base",
		network = networkService,
		actionId = actionId,
	}

	if networkService then
		setmetatable(context, {
			__index = function(_, key)
				return networkService[key]
			end,
		})
	end

	return context
end

function CombatProcessor:Handle(player: Player, action: string, data: any, tick: number, networkService: any?, actionId: string?)
	local char = player.Character
	if not char or typeof(data) ~= "table" or not data.Category then
		reject(networkService, actionId, "Invalid combat request.")
		return
	end

	local category = data.Category
	local categoryTable = Styles[category]

	if not categoryTable then
		reject(networkService, actionId, ("Combat category '%s' not found."):format(tostring(category)))
		return
	end

	local styleName = data.Style or "Base"
	local styleModule = categoryTable[styleName]

	if not styleModule then
		reject(networkService, actionId, ("Combat style '%s' not found in category '%s'."):format(tostring(styleName), tostring(category)))
		return
	end

	local handler = styleModule[action]
	if not handler then
		reject(networkService, actionId, ("Combat action '%s' not found in %s/%s."):format(tostring(action), tostring(category), tostring(styleName)))
		return
	end

	local context = makeNetworkContext(player, char, action, data, tick, networkService, actionId)

	local result = handler(player, data, tick, context)
	recordResult(networkService, actionId, result)
	return result
end

Players.PlayerRemoving:Connect(function(player)
	InitializedPlayers[player] = nil
end)

return CombatProcessor
