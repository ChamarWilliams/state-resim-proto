--!strict
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

local PostureBarUI = {}

local BAR_TWEEN_INFO = TweenInfo.new(0.1, Enum.EasingStyle.Linear)
local FLASH_TWEEN_INFO = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TEXT_FADE_INFO = TweenInfo.new(0.1, Enum.EasingStyle.Linear)

local PARRY_GOLD = Color3.fromRGB(236, 194, 4)

local currentConnections = {}
local prevPosture = 0
local lastParryState = false

local function shouldAlwaysShowNumbers(playerGui: PlayerGui): boolean
	return playerGui:GetAttribute("ShowDisplayNumbers") == true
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

local function getAmountDisplay(root: Instance): TextLabel?
	local display = root:FindFirstChild("AmountDisplay", true)
	if display and display:IsA("TextLabel") then
		return display
	end

	local fallback = root:FindFirstChild("TextLabel", true)
	return if fallback and fallback:IsA("TextLabel") then fallback else nil
end

local function darkenColor(color: Color3, amount: number): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, math.clamp(v - amount, 0, 1))
end

local function updatePostureDisplay(barUI: Frame, character: Model, originalColor: Color3)
	local fill = barUI:FindFirstChild("Fill") :: Frame
	local amountDisplay = getAmountDisplay(barUI)
	
	if not fill then return end

	local current = character:GetAttribute("Posture")
	local max = character:GetAttribute("PostureMax")

	if typeof(current) ~= "number" then current = 0 end
	if typeof(max) ~= "number" or max <= 0 then max = 100 end
	
	local ratio = math.clamp(current / max, 0, 1)

	fill.AnchorPoint = Vector2.new(0.5, 0)
	fill.Position = UDim2.fromScale(0.5, 0)
	local goalSize = UDim2.fromScale(ratio, 1)
	TweenService:Create(fill, BAR_TWEEN_INFO, {Size = goalSize}):Play()

	if amountDisplay then
		amountDisplay.Text = string.format("%d/%d", math.floor(current + 0.5), math.floor(max + 0.5))
	end

	if current < prevPosture then
		fill.BackgroundColor3 = darkenColor(originalColor, 0.2)
		TweenService:Create(fill, FLASH_TWEEN_INFO, {BackgroundColor3 = originalColor}):Play()
	end

	prevPosture = current
end

function PostureBarUI.init(baseCtx)
	local player = baseCtx.player
	local playerGui = baseCtx.playerGui

	local function findPostureBar(): Frame?
		local primaryUI = playerGui:FindFirstChild("PrimaryUI")
		local postureBar = primaryUI and primaryUI:FindFirstChild("PostureBar", true)
		return if postureBar and postureBar:IsA("Frame") then postureBar else nil
	end
	
	local function bindCharacter(char: Model)
		for _, conn in ipairs(currentConnections) do conn:Disconnect() end
		table.clear(currentConnections)
		
		local postureBar = findPostureBar()
		if not postureBar then return end
		
		local fill = postureBar:FindFirstChild("Fill") :: Frame
		local amountDisplay = getAmountDisplay(postureBar)
		local stroke = amountDisplay and amountDisplay:FindFirstChild("UIStroke") :: UIStroke
		local hovered = false
		if not fill then return end
		
		local originalColor = fill.BackgroundColor3
		lastParryState = false

		if amountDisplay then
			local function refreshNumberVisibility()
				setNumberVisible(amountDisplay, stroke, shouldAlwaysShowNumbers(playerGui) or hovered)
			end

			refreshNumberVisibility()
			
			table.insert(currentConnections, postureBar.MouseEnter:Connect(function()
				hovered = true
				refreshNumberVisibility()
			end))

			table.insert(currentConnections, postureBar.MouseLeave:Connect(function()
				hovered = false
				refreshNumberVisibility()
			end))

			table.insert(currentConnections, playerGui:GetAttributeChangedSignal("ShowDisplayNumbers"):Connect(refreshNumberVisibility))
		end

		updatePostureDisplay(postureBar, char, originalColor)
		
		table.insert(currentConnections, char:GetAttributeChangedSignal("Posture"):Connect(function()
			updatePostureDisplay(postureBar, char, originalColor)
		end))
		
		table.insert(currentConnections, char:GetAttributeChangedSignal("PostureMax"):Connect(function()
			updatePostureDisplay(postureBar, char, originalColor)
		end))

		task.spawn(function()
			while char.Parent and task.wait(0.05) do
				local isParrying = StateManager:GetClientState("Parrying")
				
				if isParrying and not lastParryState then
					fill.BackgroundColor3 = PARRY_GOLD
					TweenService:Create(fill, FLASH_TWEEN_INFO, {BackgroundColor3 = originalColor}):Play()
				end
				
				lastParryState = isParrying
			end
		end)
	end
	
	if player.Character then
		task.spawn(function() bindCharacter(player.Character) end)
	end
	
	player.CharacterAdded:Connect(bindCharacter)
	playerGui.DescendantAdded:Connect(function(child)
		if child.Name == "PostureBar" and player.Character then
			bindCharacter(player.Character)
		end
	end)
end

return PostureBarUI
