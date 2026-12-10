--!strict
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CombatTagUI = {}

local HOVER_COLOR = Color3.fromRGB(192, 192, 192)
local NORMAL_COLOR = Color3.fromRGB(255, 255, 255)
local HOVER_TRANSPARENCY = 0.3
local NORMAL_TRANSPARENCY = 0

local MortalTitleVariants = {
	"EXISTENTIAL THREAT DRAWS NEAR",
	"EXISTENCE FRAGILE",
	"VOID'S EMBRACE NEARS",
	"LIFE THREAD THINNING",
	"FINALITY APPROACHES"
}

local MessageLogs = {
	["Mortal"] = {
		"Your existence hangs by a single thread.",
		"The laws of reality no longer protect you.",
		"One mistake is all it takes now.",
		"The abyss is watching your every move.",
		"Your soul is exposed to the elements."
	}
}

local wasCombatActive = false
local isHovering = false
local lastMessageCategory = ""
local currentFlavorText = ""
local currentMainTitle = ""
local heartbeatConnection: RBXScriptConnection? = nil
local isTweening = false

local function getActiveSource(combatData: any)
	local now = os.clock()
	local activeSource = nil
	local highestPriority = -1

	if combatData and combatData.Sources then
		if combatData.Sources["MortalTag"] then
			return combatData.Sources["MortalTag"]
		end

		for _, data in pairs(combatData.Sources) do
			if now < data.EndTime then
				if data.Priority > highestPriority then
					highestPriority = data.Priority
					activeSource = data
				end
			end
		end
	end
	return activeSource
end

local function updateCombatTagDisplay(uiElement: TextLabel, subLabel: TextLabel, combatData: any)
	local activeSource = getActiveSource(combatData)
	local now = os.clock()

	local mainStroke = uiElement:FindFirstChildOfClass("UIStroke")
	local subStroke = subLabel:FindFirstChildOfClass("UIStroke")

	if activeSource then
		local category = activeSource.DisplayMessage or "Default"
		local timeLeft = activeSource.EndTime - now
		local roundedTime = math.clamp(math.ceil(timeLeft), 0, 999)
		local isMortal = (category == "Mortal") or (combatData.Sources and activeSource == combatData.Sources["MortalTag"])
		local displayCategory = isMortal and "Mortal" or "Combat"

		if displayCategory ~= lastMessageCategory and not isTweening then
			isTweening = true
			lastMessageCategory = displayCategory
			uiElement.Visible = true

			if isMortal then
				local titleBase = MortalTitleVariants[math.random(1, #MortalTitleVariants)]
				currentMainTitle = string.format("MORTAL DANGER | %s", titleBase)

				local options = MessageLogs["Mortal"]
				currentFlavorText = options[math.random(1, #options)]
			else
				currentMainTitle = "IN COMBAT"
				currentFlavorText = "YOU ARE IN DANGER"
			end

			uiElement.TextTransparency = 1
			subLabel.TextTransparency = 1
			if mainStroke then mainStroke.Transparency = 1 end
			if subStroke then subStroke.Transparency = 1 end

			uiElement.Text = currentMainTitle

			local fadeInInfo = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			local targetSubTrans = isHovering and HOVER_TRANSPARENCY or NORMAL_TRANSPARENCY

			local mainFade = TweenService:Create(uiElement, fadeInInfo, {TextTransparency = 0})
			local subFade = TweenService:Create(subLabel, fadeInInfo, {TextTransparency = targetSubTrans})

			if mainStroke then TweenService:Create(mainStroke, fadeInInfo, {Transparency = 0.45}):Play() end

			mainFade:Play()
			mainFade.Completed:Connect(function()
				subFade:Play()
				if subStroke then TweenService:Create(subStroke, fadeInInfo, {Transparency = 0.54}):Play() end
				subFade.Completed:Connect(function()
					isTweening = false
				end)
			end)
		end

		if not isTweening then
			subLabel.TextColor3 = isHovering and HOVER_COLOR or NORMAL_COLOR
			if isMortal then
				subLabel.Text = currentFlavorText
			else
				subLabel.Text = string.format("YOU ARE IN DANGER, %ds", roundedTime)
			end
		end

		wasCombatActive = true
	else
		if wasCombatActive and not isTweening then
			isTweening = true
			wasCombatActive = false
			lastMessageCategory = ""

			local fadeOutInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			local mainFade = TweenService:Create(uiElement, fadeOutInfo, {TextTransparency = 1})
			local subFade = TweenService:Create(subLabel, fadeOutInfo, {TextTransparency = 1})

			if subStroke then TweenService:Create(subStroke, fadeOutInfo, {Transparency = 1}):Play() end

			subFade:Play()
			subFade.Completed:Connect(function()
				mainFade:Play()
				if mainStroke then TweenService:Create(mainStroke, fadeOutInfo, {Transparency = 1}):Play() end
				mainFade.Completed:Connect(function()
					uiElement.Visible = false
					isTweening = false
				end)
			end)
		end
	end
end

function CombatTagUI.init(baseCtx)
	local player = baseCtx.player
	local playerGui = baseCtx.playerGui
	local StateManager = require(ReplicatedStorage.Shared.state.StateManager)

	local function bind()
		local primaryUI = playerGui:FindFirstChild("PrimaryUI")
		local hud = primaryUI and primaryUI:FindFirstChild("HUD")
		local combatTag = hud and hud:FindFirstChild("CombatTag") :: TextLabel?
		local subLabel = combatTag and combatTag:FindFirstChild("TextLabel") :: TextLabel?

		if not combatTag or not subLabel then
			return false
		end

		combatTag.MouseEnter:Connect(function() isHovering = true end)
		combatTag.MouseLeave:Connect(function() isHovering = false end)
		subLabel.MouseEnter:Connect(function() isHovering = true end)
		subLabel.MouseLeave:Connect(function() isHovering = false end)

		if heartbeatConnection then heartbeatConnection:Disconnect() end

		heartbeatConnection = RunService.Heartbeat:Connect(function()
			local character = player.Character
			if not character then return end
			local combatState = StateManager.Peek(character, "CombatTag")
			updateCombatTagDisplay(combatTag, subLabel, combatState)
		end)

		return true
	end

	if bind() then
		return
	end

	local childConnection: RBXScriptConnection?
	childConnection = playerGui.ChildAdded:Connect(function(child)
		if child.Name == "PrimaryUI" and bind() and childConnection then
			childConnection:Disconnect()
		end
	end)
end

return CombatTagUI
