--!strict

--| Services |--
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

--| Tables |--
local SurvivalBarsUI = {}

--| Constants |--
local SURVIVAL_CONFIG = GameConfig.UI.ResourceBars.Survival
local BAR_TWEEN_INFO = TweenInfo.new(SURVIVAL_CONFIG.BarTweenSeconds, Enum.EasingStyle.Linear)

local BAR_CONFIG = {
	Hunger = {
		FrameName = "HungerBar",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
	},
	Thirst = {
		FrameName = "ThirstBar",
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromScale(0, 0),
	},
}

--| Variables |--
local connections: {RBXScriptConnection} = {}

--| Local Functions |--
local function disconnectAll()
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
end

local function shouldAlwaysShowNumbers(playerGui: PlayerGui): boolean
	return playerGui:GetAttribute("ShowDisplayNumbers") == true
end

local function getAmountDisplay(root: Instance): TextLabel?
	local display = root:FindFirstChild("AmountDisplay", true)
	return if display and display:IsA("TextLabel") then display else nil
end

local function setNumberVisible(textLabel: TextLabel?, stroke: UIStroke?, visible: boolean)
	if not textLabel then
		return
	end

	textLabel.TextTransparency = visible and 0 or 1
	if stroke then
		stroke.Transparency = visible and 0 or 1
	end
end

local function findBar(playerGui: PlayerGui, frameName: string): Frame?
	local primaryUI = playerGui:FindFirstChild("PrimaryUI")
	local outerHUD = primaryUI and primaryUI:FindFirstChild("OuterHUD", true)
	local bar = outerHUD and outerHUD:FindFirstChild(frameName)
	return if bar and bar:IsA("Frame") then bar else nil
end

local function updateBar(playerGui: PlayerGui, character: Model, resourceName: string)
	local config = BAR_CONFIG[resourceName]
	if not config then
		return
	end

	local bar = findBar(playerGui, config.FrameName)
	if not bar then
		return
	end

	local fill = bar:FindFirstChild("Fill")
	if not fill or not fill:IsA("Frame") then
		return
	end

	local current = character:GetAttribute(resourceName)
	local maxValue = character:GetAttribute(resourceName .. "Max")
	if typeof(current) ~= "number" then current = 0 end
	if typeof(maxValue) ~= "number" or maxValue <= 0 then maxValue = 100 end

	local ratio = math.clamp(current / maxValue, 0, 1)
	fill.AnchorPoint = config.AnchorPoint
	fill.Position = config.Position
	TweenService:Create(fill, BAR_TWEEN_INFO, { Size = UDim2.fromScale(ratio, 1) }):Play()

	local amountDisplay = getAmountDisplay(bar)
	if amountDisplay then
		amountDisplay.Text = string.format("%d/%d", math.floor(current + 0.5), math.floor(maxValue + 0.5))
	end
end

local function bindBarNumberVisibility(playerGui: PlayerGui, bar: Frame)
	local amountDisplay = getAmountDisplay(bar)
	if not amountDisplay then
		return
	end

	local stroke = amountDisplay:FindFirstChild("UIStroke")
	local hovered = false

	local function refresh()
		setNumberVisible(amountDisplay, if stroke and stroke:IsA("UIStroke") then stroke else nil, shouldAlwaysShowNumbers(playerGui) or hovered)
	end

	refresh()
	table.insert(connections, bar.MouseEnter:Connect(function()
		hovered = true
		refresh()
	end))
	table.insert(connections, bar.MouseLeave:Connect(function()
		hovered = false
		refresh()
	end))
	table.insert(connections, playerGui:GetAttributeChangedSignal("ShowDisplayNumbers"):Connect(refresh))
end

local function bindCharacter(playerGui: PlayerGui, character: Model)
	disconnectAll()

	for resourceName, config in pairs(BAR_CONFIG) do
		local bar = findBar(playerGui, config.FrameName)
		if bar then
			bindBarNumberVisibility(playerGui, bar)
		end

		updateBar(playerGui, character, resourceName)

		table.insert(connections, character:GetAttributeChangedSignal(resourceName):Connect(function()
			updateBar(playerGui, character, resourceName)
		end))
		table.insert(connections, character:GetAttributeChangedSignal(resourceName .. "Max"):Connect(function()
			updateBar(playerGui, character, resourceName)
		end))
	end
end

--| Module Functions |--
function SurvivalBarsUI.init(baseCtx: any)
	local player = baseCtx.player
	local playerGui = baseCtx.playerGui

	if player.Character then
		task.defer(bindCharacter, playerGui, player.Character)
	end

	player.CharacterAdded:Connect(function(character)
		bindCharacter(playerGui, character)
	end)

	playerGui.DescendantAdded:Connect(function(child)
		if (child.Name == "HungerBar" or child.Name == "ThirstBar") and player.Character then
			bindCharacter(playerGui, player.Character)
		end
	end)
end

return SurvivalBarsUI
