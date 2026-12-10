--!strict
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local HealthBarUI = {}

--|| Constants ||--
local HEALTH_CONFIG = GameConfig.UI.ResourceBars.Health
local BAR_TWEEN_INFO = TweenInfo.new(HEALTH_CONFIG.BarTweenSeconds, Enum.EasingStyle.Linear)
local COLOR_TWEEN_INFO = TweenInfo.new(HEALTH_CONFIG.ColorTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FLASH_TWEEN_INFO = TweenInfo.new(HEALTH_CONFIG.FlashTweenSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TEXT_FADE_INFO = TweenInfo.new(0.1, Enum.EasingStyle.Linear)

local HIGH_HEALTH_COLOR = HEALTH_CONFIG.HighColor
local MID_HEALTH_COLOR = HEALTH_CONFIG.MidColor
local LOW_HEALTH_COLOR = HEALTH_CONFIG.LowColor
local DAMAGE_FLASH_COLOR = HEALTH_CONFIG.DamageFlashColor
local HEAL_FLASH_COLOR = HEALTH_CONFIG.NonRegenHealFlashColor
local NON_REGEN_HEAL_FLASH_MIN_FRACTION = HEALTH_CONFIG.NonRegenHealFlashMinFraction
local HEALTH_REGEN_SUPPRESS_UNTIL_ATTRIBUTE = HEALTH_CONFIG.RegenSuppressUntilAttribute
local DEBUG_HEALTH_BAR = true

--|| State ||--
local currentConnections = {}
local prevHealth = 0
local healthColorToken = 0

local function debugPrint(...)
	if DEBUG_HEALTH_BAR then
		print("[HealthBarUI]", ...)
	end
end

local function debugWarn(...)
	warn("[HealthBarUI]", ...)
end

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

local function getHealthColor(ratio: number): Color3
	local clamped = math.clamp(ratio, 0, 1)

	if clamped <= 0.5 then
		return LOW_HEALTH_COLOR:Lerp(MID_HEALTH_COLOR, clamped / 0.5)
	end

	return MID_HEALTH_COLOR:Lerp(HIGH_HEALTH_COLOR, (clamped - 0.5) / 0.5)
end

local function tweenHealthColor(fill: Frame, targetColor: Color3, flashColor: Color3?)
	healthColorToken += 1
	local token = healthColorToken

	if flashColor then
		TweenService:Create(fill, FLASH_TWEEN_INFO, {BackgroundColor3 = flashColor}):Play()
		task.delay(FLASH_TWEEN_INFO.Time, function()
			if healthColorToken == token and fill.Parent then
				TweenService:Create(fill, COLOR_TWEEN_INFO, {BackgroundColor3 = targetColor}):Play()
			end
		end)
		return
	end

	TweenService:Create(fill, COLOR_TWEEN_INFO, {BackgroundColor3 = targetColor}):Play()
end

local function isHealthRegenSuppressed(character: Model?): boolean
	if not character then
		return false
	end

	local suppressUntil = character:GetAttribute(HEALTH_REGEN_SUPPRESS_UNTIL_ATTRIBUTE)
	return typeof(suppressUntil) == "number" and Workspace:GetServerTimeNow() <= suppressUntil
end

local function updateHealthDisplay(healthUI: Frame, humanoid: Humanoid, character: Model?)
    local fill = healthUI:FindFirstChild("Fill") :: Frame
	local amountDisplay = getAmountDisplay(healthUI)
    
    if not fill then return end

    local current = humanoid.Health
    local max = humanoid.MaxHealth
    
    local ratio = 0
    if max > 0 then
        ratio = math.clamp(current / max, 0, 1)
    end
	fill.AnchorPoint = Vector2.new(1, 0)
	fill.Position = UDim2.fromScale(1, 0)
    local goalSize = UDim2.fromScale(ratio, 1)
	local healthColor = getHealthColor(ratio)
    TweenService:Create(fill, BAR_TWEEN_INFO, {Size = goalSize}):Play()

	if amountDisplay then
		amountDisplay.Text = string.format("%d/%d", math.floor(current + 0.5), math.floor(max + 0.5))
    end

	if current < prevHealth then
		tweenHealthColor(fill, healthColor, DAMAGE_FLASH_COLOR)
	elseif current > prevHealth then
		local healAmount = current - prevHealth
		local forceFlash = max > 0 and healAmount >= (max * NON_REGEN_HEAL_FLASH_MIN_FRACTION)
		local isRegenIncrease = isHealthRegenSuppressed(character) and not forceFlash
		tweenHealthColor(fill, healthColor, if isRegenIncrease then nil else HEAL_FLASH_COLOR)
	else
		tweenHealthColor(fill, healthColor, nil)
    end

    prevHealth = current
end

function HealthBarUI.init(baseCtx)
    local player = baseCtx.player
    local playerGui = baseCtx.playerGui
	local uiRegistry = baseCtx.uiRegistry
    
    local function bindCharacter(char: Model)
		debugPrint("Binding character", char:GetFullName())

        for _, conn in ipairs(currentConnections) do conn:Disconnect() end
        table.clear(currentConnections)
        
        local hum = char:WaitForChild("Humanoid", 10) :: Humanoid
		if not hum then
			debugWarn("Missing Humanoid after 10 seconds for", char:GetFullName())
			return
		end

		local primaryUI = if uiRegistry and typeof(uiRegistry.FindPrimaryUI) == "function"
			then uiRegistry:FindPrimaryUI(0)
			else playerGui:FindFirstChild("PrimaryUI")
		if not primaryUI then
			return
		end

        local healthBar = primaryUI and primaryUI:FindFirstChild("HealthBar", true) 
        
        if not healthBar then 
			debugWarn("Could not find HealthBar under", primaryUI:GetFullName())
            return 
        end
        
        local fill = healthBar:FindFirstChild("Fill") :: Frame
		local amountDisplay = getAmountDisplay(healthBar)
		local stroke = amountDisplay and amountDisplay:FindFirstChild("UIStroke") :: UIStroke
		local hovered = false
        
		if not fill then
			debugWarn("HealthBar exists but missing child named Fill:", healthBar:GetFullName())
			return
		end
		if not fill:IsA("Frame") then
			debugWarn("HealthBar.Fill is not a Frame:", fill.ClassName, fill:GetFullName())
			return
		end
		if not amountDisplay then
			debugWarn("HealthBar is missing AmountDisplay TextLabel:", healthBar:GetFullName())
		end

		debugPrint("Bound", healthBar:GetFullName(), "HumanoidHealth", hum.Health, "Max", hum.MaxHealth)
        
		if amountDisplay then
			local function refreshNumberVisibility()
				setNumberVisible(amountDisplay, stroke, shouldAlwaysShowNumbers(playerGui) or hovered)
			end

			refreshNumberVisibility()
            
			table.insert(currentConnections, healthBar.MouseEnter:Connect(function()
				hovered = true
				refreshNumberVisibility()
            end))

			table.insert(currentConnections, healthBar.MouseLeave:Connect(function()
				hovered = false
				refreshNumberVisibility()
            end))

			table.insert(currentConnections, playerGui:GetAttributeChangedSignal("ShowDisplayNumbers"):Connect(refreshNumberVisibility))
        end

        prevHealth = hum.Health
        updateHealthDisplay(healthBar, hum, char)
        
        table.insert(currentConnections, hum.HealthChanged:Connect(function()
            updateHealthDisplay(healthBar, hum, char)
        end))
        
        table.insert(currentConnections, hum:GetPropertyChangedSignal("MaxHealth"):Connect(function()
            updateHealthDisplay(healthBar, hum, char)
        end))
    end
    
    if player.Character then
        task.spawn(function() bindCharacter(player.Character) end)
    end
    
    player.CharacterAdded:Connect(bindCharacter)
	playerGui.DescendantAdded:Connect(function(child)
		if child.Name == "HealthBar" and player.Character then
			bindCharacter(player.Character)
		end
	end)
end

return HealthBarUI
