--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

--| Modules |--
local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

--| Tables |--
local GameNotifications = {}

--| Constants |--
local MAX_VISIBLE = 4
local SHOW_TIME = 3
local TWEEN_IN = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TWEEN_OUT = TweenInfo.new(0.22, Enum.EasingStyle.Sine, Enum.EasingDirection.In)

--| Variables |--
local rootFrame: Frame? = nil
local list: Frame? = nil
local templateButton: TextButton? = nil
local activeCards: {GuiObject} = {}
local playerGuiRef: PlayerGui? = nil
local pendingNotifications: {{title: string, body: string?}} = {}
local setupQueued = false
local resolvedSystemFrame: Frame? = nil
local setupConnections: {RBXScriptConnection} = {}

--| Local Functions |--
local function findSound(name: string): Sound?
	local sounds = ReplicatedStorage:FindFirstChild("Sounds")
	local sound = sounds and sounds:FindFirstChild(name, true)
	return if sound and sound:IsA("Sound") then sound else nil
end

local function playUISound(name: string)
	local sound = findSound(name)
	if sound and rootFrame then
		SoundManager:Play(sound, rootFrame, "UI")
	end
end

local function findSystemFrame(playerGui: PlayerGui): Frame?
	if resolvedSystemFrame and resolvedSystemFrame.Parent then
		return resolvedSystemFrame
	end

	local primaryUI = playerGui:FindFirstChild("PrimaryUI")
	if not primaryUI then
		return nil
	end

	local system = primaryUI:FindFirstChild("System")
	if not system then
		return nil
	end

	if system:IsA("Frame") then
		return system
	end

	local frame = system:FindFirstChild("Frame")
	if frame and frame:IsA("Frame") then
		return frame
	end

	return nil
end

local function makeRoot(playerGui: PlayerGui): boolean
	local systemFrame = findSystemFrame(playerGui)
	if not systemFrame then
		return false
	end

	local root = systemFrame:FindFirstChild("GameNotifications")
	if not root then
		return false
	end

	if not root:IsA("Frame") then
		warn("[GameNotifications] PrimaryUI.System.GameNotifications must be a Frame")
		return false
	end

	rootFrame = root
	rootFrame.BackgroundTransparency = 1
	rootFrame.ClipsDescendants = false
	rootFrame.ZIndex = math.max(rootFrame.ZIndex, systemFrame.ZIndex + 80)

	local templates = rootFrame:FindFirstChild("Templates")
	if not templates or not templates:IsA("Folder") then
		return false
	end

	local existingTemplate = templates:FindFirstChild("NotificationTemplate")
	if existingTemplate and existingTemplate:IsA("TextButton") then
		templateButton = existingTemplate
	else
		return false
	end

	templateButton.Visible = false
	templateButton.Parent = templates

	local existingStack = rootFrame:FindFirstChild("Stack")
	if existingStack and existingStack:IsA("Frame") then
		list = existingStack
		list.ClipsDescendants = false
		list.ZIndex = rootFrame.ZIndex + 1
		return true
	end

	return false
end

local function flushSetupConnections()
	for _, connection in ipairs(setupConnections) do
		connection:Disconnect()
	end
	table.clear(setupConnections)
end

local function trySetup(): boolean
	if not playerGuiRef or not makeRoot(playerGuiRef) then
		return false
	end

	setupQueued = false
	flushSetupConnections()
	local queued = pendingNotifications
	pendingNotifications = {}
	for _, data in ipairs(queued) do
		GameNotifications.Notify(data.title, data.body)
	end
	return true
end

local function queueSetup()
	if setupQueued or not playerGuiRef then
		return
	end

	setupQueued = true
	task.defer(trySetup)

	table.insert(setupConnections, playerGuiRef.ChildAdded:Connect(function(child)
		if child.Name == "PrimaryUI" then
			trySetup()
		end
	end))

	table.insert(setupConnections, playerGuiRef.DescendantAdded:Connect(function(child)
		if child.Name == "System" or child.Name == "GameNotifications" or child.Name == "NotificationTemplate" or child.Name == "Stack" then
			trySetup()
		end
	end))
end

