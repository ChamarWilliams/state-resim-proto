--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)

local WeaponArrayUI = {}

local ACTIVE_COLOR = Color3.fromRGB(255, 255, 255)
local INACTIVE_COLOR = Color3.fromRGB(162, 162, 162)
local CRIT_COOLDOWN_COLOR = Color3.fromRGB(255, 132, 132)
local INACTIVE_CRIT_COOLDOWN_COLOR = Color3.fromRGB(142, 92, 92)
local TWEEN_SPEED = 0.14
local EQUIPPED_SCALE = 1.08
local UNEQUIPPED_SCALE = 1

local lifecycleConnections: { [string]: RBXScriptConnection } = {}
local characterConnections: { [string]: RBXScriptConnection } = {}
local primaryWatcherConnection: RBXScriptConnection? = nil
local serverReady = false

local function disconnectConnections(connections: { [string]: RBXScriptConnection })
	for _, connection in pairs(connections) do
		if connection then
			connection:Disconnect()
		end
	end
	table.clear(connections)
end

local function clearCharacterConnections()
	disconnectConnections(characterConnections)
end

local function clearAllConnections()
	disconnectConnections(characterConnections)
	disconnectConnections(lifecycleConnections)
end

local function getOrCreateTemplate(container: Frame): TextLabel?
	local template = container:FindFirstChild("Template", true) :: TextLabel
	if not template then
		template = Instance.new("TextLabel")
		template.Name = "Template"
		template.Size = UDim2.new(0, 100, 0, 20)
		template.BackgroundTransparency = 1
		template.TextColor3 = INACTIVE_COLOR
		template.TextSize = 14
		template.Font = Enum.Font.SourceSans
		template.Visible = false
		template.Parent = container
	end
	return template
end

local function ensureLayout(container: Frame)
	if not container:FindFirstChildOfClass("UIListLayout") then
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 5)
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.SortOrder = Enum.SortOrder.Name
		layout.Parent = container
	end
end

local function isValidWeapon(weaponID: any): boolean
	if not weaponID then return false end
	local str = tostring(weaponID):lower()
	if str == "nil" or str == "none" or str == "" or str:match("snilide") then
		return false
	end
	return true
end

local function isCritOnCooldownForSlot(character: Model, slotName: string): boolean
	if not Cooldowns:IsOnCooldown("Crit") then
		return false
	end

	local cooldownSlot = character:GetAttribute("CritCooldownSlot")
	if typeof(cooldownSlot) ~= "string" or cooldownSlot == "" or cooldownSlot == "None" then
		return character:GetAttribute("EquippedWeaponSlot") == slotName
	end

	return cooldownSlot == slotName
end

local function ensureScale(label: TextLabel): UIScale
	local scale = label:FindFirstChild("EquippedScale")
	if scale and scale:IsA("UIScale") then
		return scale
	end

	local newScale = Instance.new("UIScale")
	newScale.Name = "EquippedScale"
	newScale.Scale = UNEQUIPPED_SCALE
	newScale.Parent = label
	return newScale
end

local function applyLabelVisual(label: TextLabel, equipped: boolean, critOnCooldown: boolean)
	local visualKey = if equipped
		then (if critOnCooldown then "equippedCrit" else "equipped")
		else (if critOnCooldown then "unequippedCrit" else "unequipped")
	if label:GetAttribute("WeaponVisualKey") == visualKey then
		return
	end

	label:SetAttribute("WeaponVisualKey", visualKey)

	local targetColor = if equipped
		then (if critOnCooldown then CRIT_COOLDOWN_COLOR else ACTIVE_COLOR)
		else (if critOnCooldown then INACTIVE_CRIT_COOLDOWN_COLOR else INACTIVE_COLOR)
	local targetScale = if equipped then EQUIPPED_SCALE else UNEQUIPPED_SCALE
	local scale = ensureScale(label)
	local tweenInfo = TweenInfo.new(TWEEN_SPEED, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)

	TweenService:Create(label, tweenInfo, { TextColor3 = targetColor }):Play()
	TweenService:Create(scale, tweenInfo, { Scale = targetScale }):Play()
end

local function scheduleRefreshes(containerFrame: Frame, character: Model)
	for _, delaySeconds in ipairs({ 0, 0.15, 0.5, 1.25 }) do
		task.delay(delaySeconds, function()
			if character.Parent and containerFrame.Parent then
				WeaponArrayUI.updateWeaponDisplay(containerFrame, character)
			end
		end)
	end
end

