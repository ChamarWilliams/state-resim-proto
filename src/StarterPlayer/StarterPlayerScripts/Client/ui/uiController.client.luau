--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UIRegistry = require(script.Parent.UIRegistry)
local UIStateService = require(script.Parent.UIStateService)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local uiRegistry = UIRegistry.new(playerGui)

UIStateService.Init(playerGui)
local defaultTweenInfo = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local UI_VISIBILITY_EXCLUDED = {
	MenuUI = true,
	LoadingUI = true,
	CharacterCustomization = true,
	CharacterCustomizationOld = true,
	CustomizationTransition = true,
}
local UI_FORCE_SHOW_ALLOWED = {
	PrimaryUI = true,
}
local uiVisibilityToken = 0

local function getTransparencyProperty(obj: Instance): string?
	if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
		return "TextTransparency"
	elseif obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
		return "ImageTransparency"
	elseif obj:IsA("CanvasGroup") then
		return "GroupTransparency"
	elseif obj:IsA("ViewportFrame") then
		return "BackgroundTransparency"
	elseif obj:IsA("GuiObject") then
		return "BackgroundTransparency"
	end
	return nil
end

local function TweenElementByOrder(root: Instance, visible: boolean, fadeTime: number?)
	local tInfo = fadeTime and TweenInfo.new(fadeTime) or defaultTweenInfo
	local tweenGroups: {[number]: {{obj: Instance, property: string}}} = {}

	for _, child in ipairs(root:GetDescendants()) do
		local rawOrder = child:GetAttribute("TweenOrder")
		local order = if typeof(rawOrder) == "number"
			then rawOrder
			elseif typeof(rawOrder) == "string" then tonumber(rawOrder)
			else nil
		if order and order == order then
			local prop = getTransparencyProperty(child)
			if prop then
				tweenGroups[order] = tweenGroups[order] or {}
				table.insert(tweenGroups[order], {obj = child, property = prop})
			end
		end
	end

	local sortedOrders = {}
	for order in pairs(tweenGroups) do table.insert(sortedOrders, order) end
	table.sort(sortedOrders, function(a, b)
		if visible then
			return a < b
		end
		return a > b
	end)

	for _, order in ipairs(sortedOrders) do
		local lastTween
		for _, data in ipairs(tweenGroups[order]) do
			if not visible then
				if data.obj:GetAttribute("OriginalTransparency") == nil then
					data.obj:SetAttribute("OriginalTransparency", data.obj[data.property])
				end
				lastTween = TweenService:Create(data.obj, tInfo, {[data.property] = 1})
			else
				local original = data.obj:GetAttribute("OriginalTransparency")
				local target = if typeof(original) == "number" then original else 0
				lastTween = TweenService:Create(data.obj, tInfo, {[data.property] = target})
				task.delay(tInfo.Time, function()
					if data.obj and data.obj.Parent then
						data.obj:SetAttribute("OriginalTransparency", nil)
					end
				end)
			end
			lastTween:Play()
		end

		if lastTween then
			lastTween.Completed:Wait()
		end
	end
end

local function SetUIVisible(visible: boolean, fadeTime: number?, forceShow: boolean?)
	local t = fadeTime or 0.5
	uiVisibilityToken += 1
	local token = uiVisibilityToken

	for _, gui in ipairs(playerGui:GetChildren()) do
		if not gui:IsA("ScreenGui") or UI_VISIBILITY_EXCLUDED[gui.Name] then continue end

		if not visible then
			gui:SetAttribute("WasEnabled", gui.Enabled)
			task.spawn(TweenElementByOrder, gui, false, t)

			task.delay(t, function()
				if uiVisibilityToken == token then
					gui.Enabled = false
				end
			end)
		else
			if gui:GetAttribute("WasEnabled") or (forceShow and UI_FORCE_SHOW_ALLOWED[gui.Name]) then
				gui.Enabled = true
				task.spawn(TweenElementByOrder, gui, true, t)
			end
			gui:SetAttribute("WasEnabled", nil)
		end
	end
end

local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local GetSettings = RemotesFolder:WaitForChild("GetSettings") :: RemoteFunction
local SetSetting = RemotesFolder:WaitForChild("SetSetting") :: RemoteEvent
local PlayerSession = RemotesFolder:FindFirstChild("PlayerSession") :: RemoteEvent?

local settings = GetSettings:InvokeServer() :: any
local gameplayReadyEvent = Instance.new("BindableEvent")
local gameplayReady = false
local watchedCharacter: Model? = nil
local watchedCharacterConnections: {RBXScriptConnection} = {}

