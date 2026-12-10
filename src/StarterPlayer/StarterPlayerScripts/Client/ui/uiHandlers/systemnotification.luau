--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

--| Tables |--
local SystemNotification = {}

--| TweenInfo |--
local TWEEN_IN = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TWEEN_OUT = TweenInfo.new(0.22, Enum.EasingStyle.Sine, Enum.EasingDirection.In)

--| Variables |--
local root: GuiObject? = nil
local textLabel: TextLabel? = nil
local aspirer: ImageLabel? = nil
local aspirerShadow: ImageLabel? = nil
local currentMessage = ""
local hideToken = 0
local initialized = false
local resolvedSystemFrame: Frame? = nil

--| Local Functions |--
local function tween(instance: Instance?, info: TweenInfo, props: {[string]: any})
	if not instance then
		return
	end

	local ok, result = pcall(function()
		return TweenService:Create(instance, info, props)
	end)
	if ok then
		result:Play()
	end
end

local function ensureCorner(parent: GuiObject, radius: number): UICorner
	local existing = parent:FindFirstChild("SystemNotificationCorner")
	if existing and existing:IsA("UICorner") then
		return existing
	end

	local corner = Instance.new("UICorner")
	corner.Name = "SystemNotificationCorner"
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
	return corner
end

local function ensureStroke(parent: GuiObject, name: string, thickness: number, color: Color3, transparency: number): UIStroke
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("UIStroke") then
		return existing
	end

	local stroke = Instance.new("UIStroke")
	stroke.Name = name
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.Thickness = thickness
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.Parent = parent
	return stroke
end

local function ensurePadding(parent: GuiObject): UIPadding
	local existing = parent:FindFirstChild("SystemNotificationPadding")
	if existing and existing:IsA("UIPadding") then
		return existing
	end

	local padding = Instance.new("UIPadding")
	padding.Name = "SystemNotificationPadding"
	padding.PaddingLeft = UDim.new(0, 78)
	padding.PaddingRight = UDim.new(0, 28)
	padding.PaddingTop = UDim.new(0, 12)
	padding.PaddingBottom = UDim.new(0, 12)
	padding.Parent = parent
	return padding
end

local function ensureAccent(parent: GuiObject): Frame
	local existing = parent:FindFirstChild("SystemNotificationAccent")
	if existing and existing:IsA("Frame") then
		return existing
	end

	local accent = Instance.new("Frame")
	accent.Name = "SystemNotificationAccent"
	accent.AnchorPoint = Vector2.new(0.5, 1)
	accent.Position = UDim2.new(0.5, 0, 1, -7)
	accent.Size = UDim2.new(1, -44, 0, 1)
	accent.BackgroundColor3 = Color3.fromRGB(185, 179, 160)
	accent.BackgroundTransparency = 0.42
	accent.BorderSizePixel = 0
	accent.ZIndex = parent.ZIndex + 1
	accent.Parent = parent
	return accent
end

local function findTextLabel(container: GuiObject): TextLabel?
	if container:IsA("TextLabel") then
		return container
	end

	local direct = container:FindFirstChild("Text")
	if direct and direct:IsA("TextLabel") then
		return direct
	end

	local label = container:FindFirstChildWhichIsA("TextLabel", true)
	return label
end

local function setHiddenInstant()
	if root then
		root.Visible = false
		if root:IsA("Frame") or root:IsA("TextLabel") or root:IsA("TextButton") then
			root.BackgroundTransparency = 1
		end
	end
	if textLabel then
		textLabel.TextTransparency = 1
	end
	if aspirer then
		aspirer.ImageTransparency = 1
	end
	if aspirerShadow then
		aspirerShadow.ImageTransparency = 1
	end
end

