--!strict
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local ForceBarUI = {}

local FORCE_CONFIG = GameConfig.UI.ResourceBars.Force
local BAR_TWEEN_INFO = TweenInfo.new(FORCE_CONFIG.BarTweenSeconds, Enum.EasingStyle.Linear)
local COLOR_TWEEN_INFO = TweenInfo.new(FORCE_CONFIG.ColorTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FLASH_TWEEN_INFO = TweenInfo.new(FORCE_CONFIG.FlashTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local FORCE_COLOR_NORMAL = FORCE_CONFIG.NormalColor
local FORCE_FLASH_DRAIN_COLOR = FORCE_CONFIG.DrainFlashColor

local currentConnections = {}
local prevForce = 0
local forceColorToken = 0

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

local function flashForceColor(fill: Frame)
	forceColorToken += 1
	local token = forceColorToken

	TweenService:Create(fill, FLASH_TWEEN_INFO, {BackgroundColor3 = FORCE_FLASH_DRAIN_COLOR}):Play()
	task.delay(FLASH_TWEEN_INFO.Time, function()
		if forceColorToken == token and fill.Parent then
			TweenService:Create(fill, COLOR_TWEEN_INFO, {BackgroundColor3 = FORCE_COLOR_NORMAL}):Play()
		end
	end)
end

local function updateForceDisplay(forceUI: Frame, character: Model)
    local fill = forceUI:FindFirstChild("Fill") :: Frame
	local amountDisplay = getAmountDisplay(forceUI)
    
    if not fill then return end

    local current = character:GetAttribute("Force") or 100
	local max = character:GetAttribute("ForceMax") or character:GetAttribute("MaxForce") or 100
    
    local ratio = math.clamp(current / max, 0, 1)
    
	fill.AnchorPoint = Vector2.new(0, 0)
	fill.Position = UDim2.fromScale(0, 0)
    local goalSize = UDim2.fromScale(ratio, 1)
    TweenService:Create(fill, BAR_TWEEN_INFO, {Size = goalSize}):Play()
    
	if amountDisplay then
		amountDisplay.Text = string.format("%d/%d", math.floor(current + 0.5), math.floor(max + 0.5))
    end
    
    if current < prevForce then
		flashForceColor(fill)
	elseif fill.BackgroundColor3 ~= FORCE_COLOR_NORMAL then
		TweenService:Create(fill, COLOR_TWEEN_INFO, {BackgroundColor3 = FORCE_COLOR_NORMAL}):Play()
    end
    
    prevForce = current
end

function ForceBarUI.init(baseCtx)
    local player = baseCtx.player
    local playerGui = baseCtx.playerGui

    local function findForceBar(): Frame?
        local primaryUI = playerGui:FindFirstChild("PrimaryUI")
        local forceBar = primaryUI and primaryUI:FindFirstChild("ForceBar", true)
        return if forceBar and forceBar:IsA("Frame") then forceBar else nil
    end
    
    local function bindCharacter(char: Model)
        for _, conn in ipairs(currentConnections) do conn:Disconnect() end
        table.clear(currentConnections)
        
        local forceBar = findForceBar()
        
        if not forceBar then 
            return 
        end
        
        local fill = forceBar:FindFirstChild("Fill")
		local text = getAmountDisplay(forceBar)
		local stroke = text and text:FindFirstChild("UIStroke")
		local hovered = false
        
        if fill and text and stroke then
			local function refreshNumberVisibility()
				setNumberVisible(text :: TextLabel, stroke :: UIStroke, shouldAlwaysShowNumbers(playerGui) or hovered)
			end

			refreshNumberVisibility()
            
            table.insert(currentConnections, forceBar.MouseEnter:Connect(function()
				hovered = true
				refreshNumberVisibility()
            end))

            table.insert(currentConnections, forceBar.MouseLeave:Connect(function()
				hovered = false
				refreshNumberVisibility()
            end))

			table.insert(currentConnections, playerGui:GetAttributeChangedSignal("ShowDisplayNumbers"):Connect(refreshNumberVisibility))
        end

        prevForce = char:GetAttribute("Force") or 100
        updateForceDisplay(forceBar, char)
        
        table.insert(currentConnections, char:GetAttributeChangedSignal("Force"):Connect(function()
            updateForceDisplay(forceBar, char)
        end))
        
		table.insert(currentConnections, char:GetAttributeChangedSignal("ForceMax"):Connect(function()
            updateForceDisplay(forceBar, char)
        end))

		table.insert(currentConnections, char:GetAttributeChangedSignal("MaxForce"):Connect(function()
			updateForceDisplay(forceBar, char)
		end))
    end
    
    if player.Character then
        task.spawn(function() bindCharacter(player.Character) end)
    end
    
    player.CharacterAdded:Connect(bindCharacter)
    playerGui.DescendantAdded:Connect(function(child)
        if child.Name == "ForceBar" and player.Character then
            bindCharacter(player.Character)
        end
    end)
end

return ForceBarUI