function WeaponArrayUI.updateWeaponDisplay(container: Frame, character: Model)
	local primaryWeaponID = character:GetAttribute("PrimaryWeaponID")
	local secondaryWeaponID = character:GetAttribute("SecondaryWeaponID")
	local equippedWeaponID = character:GetAttribute("EquippedWeaponID")
	local equippedWeaponSlot = character:GetAttribute("EquippedWeaponSlot")

	local hasPrimary = isValidWeapon(primaryWeaponID)
	local hasSecondary = isValidWeapon(secondaryWeaponID)

	local primaryName = if hasPrimary then tostring(primaryWeaponID) else nil
	local secondaryName = if hasSecondary then tostring(secondaryWeaponID) else nil

	local isPrimaryEquipped = false
	local isSecondaryEquipped = false

	if isValidWeapon(equippedWeaponID) then
		if equippedWeaponSlot == "Primary" then
			isPrimaryEquipped = true
		elseif equippedWeaponSlot == "Secondary" then
			isSecondaryEquipped = true
		else
			if primaryWeaponID == equippedWeaponID and hasPrimary then
				isPrimaryEquipped = true
			elseif secondaryWeaponID == equippedWeaponID and hasSecondary then
				isSecondaryEquipped = true
			end
		end
	end

	local template = getOrCreateTemplate(container)
	if not template then return end
	ensureLayout(container)
	local primaryCritOnCooldown = isCritOnCooldownForSlot(character, "Primary")
	local secondaryCritOnCooldown = isCritOnCooldownForSlot(character, "Secondary")

	local currentLabels = {}
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("TextLabel") and (child.Name == "Primary" or child.Name == "Secondary") then
			currentLabels[child.Name] = child
		end
	end

	if primaryName then
		local label = currentLabels["Primary"]
		if not label then
			label = template:Clone() :: TextLabel
			label.Name = "Primary"
			label.Visible = true
			label.Parent = container
			currentLabels["Primary"] = label
		end
		label.Text = primaryName
		applyLabelVisual(label, isPrimaryEquipped, primaryCritOnCooldown)
	else
		if currentLabels["Primary"] then
			currentLabels["Primary"]:Destroy()
			currentLabels["Primary"] = nil
		end
	end

	if secondaryName then
		local label = currentLabels["Secondary"]
		if not label then
			label = template:Clone() :: TextLabel
			label.Name = "Secondary"
			label.Visible = true
			label.Parent = container
			currentLabels["Secondary"] = label
		end
		label.Text = secondaryName
		applyLabelVisual(label, isSecondaryEquipped, secondaryCritOnCooldown)
	else
		if currentLabels["Secondary"] then
			currentLabels["Secondary"]:Destroy()
			currentLabels["Secondary"] = nil
		end
	end
end

function WeaponArrayUI.init(baseCtx: any, expectedContainerFrame: Frame?)
	WeaponArrayUI.cleanup()

	local localPlayer = Players.LocalPlayer
	if not localPlayer then return end

	local playerGui = (baseCtx and baseCtx.playerGui) or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then return end

	if not primaryWatcherConnection then
		primaryWatcherConnection = playerGui.ChildAdded:Connect(function(child)
			if child.Name == "PrimaryUI" then
				task.defer(function()
					WeaponArrayUI.init(baseCtx, expectedContainerFrame)
				end)
			end
		end)
	end

	local primaryUI = playerGui:FindFirstChild("PrimaryUI") :: ScreenGui?
	if not primaryUI then
		lifecycleConnections["PrimaryUIAdded"] = playerGui.ChildAdded:Connect(function(child)
			if child.Name == "PrimaryUI" then
				WeaponArrayUI.init(baseCtx, expectedContainerFrame)
			end
		end)
		return
	end

	local containerFrame = primaryUI:FindFirstChild("WeaponArray", true) :: Frame
	if not containerFrame then
		lifecycleConnections["WeaponArrayAdded"] = primaryUI.DescendantAdded:Connect(function(child)
			if child.Name == "WeaponArray" then
				WeaponArrayUI.init(baseCtx, expectedContainerFrame)
			end
		end)
		return
	end

	local Remotes = ReplicatedStorage:WaitForChild("Remotes", 5)
	local PlayerSession = Remotes and Remotes:WaitForChild("PlayerSession", 5) :: RemoteEvent

	local function setupCharacterTracking(character: Model)
		serverReady = true
		clearCharacterConnections()
		WeaponArrayUI.updateWeaponDisplay(containerFrame, character)

		local attributesToTrack = {
			"PrimaryWeaponID",
			"SecondaryWeaponID",
			"EquippedWeaponID",
			"EquippedWeaponSlot",
			"CritCooldownSlot",
			"DataLoaded"
		}

		for _, attrName in ipairs(attributesToTrack) do
			characterConnections[attrName] = character:GetAttributeChangedSignal(attrName):Connect(function()
				WeaponArrayUI.updateWeaponDisplay(containerFrame, character)
			end)
		end

		local lastPrimaryCritCooldown = isCritOnCooldownForSlot(character, "Primary")
		local lastSecondaryCritCooldown = isCritOnCooldownForSlot(character, "Secondary")
		characterConnections["CritCooldownVisual"] = RunService.Heartbeat:Connect(function()
			if not character.Parent then
				clearCharacterConnections()
				return
			end

			local primaryCritCooldown = isCritOnCooldownForSlot(character, "Primary")
			local secondaryCritCooldown = isCritOnCooldownForSlot(character, "Secondary")
			if primaryCritCooldown == lastPrimaryCritCooldown and secondaryCritCooldown == lastSecondaryCritCooldown then
				return
			end

			lastPrimaryCritCooldown = primaryCritCooldown
			lastSecondaryCritCooldown = secondaryCritCooldown
			WeaponArrayUI.updateWeaponDisplay(containerFrame, character)
		end)

		scheduleRefreshes(containerFrame, character)
	end

	local function runInitialization()
		if localPlayer.Character then
			setupCharacterTracking(localPlayer.Character)
		end
		if not lifecycleConnections["CharacterAdded"] then
			lifecycleConnections["CharacterAdded"] = localPlayer.CharacterAdded:Connect(setupCharacterTracking)
		end
	end

	if localPlayer.Character
		and (
			isValidWeapon(localPlayer.Character:GetAttribute("PrimaryWeaponID"))
			or isValidWeapon(localPlayer.Character:GetAttribute("SecondaryWeaponID"))
			or isValidWeapon(localPlayer.Character:GetAttribute("EquippedWeaponID"))
		) then
		serverReady = true
		runInitialization()
	elseif PlayerSession then
		lifecycleConnections["ServerDataGate"] = PlayerSession.OnClientEvent:Connect(function(action, extra, payload)
			if action == "DataReady" and not serverReady then
				serverReady = true
				runInitialization()
			end
		end)
	else
		serverReady = true
		runInitialization()
	end
end

function WeaponArrayUI.cleanup()
	clearAllConnections()
	serverReady = false
end

return WeaponArrayUI