local function applyStyle(container: GuiObject)
	root = container
	root.Visible = false
	root.ClipsDescendants = false
	root.BackgroundColor3 = Color3.fromRGB(16, 16, 15)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0

	ensureCorner(container, 3)
	ensureStroke(container, "SystemNotificationOuterStroke", 1, Color3.fromRGB(210, 204, 184), 0.35)
	ensureStroke(container, "SystemNotificationInnerStroke", 1, Color3.fromRGB(78, 76, 70), 0.18)
	ensurePadding(container)
	ensureAccent(container)

	local shadow = container:FindFirstChild("SystemNotificationPanelShadow")
	if not shadow then
		local panelShadow = Instance.new("Frame")
		panelShadow.Name = "SystemNotificationPanelShadow"
		panelShadow.AnchorPoint = Vector2.new(0.5, 0.5)
		panelShadow.Position = UDim2.new(0.5, 4, 0.5, 5)
		panelShadow.Size = UDim2.new(1, 8, 1, 10)
		panelShadow.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
		panelShadow.BackgroundTransparency = 0.76
		panelShadow.BorderSizePixel = 0
		panelShadow.ZIndex = math.max(0, container.ZIndex - 1)
		panelShadow.Parent = container
		ensureCorner(panelShadow, 3)
	end

	textLabel = findTextLabel(container)
	if textLabel then
		textLabel.BackgroundTransparency = 1
		textLabel.Font = Enum.Font.Garamond
		textLabel.TextColor3 = Color3.fromRGB(235, 232, 219)
		textLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
		textLabel.TextStrokeTransparency = 0.42
		textLabel.TextTransparency = 1
		textLabel.TextScaled = false
		textLabel.TextSize = 22
		textLabel.TextWrapped = true
		textLabel.TextXAlignment = Enum.TextXAlignment.Center
		textLabel.TextYAlignment = Enum.TextYAlignment.Center
		textLabel.ZIndex = container.ZIndex + 3
	end

	local foundAspirer = container:FindFirstChild("Aspirer", true)
	if foundAspirer and foundAspirer:IsA("ImageLabel") then
		aspirer = foundAspirer
		aspirer.BackgroundTransparency = 1
		aspirer.AnchorPoint = Vector2.new(0, 0.5)
		aspirer.Position = UDim2.new(0, 20, 0.5, 0)
		aspirer.Size = UDim2.fromOffset(42, 42)
		aspirer.ImageColor3 = Color3.fromRGB(235, 232, 220)
		aspirer.ImageTransparency = 1
		aspirer.ZIndex = container.ZIndex + 4
	end

	local foundShadow = container:FindFirstChild("AspirerShadow", true)
	if foundShadow and foundShadow:IsA("ImageLabel") then
		aspirerShadow = foundShadow
		aspirerShadow.BackgroundTransparency = 1
		aspirerShadow.AnchorPoint = Vector2.new(0, 0.5)
		aspirerShadow.Position = UDim2.new(0, 23, 0.5, 4)
		aspirerShadow.Size = UDim2.fromOffset(48, 48)
		aspirerShadow.ImageColor3 = Color3.fromRGB(0, 0, 0)
		aspirerShadow.ImageTransparency = 1
		aspirerShadow.ZIndex = container.ZIndex + 2
	end
end

local function findNotification(playerGui: PlayerGui): GuiObject?
	local frame = resolvedSystemFrame
	if not frame or not frame.Parent then
		local primaryUI = playerGui:FindFirstChild("PrimaryUI")
		if not primaryUI then
			return nil
		end

		local systemGui = primaryUI:FindFirstChild("System")
		if not systemGui then
			return nil
		end

		frame = systemGui:FindFirstChild("Frame")
	end
	if not frame then
		return nil
	end

	local notification = frame:FindFirstChild("SystemNotification")
	if notification and notification:IsA("GuiObject") then
		return notification
	end

	return nil
end

