--!strict

local MovementProcessor = {}
local Styles = {}
local InitializedPlayers = {}

local Players = game:GetService("Players")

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
			accepted = result.accepted,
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

local function makeNetworkContext(player: Player, char: Model, action: string, data: any, tick: number, networkService: any?, actionId: string?)
	local context = {
		player = player,
		character = char,
		action = action,
		data = data,
		clientTick = tick,
		serverTick = networkService and networkService:GetTick() or nil,
		category = data.Category,
		style = data.Style,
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

function MovementProcessor:Handle(player: Player, action: string, data: any, tick: number, networkService: any?, actionId: string?)
	local char = player.Character
	if not char or typeof(data) ~= "table" or not data.Category then
		if networkService and actionId then
			networkService:RecordUnifiedActionResult(actionId, {
				accepted = false,
				error = "Invalid movement request.",
			})
		end
		return
	end

	if char:GetAttribute("SpawnProtected") == true then
		if networkService and actionId then
			networkService:RecordUnifiedActionResult(actionId, {
				accepted = false,
				error = "Spawn protection allows movement input only.",
			})
		end
		return
	end

	local category = data.Category
	local categoryTable = Styles[category]

	if not categoryTable then
		if networkService and actionId then
			networkService:RecordUnifiedActionResult(actionId, {
				accepted = false,
				error = ("Movement category '%s' not found."):format(tostring(category)),
			})
		end
		return
	end

	local styleName = data.Style or ("base" .. category)
	local styleModule = categoryTable[styleName]

	if not styleModule then
		if networkService and actionId then
			networkService:RecordUnifiedActionResult(actionId, {
				accepted = false,
				error = ("Movement style '%s' not found in category '%s'."):format(tostring(styleName), tostring(category)),
			})
		end
		return
	end

	local handler = styleModule[action]
	if not handler then
		if networkService and actionId then
			networkService:RecordUnifiedActionResult(actionId, {
				accepted = false,
				error = ("Movement action '%s' not found in %s/%s."):format(tostring(action), tostring(category), tostring(styleName)),
			})
		end
		return
	end

	local context = makeNetworkContext(player, char, action, data, tick, networkService, actionId)
	context.style = styleName

	local result = handler(player, data, tick, context)
	recordResult(networkService, actionId, result)
	return result
end

Players.PlayerRemoving:Connect(function(player)
	InitializedPlayers[player] = nil
end)

return MovementProcessor