local function layoutCards(exceptCard: GuiObject?)
	for index, card in ipairs(activeCards) do
		if card ~= exceptCard and card.Parent then
			local offset = (#activeCards - index) * 116
			TweenService:Create(card, TweenInfo.new(0.18, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
				Position = UDim2.new(1, 0, 1, -offset),
			}):Play()
		end
	end
end

local function dismiss(card: GuiObject)
	if card:GetAttribute("Dismissing") == true then
		return
	end
	card:SetAttribute("Dismissing", true)

	local target = UDim2.new(1, card.AbsoluteSize.X + 32, card.Position.Y.Scale, card.Position.Y.Offset)
	TweenService:Create(card, TWEEN_OUT, {Position = target, BackgroundTransparency = 1}):Play()

	for _, descendant in ipairs(card:GetDescendants()) do
		if descendant:IsA("TextLabel") then
			TweenService:Create(descendant, TWEEN_OUT, {TextTransparency = 1}):Play()
		elseif descendant:IsA("Frame") then
			TweenService:Create(descendant, TWEEN_OUT, {BackgroundTransparency = 1}):Play()
		elseif descendant:IsA("UIStroke") then
			TweenService:Create(descendant, TWEEN_OUT, {Transparency = 1}):Play()
		end
	end

	task.delay(TWEEN_OUT.Time, function()
		local index = table.find(activeCards, card)
		if index then
			table.remove(activeCards, index)
		end
		if card.Parent then
			card:Destroy()
		end
		layoutCards()
	end)
end

--| Module Functions |--
function GameNotifications.Notify(title: string, body: string?)
	if not list or not templateButton then
		table.insert(pendingNotifications, {
			title = title,
			body = body,
		})
		queueSetup()
		return
	end

	while #activeCards >= MAX_VISIBLE do
		dismiss(activeCards[1])
		task.wait()
	end

	local card = templateButton:Clone()
	card.Name = "Notification"
	card.Visible = true
	card.LayoutOrder = os.clock() * 1000
	card.ZIndex = (list and list.ZIndex or 1) + 1
	card.Parent = list

	for _, descendant in ipairs(card:GetDescendants()) do
		if descendant:IsA("GuiObject") then
			descendant.ZIndex = card.ZIndex + 1
		end
	end

	local titleLabel = card:FindFirstChild("Title")
	if titleLabel and titleLabel:IsA("TextLabel") then
		titleLabel.Text = title
	end

	local bodyLabel = card:FindFirstChild("Body")
	if bodyLabel and bodyLabel:IsA("TextLabel") then
		bodyLabel.Text = body or ""
	end

	local stroke = card:FindFirstChild("OuterStroke")

	card.MouseEnter:Connect(function()
		playUISound("Hover")
		TweenService:Create(card, TweenInfo.new(0.14), {BackgroundTransparency = 0.02}):Play()
		if stroke and stroke:IsA("UIStroke") then
			TweenService:Create(stroke, TweenInfo.new(0.14), {Transparency = 0}):Play()
		end
	end)

	card.MouseLeave:Connect(function()
		TweenService:Create(card, TweenInfo.new(0.14), {BackgroundTransparency = 0.08}):Play()
		if stroke and stroke:IsA("UIStroke") then
			TweenService:Create(stroke, TweenInfo.new(0.14), {Transparency = 0.16}):Play()
		end
	end)

	card.MouseButton1Click:Connect(function()
		playUISound("SelectIcon")
		dismiss(card)
	end)

	table.insert(activeCards, card)
	layoutCards(card)
	playUISound("SelectIcon")
	TweenService:Create(card, TWEEN_IN, {Position = UDim2.new(1, 0, 1, 0)}):Play()

	task.delay(SHOW_TIME, function()
		if card.Parent then
			dismiss(card)
		end
	end)
end

function GameNotifications.init(baseCtx: any)
	playerGuiRef = baseCtx.playerGui :: PlayerGui
	if baseCtx.uiRegistry and typeof(baseCtx.uiRegistry.FindSystemFrame) == "function" then
		resolvedSystemFrame = baseCtx.uiRegistry:FindSystemFrame(0)
	end
	if not makeRoot(playerGuiRef) then
		queueSetup()
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	local notifyRemote = remotes and remotes:WaitForChild("Notify", 10)
	if notifyRemote and notifyRemote:IsA("RemoteEvent") then
		notifyRemote.OnClientEvent:Connect(function(title: string, body: string?)
			GameNotifications.Notify(title, body)
		end)
	end

	local legacyRemote = remotes and remotes:FindFirstChild("GameNotification")
	if legacyRemote and legacyRemote:IsA("RemoteEvent") then
		legacyRemote.OnClientEvent:Connect(function(title: string, body: string?)
			GameNotifications.Notify(title, body)
		end)
	end

	_G.GameNotify = function(title: string, body: string?)
		GameNotifications.Notify(title, body)
	end
end

return GameNotifications