local IMMEDIATE_HANDLERS = {
	menuUi = true,
	CharacterCustomization = true,
	CharacterCustomizationOld = true,
}

local function disconnectWatchedCharacter()
	for _, connection in ipairs(watchedCharacterConnections) do
		connection:Disconnect()
	end
	table.clear(watchedCharacterConnections)
	watchedCharacter = nil
end

local function getPrimaryUI(): ScreenGui?
	local primaryUI = playerGui:FindFirstChild("PrimaryUI")
	if primaryUI and primaryUI:IsA("ScreenGui") then
		return primaryUI
	end
	return nil
end

local function isGameplayUIReady(): boolean
	local character = player.Character
	if not character or not character.Parent then
		return false
	end

	if character:GetAttribute("InCustomization") == true then
		return false
	end

	if character:GetAttribute("SpawnInitializing") == true then
		return false
	end

	if character:GetAttribute("DataLoaded") ~= true then
		return false
	end

	return getPrimaryUI() ~= nil
end

local function refreshGameplayReady()
	local ready = isGameplayUIReady()
	playerGui:SetAttribute("GameplayUIReady", ready)

	if ready and not gameplayReady then
		gameplayReadyEvent:Fire()
	end

	gameplayReady = ready
end

local function watchCharacter(character: Model?)
	disconnectWatchedCharacter()

	if not character then
		refreshGameplayReady()
		return
	end

	watchedCharacter = character
	table.insert(watchedCharacterConnections, character:GetAttributeChangedSignal("DataLoaded"):Connect(refreshGameplayReady))
	table.insert(watchedCharacterConnections, character:GetAttributeChangedSignal("SpawnInitializing"):Connect(refreshGameplayReady))
	table.insert(watchedCharacterConnections, character:GetAttributeChangedSignal("InCustomization"):Connect(refreshGameplayReady))

	refreshGameplayReady()
end

local function waitForGameplayUIReady()
	while not isGameplayUIReady() do
		gameplayReadyEvent.Event:Wait()
	end
end

player.CharacterAdded:Connect(function(character)
	watchCharacter(character)
end)

player.CharacterRemoving:Connect(function()
	disconnectWatchedCharacter()
	refreshGameplayReady()
end)

playerGui.ChildAdded:Connect(function(child)
	if child.Name == "PrimaryUI" then
		refreshGameplayReady()
	end
end)

playerGui.ChildRemoved:Connect(function(child)
	if child.Name == "PrimaryUI" then
		refreshGameplayReady()
	end
end)

local function bindPlayerSession(remote: Instance)
	if not remote:IsA("RemoteEvent") then
		return
	end

	PlayerSession = remote
	remote.OnClientEvent:Connect(function(actionType)
		if actionType == "DataReady" or actionType == "ReturnedToMenu" then
			task.defer(refreshGameplayReady)
		end
	end)
end

if PlayerSession then
	bindPlayerSession(PlayerSession)
end

RemotesFolder.ChildAdded:Connect(function(child)
	if child.Name == "PlayerSession" and not PlayerSession then
		bindPlayerSession(child)
	end
end)

watchCharacter(player.Character)

local baseCtx = {
	player = player,
	playerGui = playerGui,
	uiRegistry = uiRegistry,
	uiStateService = UIStateService,
	settings = settings,
	setSettingRemote = SetSetting,
	isGameplayUIReady = isGameplayUIReady,
	waitForGameplayUIReady = waitForGameplayUIReady,
	setUIVisible = function(visible: boolean, fadeTime: number?, forceShow: boolean?)
		UIStateService.SetGameplayUIVisible(visible, fadeTime, forceShow)
	end,
	tweenElementByOrder = function(root: Instance, visible: boolean, fadeTime: number?)
		UIStateService.TweenElementByOrder(root, visible, fadeTime)
	end,
}

local handlersFolder = script.Parent:WaitForChild("uiHandlers")

local function initHandler(child: ModuleScript)
	local ok, module = pcall(require, child)
	if ok and typeof(module) == "table" and typeof(module.init) == "function" then
		module.init(baseCtx)
	elseif not ok then
		warn("[UIController] Failed to load UI handler", child.Name, module)
	end
end

for _, child in ipairs(handlersFolder:GetChildren()) do
	if child:IsA("ModuleScript") then
		local handler = child
		task.spawn(function()
			if not IMMEDIATE_HANDLERS[handler.Name] then
				waitForGameplayUIReady()
			end

			initHandler(handler)
		end)
	end
end