--| Module Functions |--
function SystemNotification.HideSystemNotification()
	hideToken += 1
	currentMessage = ""

	if not root then
		return
	end

	tween(root, TWEEN_OUT, {BackgroundTransparency = 1})
	tween(textLabel, TWEEN_OUT, {TextTransparency = 1, TextStrokeTransparency = 1})
	tween(aspirer, TWEEN_OUT, {ImageTransparency = 1})
	tween(aspirerShadow, TWEEN_OUT, {ImageTransparency = 1})

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("UIStroke") then
			tween(descendant, TWEEN_OUT, {Transparency = 1})
		elseif descendant.Name == "SystemNotificationAccent" and descendant:IsA("Frame") then
			tween(descendant, TWEEN_OUT, {BackgroundTransparency = 1})
		elseif descendant.Name == "SystemNotificationPanelShadow" and descendant:IsA("Frame") then
			tween(descendant, TWEEN_OUT, {BackgroundTransparency = 1})
		end
	end

	local token = hideToken
	task.delay(TWEEN_OUT.Time, function()
		if token == hideToken and root then
			root.Visible = false
		end
	end)
end

function SystemNotification.ShowSystemNotification(message: string, duration: number?)
	if message == "" then
		SystemNotification.HideSystemNotification()
		return
	end

	if not root or not textLabel then
		currentMessage = message
		return
	end

	if currentMessage == message and root.Visible then
		return
	end

	hideToken += 1
	local token = hideToken
	currentMessage = message

	root.Visible = true
	textLabel.Text = message

	tween(root, TWEEN_IN, {BackgroundTransparency = 0.18})
	tween(textLabel, TWEEN_IN, {TextTransparency = 0, TextStrokeTransparency = 0.42})
	tween(aspirer, TWEEN_IN, {ImageTransparency = 0.08})
	tween(aspirerShadow, TWEEN_IN, {ImageTransparency = 0.64})

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("UIStroke") then
			local target = if descendant.Name == "SystemNotificationOuterStroke" then 0.25 else 0.45
			tween(descendant, TWEEN_IN, {Transparency = target})
		elseif descendant.Name == "SystemNotificationAccent" and descendant:IsA("Frame") then
			tween(descendant, TWEEN_IN, {BackgroundTransparency = 0.42})
		elseif descendant.Name == "SystemNotificationPanelShadow" and descendant:IsA("Frame") then
			tween(descendant, TWEEN_IN, {BackgroundTransparency = 0.76})
		end
	end

	if duration and duration > 0 then
		task.delay(duration, function()
			if token == hideToken and currentMessage == message then
				SystemNotification.HideSystemNotification()
			end
		end)
	end
end

function SystemNotification.ShowServerRestartNotification(timeText: string)
	SystemNotification.ShowSystemNotification(("Server Restart | %s"):format(timeText), 10)
end

function SystemNotification.ShowServerShutdownNotification()
	SystemNotification.ShowSystemNotification("Server is shutting down", nil)
end

function SystemNotification.init(baseCtx: any)
	if initialized then
		return
	end
	initialized = true

	if baseCtx.uiRegistry and typeof(baseCtx.uiRegistry.FindSystemFrame) == "function" then
		resolvedSystemFrame = baseCtx.uiRegistry:FindSystemFrame(0)
	end

	local playerGui = baseCtx.playerGui :: PlayerGui
	local function setupContainer(): boolean
		local container = findNotification(playerGui)
		if not container then
			return false
		end

		applyStyle(container)
		if currentMessage ~= "" then
			local message = currentMessage
			currentMessage = ""
			SystemNotification.ShowSystemNotification(message, nil)
		else
			setHiddenInstant()
		end
		return true
	end

	if not setupContainer() then
		local connection: RBXScriptConnection?
		connection = playerGui.DescendantAdded:Connect(function(child)
			if child.Name == "SystemNotification" and setupContainer() and connection then
				connection:Disconnect()
			end
		end)
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	local remote = remotes and remotes:WaitForChild("SystemNotification", 10)
	if remote and remote:IsA("RemoteEvent") then
		remote.OnClientEvent:Connect(function(message: string?, duration: number?)
			if typeof(message) ~= "string" then
				SystemNotification.HideSystemNotification()
				return
			end
			SystemNotification.ShowSystemNotification(message, duration)
		end)
	end

	_G.ShowSystemNotification = SystemNotification.ShowSystemNotification
	_G.HideSystemNotification = SystemNotification.HideSystemNotification
end

return SystemNotification
