--!strict
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local SettingsUI = {}

local SettingsCatalog: any = nil
local LeaderboardManager: any = nil
local SoundManager: any = nil
local FXManager: any = nil
local BaseMouseDeltaSensitivity = UserInputService.MouseDeltaSensitivity
local primaryUIWatcherBound = false

pcall(function()
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local metaData = shared and shared:FindFirstChild("metaData")
	local dataFolder = metaData and metaData:FindFirstChild("data")
	local catalogModule = dataFolder and dataFolder:FindFirstChild("settings")
	if catalogModule then
		local catalog = require(catalogModule :: ModuleScript)
		if typeof(catalog) == "table" and typeof(catalog.ValidateValue) == "function" then
			SettingsCatalog = catalog
		end
	end
end)

pcall(function()
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local fxFolder = shared and shared:FindFirstChild("fx")
	local fxModule = fxFolder and fxFolder:FindFirstChild("fxManager")
	if fxModule and fxModule:IsA("ModuleScript") then
		local manager = require(fxModule)
		if typeof(manager) == "table" then
			FXManager = manager
		end
	end
end)

pcall(function()
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local audioFolder = shared and (shared:FindFirstChild("audio") or shared:FindFirstChild("Audio"))
	local soundModule = (audioFolder and (audioFolder:FindFirstChild("sound") or audioFolder:FindFirstChild("SoundManager")))
		or (shared and (shared:FindFirstChild("sound") or shared:FindFirstChild("SoundManager")))
		or ReplicatedStorage:FindFirstChild("sound")
		or ReplicatedStorage:FindFirstChild("SoundManager")

	if soundModule and soundModule:IsA("ModuleScript") then
		local manager = require(soundModule)
		if typeof(manager) == "table" then
			SoundManager = manager
			if typeof(SoundManager.Init) == "function" then
				SoundManager:Init()
			end
		end
	end
end)

local function getLeaderboardManager()
	if LeaderboardManager then
		return LeaderboardManager
	end

	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return nil
	end

	local playerScripts = localPlayer:WaitForChild("PlayerScripts")
	local clientFolder = playerScripts:WaitForChild("Client")
	local uiFolder = clientFolder:WaitForChild("ui")
	local uiHandlers = uiFolder:WaitForChild("uiHandlers")
	local leaderboardModule = uiHandlers:WaitForChild("leaderboardui")

	LeaderboardManager = require(leaderboardModule)
	return LeaderboardManager
end

local function setNested(tbl: any, keyPath: {string}, value: any)
	local t = tbl
	for i = 1, #keyPath - 1 do
		local k = keyPath[i]
		t[k] = t[k] or {}
		t = t[k]
	end
	t[keyPath[#keyPath]] = value
end

local function getNested(tbl: any, keyPath: {string})
	local t = tbl
	for _, k in ipairs(keyPath) do
		if typeof(t) ~= "table" then
			return nil
		end
		t = t[k]
	end
	return t
end

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end

	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function getDefaultValue(def: any)
	if def.default ~= nil then
		return deepCopy(def.default)
	end

	if def.type == "Toggle" then
		if def.offValue ~= nil then
			return def.offValue
		end
		if typeof(def.labels) == "table" and def.labels.off ~= nil then
			return def.labels.off
		end
		return false
	elseif def.type == "Slider" then
		return def.min or 0
	elseif def.type == "Dropdown" then
		return typeof(def.options) == "table" and def.options[1] or ""
	elseif def.type == "TextBox" or def.type == "Keybind" then
		return ""
	end

	return nil
end

local function normalizeKeybind(value: any): string
	local raw = tostring(value or ""):gsub("%s+", "")
	local lowered = raw:lower()
	local aliases = {
		lmb = "MouseButton1",
		leftmouse = "MouseButton1",
		leftclick = "MouseButton1",
		rmb = "MouseButton2",
		rightmouse = "MouseButton2",
		rightclick = "MouseButton2",
		mmb = "MouseButton3",
		middlemouse = "MouseButton3",
		middleclick = "MouseButton3",
		mousemiddle = "MouseButton3",
		mouse3 = "MouseButton3",
		mouse4 = "MouseButton4",
		mouse5 = "MouseButton5",
		side1 = "MouseButton4",
		side2 = "MouseButton5",
		sidemouse1 = "MouseButton4",
		sidemouse2 = "MouseButton5",
	}
	if aliases[lowered] then
		return aliases[lowered]
	end
	if lowered:match("^mousebutton%d$") then
		return "MouseButton" .. lowered:sub(-1)
	end
	if #raw == 1 then
		return raw:upper()
	end
	return raw
end

local function inputToBindName(input: InputObject): string?
	if input.UserInputType == Enum.UserInputType.Keyboard then
		if input.KeyCode ~= Enum.KeyCode.Unknown then
			return input.KeyCode.Name
		end
		return nil
	end

	local inputName = input.UserInputType.Name
	if inputName:match("^MouseButton%d$") then
		return inputName
	end

	if input.KeyCode ~= Enum.KeyCode.Unknown then
		local keyName = input.KeyCode.Name
		if keyName:match("^MouseButton%d$") then
			return keyName
		end
	end

	return nil
end

local function getSoundsFolder(root: Instance?): Instance?
	if root then
		local folder = root:FindFirstChild("Sounds", true) or root:FindFirstChild("Sound", true)
		if folder then
			return folder
		end
	end

	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return ReplicatedStorage:FindFirstChild("Sounds")
		or ReplicatedStorage:FindFirstChild("Sound")
		or (assets and assets:FindFirstChild("Sounds"))
		or (assets and assets:FindFirstChild("Sound"))
end

local function getMenuSound(root: Instance?, soundName: string): Sound?
	local soundsFolder = getSoundsFolder(root)
	local sound = soundsFolder and soundsFolder:FindFirstChild(soundName)
	return sound and sound:IsA("Sound") and sound or nil
end

local function playMenuSound(root: Instance?, soundName: string)
	local sound = getMenuSound(root, soundName)
	if sound then
		if SoundManager and typeof(SoundManager.Play) == "function" then
			SoundManager:Play(sound, nil, "UI")
		else
			sound:Play()
		end
	end
end

local function coerceNumber(def: any, value: any): number
	local n = tonumber(value) or tonumber(def.default) or tonumber(def.min) or 0
	local min = tonumber(def.min)
	local max = tonumber(def.max)
	if min then n = math.max(min, n) end
	if max then n = math.min(max, n) end

	local step = tonumber(def.step)
	if step and step > 0 then
		n = math.floor((n / step) + 0.5) * step
	end

	local decimals = tonumber(def.decimals)
	if decimals and decimals >= 0 then
		local scale = 10 ^ decimals
		n = math.floor(n * scale + 0.5) / scale
	end

	return n
end

local function cacheOriginalTransparency(root: Instance)
	local cache = {}
	for _, obj in ipairs(root:GetDescendants()) do
		if obj:IsA("GuiObject") then
			local entry = {}
			if obj:IsA("Frame") or obj:IsA("TextButton") or obj:IsA("TextLabel") then
				entry.BackgroundTransparency = obj.BackgroundTransparency
			end
			if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
				entry.ImageTransparency = obj.ImageTransparency
			end
			if obj:IsA("TextLabel") or obj:IsA("TextButton") then
				entry.TextTransparency = obj.TextTransparency
			end
			if next(entry) then
				cache[obj] = entry
			end
		end
	end
	return cache
end

local function tweenTransparency(cache, alpha: number, info: TweenInfo)
	for obj, original in pairs(cache) do
		if obj.Parent then
			local props = {}
			if original.BackgroundTransparency ~= nil then
				props.BackgroundTransparency = 1 - (1 - original.BackgroundTransparency) * alpha
			end
			if original.ImageTransparency ~= nil then
				props.ImageTransparency = 1 - (1 - original.ImageTransparency) * alpha
			end
			if original.TextTransparency ~= nil then
				props.TextTransparency = 1 - (1 - original.TextTransparency) * alpha
			end
			if next(props) then
				TweenService:Create(obj, info, props):Play()
			end
		end
	end
end

local function orderedSections(schema: any, providedOrder: {string}?): {string}
	local order = {}
	local seen = {}

	if typeof(providedOrder) == "table" then
		for _, sectionName in ipairs(providedOrder) do
			if schema[sectionName] then
				table.insert(order, sectionName)
				seen[sectionName] = true
			end
		end
	end

	for sectionName, fields in pairs(schema) do
		if sectionName ~= "_order" and not seen[sectionName] and typeof(fields) == "table" then
			table.insert(order, sectionName)
		end
	end

	return order
end

local function orderedFields(fields: any): {{id: string, def: any}}
	local out = {}
	for id, def in pairs(fields) do
		if typeof(def) == "table" then
			table.insert(out, { id = id, def = def })
		end
	end

	table.sort(out, function(a, b)
		local ao = tonumber(a.def.order) or 9999
		local bo = tonumber(b.def.order) or 9999
		if ao == bo then
			return a.id < b.id
		end
		return ao < bo
	end)

	return out
end

local function findDescendantByLowerName(root: Instance, lowerName: string): Instance?
	for _, child in ipairs(root:GetDescendants()) do
		if string.lower(child.Name) == lowerName then
			return child
		end
	end
	return nil
end

local function waitForPrimaryUI(playerGui: PlayerGui, ctx: any)
	if playerGui:GetAttribute("SettingsUIWaitingForPrimaryUI") == true then
		return
	end

	playerGui:SetAttribute("SettingsUIWaitingForPrimaryUI", true)

	local function retry()
		local primaryUI = playerGui:FindFirstChild("PrimaryUI")
		if primaryUI then
			playerGui:SetAttribute("SettingsUIWaitingForPrimaryUI", false)
			task.defer(function()
				SettingsUI.init(ctx)
			end)
		end
	end

	playerGui.ChildAdded:Connect(function(child)
		if child.Name == "PrimaryUI" then
			retry()
		end
	end)

	task.spawn(function()
		while playerGui.Parent and playerGui:GetAttribute("SettingsUIWaitingForPrimaryUI") == true do
			retry()
			task.wait(1)
		end
	end)
end

local function waitForSettingsButton(systemGui: Instance, ctx: any)
	if systemGui:GetAttribute("SettingsUIWaitingForButton") == true then
		return
	end

	systemGui:SetAttribute("SettingsUIWaitingForButton", true)

	local function retry()
		local settingsButton = systemGui:FindFirstChild("SettingsButton", true) or findDescendantByLowerName(systemGui, "settingsbutton")
		if settingsButton and settingsButton:IsA("GuiButton") then
			systemGui:SetAttribute("SettingsUIWaitingForButton", false)
			task.defer(function()
				SettingsUI.init(ctx)
			end)
		end
	end

	systemGui.DescendantAdded:Connect(function(child)
		if child:IsA("GuiButton") and string.lower(child.Name) == "settingsbutton" then
			retry()
		end
	end)

	task.spawn(function()
		while systemGui.Parent and systemGui:GetAttribute("SettingsUIWaitingForButton") == true do
			retry()
			task.wait(1)
		end
	end)
end

local function getOrCreateGuiFrame(parent: Instance, name: string): Frame
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Frame") then
		return existing
	end

	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function resolveSettingsRoot(systemGui: Instance): GuiObject
	local direct = systemGui:FindFirstChild("Settings")
	if direct and direct:IsA("GuiObject") then
		return direct
	end

	local nested = systemGui:FindFirstChild("Settings", true)
	if nested and nested:IsA("GuiObject") then
		return nested
	end

	return getOrCreateGuiFrame(systemGui, "Settings")
end

local function resolveSettingsPanel(settingsRoot: GuiObject): Frame
	local namedPanel = settingsRoot:FindFirstChild("SettingsFrame")
		or settingsRoot:FindFirstChild("Panel")
		or settingsRoot:FindFirstChild("Container")
		or settingsRoot:FindFirstChild("Main")
		or settingsRoot:FindFirstChild("Frame")
	if namedPanel and namedPanel:IsA("Frame") then
		return namedPanel
	end

	if settingsRoot:IsA("Frame") then
		return settingsRoot
	end

	for _, child in ipairs(settingsRoot:GetChildren()) do
		if child:IsA("Frame") then
			return child
		end
	end

	return getOrCreateGuiFrame(settingsRoot, "SettingsFrame")
end

function SettingsUI.init(ctx)
	local playerGui = ctx.playerGui

	-- ctx.settings comes from a single GetSettings:InvokeServer() call made once when the
	-- UI controller script starts. The server now waits for player data to finish loading
	-- before responding, but if that still times out (or the request otherwise fails),
	-- ctx.settings is nil -- bail out instead of crashing this handler.
	if typeof(ctx.settings) ~= "table" then
		warn("[SettingsUI] ctx.settings missing; settings panel will not be built this session")
		return
	end

	local settings = ctx.settings.Settings :: any
	local setSettingRemote: RemoteEvent = ctx.setSettingRemote
	local schema = ctx.settings.SettingsSchema :: any
	local sectionOrder = ctx.settings.SettingsOrder :: {string}?

	if not primaryUIWatcherBound then
		primaryUIWatcherBound = true
		playerGui.ChildAdded:Connect(function(child)
			if child.Name == "PrimaryUI" then
				task.defer(function()
					SettingsUI.init(ctx)
				end)
			end
		end)
	end

	if not schema and SettingsCatalog then
		schema = SettingsCatalog.GetClientSchema()
		sectionOrder = SettingsCatalog.SettingsOrder
	end

	if not schema then
		warn("[SettingsUI] No SettingsSchema found in ctx.settings; nothing to build")
		return
	end

	for sectionName, fields in pairs(schema) do
		if sectionName == "_order" then
			continue
		end
		settings[sectionName] = settings[sectionName] or {}
		for id, def in pairs(fields) do
			if typeof(def) == "table" then
				local path = def.path or { sectionName, id }
				if getNested(settings, path) == nil then
					local defaultValue = getDefaultValue(def)
					if defaultValue ~= nil then
						setNested(settings, path, defaultValue)
					end
				end
			end
		end
	end

	local primaryUI = if ctx.uiRegistry and typeof(ctx.uiRegistry.FindPrimaryUI) == "function"
		then ctx.uiRegistry:FindPrimaryUI(1)
		else playerGui:FindFirstChild("PrimaryUI")
	if not primaryUI then
		waitForPrimaryUI(playerGui, ctx)
		return
	end
	if primaryUI:GetAttribute("SettingsUIBound") == true then
		return
	end

	local systemGui = if ctx.uiRegistry and typeof(ctx.uiRegistry.FindSystem) == "function"
		then ctx.uiRegistry:FindSystem(10)
		else primaryUI:FindFirstChild("System") or primaryUI:WaitForChild("System", 10)
	if not systemGui then
		local systemFrame = Instance.new("Frame")
		systemFrame.Name = "System"
		systemFrame.Size = UDim2.fromScale(1, 1)
		systemFrame.BackgroundTransparency = 1
		systemFrame.BorderSizePixel = 0
		systemFrame.Parent = primaryUI
		systemGui = systemFrame
	end

	local settingsRoot = resolveSettingsRoot(systemGui)
	local settingsFrame = resolveSettingsPanel(settingsRoot)

	local settingsButton = (systemGui:FindFirstChild("SettingsButton", true) or findDescendantByLowerName(systemGui, "settingsbutton")) :: GuiButton?
	if not settingsButton or not settingsButton:IsA("GuiButton") then
		waitForSettingsButton(systemGui, ctx)
		warn("[SettingsUI] SettingsButton is not loaded yet; settings binding will retry when it appears.")
		return
	end
	primaryUI:SetAttribute("SettingsUIBound", true)

	local inputHandler: any = nil
	local inputHandlerChecked = false
	local applyInterfaceSettings: () -> () = function() end

	local function applyCameraSettings()
		local cameraSettings = if typeof(settings.Camera) == "table" then settings.Camera else {}
		local sensitivity = tonumber(cameraSettings.Sensitivity) or 1
		UserInputService.MouseDeltaSensitivity = BaseMouseDeltaSensitivity * math.clamp(sensitivity, 0.2, 3)
	end

	for _, child in ipairs(settingsFrame:GetChildren()) do
		if child.Name ~= "Templates" then
			child:Destroy()
		end
	end

	settingsFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	settingsFrame.Position = UDim2.fromScale(0.5, 0.5)
	settingsFrame.Size = UDim2.fromScale(0.84, 0.78)
	settingsFrame.BackgroundColor3 = Color3.fromRGB(21, 22, 23)
	settingsFrame.BackgroundTransparency = 0.24
	settingsFrame.BorderSizePixel = 0
	settingsFrame.ClipsDescendants = true

	local uiScale = Instance.new("UIScale")
	uiScale.Name = "ResponsiveScale"
	uiScale.Parent = settingsFrame

	local shownPos = settingsFrame.Position
	local hiddenPos = UDim2.new(-0.55, 0, shownPos.Y.Scale, shownPos.Y.Offset)
	local isVisible = false
	local viewportConnection: RBXScriptConnection? = nil

	local function getViewportSize(): Vector2
		local camera = Workspace.CurrentCamera
		if camera then
			return camera.ViewportSize
		end
		return Vector2.new(1600, 900)
	end

	local function updateResponsiveLayout()
		local viewport = getViewportSize()
		local widthScale = viewport.X / 1600
		local heightScale = viewport.Y / 900
		local scale = math.clamp(math.min(widthScale, heightScale), 0.72, 1.08)

		uiScale.Scale = scale
		settingsFrame.Size = if viewport.X < 1100 or viewport.Y < 720
			then UDim2.fromScale(0.94, 0.86)
			else UDim2.fromScale(0.84, 0.78)

		shownPos = UDim2.fromScale(0.5, 0.5)
		hiddenPos = UDim2.new(-0.55, 0, shownPos.Y.Scale, shownPos.Y.Offset)
		settingsFrame.Position = if isVisible then shownPos else hiddenPos
	end

	updateResponsiveLayout()

	if Workspace.CurrentCamera then
		viewportConnection = Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveLayout)
	end

	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if viewportConnection then
			viewportConnection:Disconnect()
			viewportConnection = nil
		end
		if Workspace.CurrentCamera then
			viewportConnection = Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveLayout)
		end
		updateResponsiveLayout()
	end)

	local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number?)
		local stroke = Instance.new("UIStroke")
		stroke.Color = color
		stroke.Thickness = thickness
		stroke.Transparency = transparency or 0
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = parent
		return stroke
	end

	local function addCorner(parent: Instance, radius: number)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, radius)
		corner.Parent = parent
		return corner
	end

	local function createFrame(name: string, parent: Instance, size: UDim2, position: UDim2, color: Color3, transparency: number?): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.Size = size
		frame.Position = position
		frame.BackgroundColor3 = color
		frame.BackgroundTransparency = transparency or 0
		frame.BorderSizePixel = 0
		frame.Parent = parent
		return frame
	end

	local function createLabel(name: string, parent: Instance, text: string, size: UDim2, position: UDim2, textSize: number, color: Color3, align: Enum.TextXAlignment?): TextLabel
		local label = Instance.new("TextLabel")
		label.Name = name
		label.Size = size
		label.Position = position
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.Text = text
		label.TextColor3 = color
		label.TextSize = textSize
		label.TextXAlignment = align or Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Center
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.Parent = parent
		return label
	end

	local function playSettingsSound(soundName: string)
		playMenuSound(primaryUI, soundName)
	end

	local function bindControlSounds(gui: GuiObject, clickSound: string?)
		gui.MouseEnter:Connect(function()
			playSettingsSound("Hover")
		end)

		if gui:IsA("GuiButton") then
			gui.Activated:Connect(function()
				playSettingsSound(clickSound or "SelectIcon")
			end)
		elseif gui:IsA("TextBox") then
			gui.Focused:Connect(function()
				playSettingsSound(clickSound or "SelectIcon")
			end)
		end
	end

	local theme = {
		panel = Color3.fromRGB(24, 25, 26),
		panelDeep = Color3.fromRGB(13, 14, 15),
		row = Color3.fromRGB(32, 33, 34),
		rowAlt = Color3.fromRGB(40, 41, 42),
		stroke = Color3.fromRGB(132, 134, 136),
		strokeSoft = Color3.fromRGB(84, 87, 90),
		text = Color3.fromRGB(236, 237, 236),
		mutedText = Color3.fromRGB(178, 181, 181),
		accent = Color3.fromRGB(213, 216, 214),
		warm = Color3.fromRGB(212, 198, 159),
		track = Color3.fromRGB(46, 48, 49),
		on = Color3.fromRGB(48, 48, 46),
		off = Color3.fromRGB(22, 23, 24),
		danger = Color3.fromRGB(226, 103, 91),
		dangerBg = Color3.fromRGB(55, 24, 21),
	}

	local function createButton(name: string, parent: Instance, text: string, size: UDim2, position: UDim2): TextButton
		local button = Instance.new("TextButton")
		button.Name = name
		button.Size = size
		button.Position = position
		button.BackgroundColor3 = theme.row
		button.BackgroundTransparency = 0.18
		button.BorderSizePixel = 0
		button.Font = Enum.Font.GothamBold
		button.Text = text
		button.TextColor3 = theme.text
		button.TextSize = 14
		button.AutoButtonColor = false
		button.Parent = parent
		addCorner(button, 6)
		addStroke(button, theme.stroke, 1, 0.25)
		bindControlSounds(button, "SelectIcon")
		return button
	end

	local accent = theme.accent
	local warm = theme.warm
	local textColor = theme.text

	local templates = settingsFrame:FindFirstChild("Templates") :: Folder?
	if not templates then
		templates = Instance.new("Folder")
		templates.Name = "Templates"
		templates.Parent = settingsFrame
	end

	for _, child in ipairs(templates:GetChildren()) do
		child:Destroy()
	end

	local function setTemplate(gui: GuiObject)
		gui.Visible = false
		gui:SetAttribute("IsTemplate", true)
		return gui
	end

	local function createTemplateButton(name: string, parent: Instance, text: string, size: UDim2, position: UDim2): TextButton
		local button = Instance.new("TextButton")
		button.Name = name
		button.Size = size
		button.Position = position
		button.BackgroundColor3 = theme.row
		button.BackgroundTransparency = 0.18
		button.BorderSizePixel = 0
		button.Font = Enum.Font.GothamBold
		button.Text = text
		button.TextColor3 = theme.text
		button.TextSize = 14
		button.AutoButtonColor = false
		button.Parent = parent
		addCorner(button, 6)
		addStroke(button, theme.stroke, 1, 0.25)
		return button
	end

	local function buildGuiTemplates()
		local rowTemplate = setTemplate(createFrame("RowTemplate", templates, UDim2.new(1, -10, 0, 39), UDim2.fromOffset(3, 0), theme.row, 0.22))
		rowTemplate.LayoutOrder = 10
		addCorner(rowTemplate, 6)
		addStroke(rowTemplate, theme.strokeSoft, 1, 0.22)
		createLabel("Label", rowTemplate, "SETTING NAME", UDim2.new(0.52, -24, 1, 0), UDim2.fromOffset(12, 0), 14, textColor)
		createTemplateButton("Value", rowTemplate, "VALUE", UDim2.new(0.48, -22, 0, 28), UDim2.new(0.52, 0, 0.5, -14))

		local headerTemplate = setTemplate(createFrame("HeaderTemplate", templates, UDim2.new(1, -10, 0, 28), UDim2.fromOffset(3, 0), Color3.fromRGB(0, 0, 0), 1))
		headerTemplate.LayoutOrder = 20
		createLabel("Text", headerTemplate, "SECTION", UDim2.new(1, -12, 1, 0), UDim2.fromOffset(6, 0), 13, warm)

		local sliderTemplate = setTemplate(createFrame("SliderTemplate", templates, UDim2.new(1, -10, 0, 39), UDim2.fromOffset(3, 0), theme.row, 0.22))
		sliderTemplate.LayoutOrder = 30
		addCorner(sliderTemplate, 6)
		addStroke(sliderTemplate, theme.strokeSoft, 1, 0.22)
		createLabel("Label", sliderTemplate, "SLIDER", UDim2.new(0.52, -24, 1, 0), UDim2.fromOffset(12, 0), 14, textColor)
		createTemplateButton("Minus", sliderTemplate, "<", UDim2.fromOffset(28, 26), UDim2.new(0.52, 0, 0.5, -13))
		local bar = createFrame("Bar", sliderTemplate, UDim2.new(0.48, -154, 0, 10), UDim2.new(0.52, 38, 0.5, -5), theme.track, 0.05)
		addCorner(bar, 5)
		addStroke(bar, theme.stroke, 1, 0.15)
		local fill = createFrame("Fill", bar, UDim2.fromScale(0.5, 1), UDim2.fromScale(0, 0), accent, 0.08)
		addCorner(fill, 5)
		createTemplateButton("Plus", sliderTemplate, ">", UDim2.fromOffset(28, 26), UDim2.new(1, -104, 0.5, -13))
		createLabel("Value", sliderTemplate, "50", UDim2.fromOffset(44, 39), UDim2.new(1, -56, 0, 0), 14, warm, Enum.TextXAlignment.Right)

		local optionTemplate = setTemplate(rowTemplate:Clone() :: Frame)
		optionTemplate.Name = "OptionTemplate"
		optionTemplate.LayoutOrder = 40
		optionTemplate.Parent = templates
		local optionValue = optionTemplate:FindFirstChild("Value")
		if optionValue and optionValue:IsA("TextButton") then
			optionValue.Size = UDim2.new(0.48, -98, 0, 28)
			optionValue.Position = UDim2.new(0.52, 38, 0.5, -14)
		end
		createTemplateButton("Prev", optionTemplate, "<", UDim2.fromOffset(28, 26), UDim2.new(0.52, 0, 0.5, -13))
		createTemplateButton("Next", optionTemplate, ">", UDim2.fromOffset(28, 26), UDim2.new(1, -50, 0.5, -13))

		local popoverTemplate = setTemplate(createFrame("KeybindPopoverTemplate", templates, UDim2.fromOffset(212, 90), UDim2.fromOffset(0, 0), theme.panel, 0.08))
		popoverTemplate.LayoutOrder = 50
		addCorner(popoverTemplate, 6)
		addStroke(popoverTemplate, theme.stroke, 1, 0.18)
		createTemplateButton("Rebind", popoverTemplate, "REBIND", UDim2.new(1, -16, 0, 32), UDim2.fromOffset(8, 8))
		createTemplateButton("Unbind", popoverTemplate, "UNBIND", UDim2.new(1, -16, 0, 32), UDim2.fromOffset(8, 48))

		local promptTemplate = setTemplate(createFrame("BindPromptTemplate", templates, UDim2.fromOffset(390, 150), UDim2.fromScale(0.5, 0.5), theme.panel, 0.04))
		promptTemplate.LayoutOrder = 60
		promptTemplate.AnchorPoint = Vector2.new(0.5, 0.5)
		addCorner(promptTemplate, 8)
		addStroke(promptTemplate, theme.accent, 2, 0.12)
		createLabel("Prompt", promptTemplate, "PRESS KEY OR MOUSE BUTTON", UDim2.new(1, -36, 0, 42), UDim2.fromOffset(18, 30), 18, theme.text, Enum.TextXAlignment.Center)
		createLabel("Hint", promptTemplate, "ESC TO CANCEL", UDim2.new(1, -36, 0, 28), UDim2.fromOffset(18, 82), 12, warm, Enum.TextXAlignment.Center)
	end

	buildGuiTemplates()

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(45, 47, 49)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(21, 22, 23)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(10, 11, 12)),
	})
	gradient.Rotation = 15
	gradient.Parent = settingsFrame
	addStroke(settingsFrame, theme.stroke, 2, 0.18)
	addCorner(settingsFrame, 8)

	local topBar = createFrame("TopBar", settingsFrame, UDim2.new(1, -32, 0, 84), UDim2.fromOffset(16, 12), theme.panelDeep, 0.24)
	addCorner(topBar, 6)
	addStroke(topBar, theme.strokeSoft, 1, 0.28)

	createLabel("Title", topBar, "SETTINGS", UDim2.new(0, 260, 0, 34), UDim2.fromOffset(22, 7), 24, textColor)

	local tabBar = createFrame("Tabs", topBar, UDim2.new(1, -44, 0, 30), UDim2.fromOffset(22, 47), theme.panelDeep, 0.55)
	tabBar.BorderSizePixel = 0
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Padding = UDim.new(0, 8)
	tabLayout.Parent = tabBar

	local content = createFrame("Content", settingsFrame, UDim2.new(1, -68, 1, -178), UDim2.fromOffset(34, 112), theme.panel, 0.34)
	addCorner(content, 7)
	addStroke(content, theme.strokeSoft, 1, 0.26)

	local pageTitle = createLabel("PageTitle", content, "", UDim2.new(1, -32, 0, 42), UDim2.fromOffset(18, 10), 24, textColor)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Rows"
	scroll.Size = UDim2.new(1, -28, 1, -66)
	scroll.Position = UDim2.fromOffset(14, 56)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 5
	scroll.ScrollBarImageColor3 = accent
	scroll.Parent = content

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Padding = UDim.new(0, 8)
	rowLayout.Parent = scroll

	local footer = createFrame("Footer", settingsFrame, UDim2.new(1, -68, 0, 28), UDim2.new(0, 34, 1, -44), theme.panelDeep, 0.38)
	addCorner(footer, 6)
	addStroke(footer, theme.strokeSoft, 1, 0.34)
	createLabel("FooterHelp", footer, "CLICK VALUES TO CHANGE  |  SLIDERS USE < AND >  |  CLICK THE SETTINGS ICON TO CLOSE", UDim2.new(1, -28, 1, 0), UDim2.fromOffset(14, 0), 11, theme.mutedText, Enum.TextXAlignment.Center)

	local function getInputHandler()
		if inputHandlerChecked then
			return inputHandler
		end
		inputHandlerChecked = true

		local playerScripts = ctx.player and ctx.player:FindFirstChild("PlayerScripts")
		local clientFolder = playerScripts and playerScripts:FindFirstChild("Client")
		local inputFolder = clientFolder and clientFolder:FindFirstChild("input")
		local inputModule = inputFolder and inputFolder:FindFirstChild("inputs")
		if inputModule and inputModule:IsA("ModuleScript") then
			local ok, module = pcall(require, inputModule)
			if ok and typeof(module) == "table" then
				inputHandler = module
			end
		end

		return inputHandler
	end

	local function applyLiveSettings(path: {string})
		if path[1] == "Camera" then
			applyCameraSettings()
			return
		end

		if path[1] == "Interface" then
			applyInterfaceSettings()
			return
		end

		if path[1] == "Audio" then
			if SoundManager and typeof(SoundManager.ApplySettings) == "function" then
				SoundManager:ApplySettings(settings)
			end
			return
		end

		if path[1] == "VideoFX" then
			if FXManager and typeof(FXManager.ApplySettings) == "function" then
				FXManager:ApplySettings(settings)
			end
			return
		end

		if path[1] == "Keybinds" or path[1] == "Gameplay" then
			local handler = getInputHandler()
			if handler and typeof(handler.ApplySettings) == "function" then
				handler:ApplySettings(settings)
			end
		end
	end

	if SoundManager and typeof(SoundManager.ApplySettings) == "function" then
		SoundManager:ApplySettings(settings)
	end
	if FXManager and typeof(FXManager.ApplySettings) == "function" then
		FXManager:ApplySettings(settings)
	end
	applyCameraSettings()

	local function updateSetting(path: {string}, value: any)
		if SettingsCatalog then
			local ok, normalized = SettingsCatalog.ValidateValue(path, value)
			if not ok then
				warn("[SettingsUI] Rejected invalid setting value", table.concat(path, "."), tostring(value))
				return
			end
			value = normalized
		end

		setNested(settings, path, value)
		setSettingRemote:FireServer(path, value)
		applyLiveSettings(path)

		if path[1] == "Leaderboard" then
			local manager = getLeaderboardManager()
			if manager and manager.rebuild then
				manager.rebuild(settings)
			end
		end
	end

	local tabConfigs = {
		{ Id = "VideoFX", Label = "VISUALS", Sections = { "VideoFX", "Performance" } },
		{ Id = "Gameplay", Label = "GAMEPLAY", Sections = { "Gameplay" } },
		{ Id = "Keybinds", Label = "CONTROLS", Sections = { "Keybinds" } },
		{ Id = "Interface", Label = "GAME", Sections = { "Interface", "Combat", "Leaderboard" } },
		{ Id = "Camera", Label = "VIDEO", Sections = { "Camera" } },
		{ Id = "Audio", Label = "AUDIO", Sections = { "Audio" } },
	}
	local tabButtons: {[string]: TextButton} = {}
	local activeTabId = "Audio"
	local controlStart = 0.52
	local arrowSize = UDim2.fromOffset(28, 26)
	local arrowWidth = 28
	local controlGap = 10
	local controlRightInset = 22
	local controlInset = 0
	local sliderNumberWidth = 44
	local sliderNumberRight = 12
	local controlRightEdge = -(controlRightInset + arrowWidth)
	local sliderPlusOffset = -(sliderNumberRight + sliderNumberWidth + controlGap + arrowWidth)
	local keybindControls: {[string]: {button: TextButton, path: {string}}} = {}
	local keybindConflicts: {[string]: boolean} = {}

	local function hasStanceSwapPermission(): boolean
		local localPlayer = Players.LocalPlayer
		local playerScripts = localPlayer and localPlayer:FindFirstChild("PlayerScripts")
		local clientFolder = playerScripts and playerScripts:FindFirstChild("Client")
		local inputFolder = clientFolder and clientFolder:FindFirstChild("input")
		local inputModule = inputFolder and inputFolder:FindFirstChild("inputs")
		if not inputModule then
			return false
		end

		local ok, inputHandler = pcall(require, inputModule)
		return ok and typeof(inputHandler) == "table"
			and typeof(inputHandler.HasStanceSwapPermission) == "function"
			and inputHandler:HasStanceSwapPermission() == true
	end

	local function shouldShowSetting(id: string, def: any): boolean
		if def.requiresStanceSwap then
			return hasStanceSwapPermission()
		end
		return true
	end

	local function formatSliderValue(def: any, value: number): string
		local max = tonumber(def.max)
		local decimals = tonumber(def.decimals)
		if max and max <= 1 then
			return tostring(math.round(value * 100))
		end
		if decimals and decimals > 0 then
			return string.format("%." .. tostring(decimals) .. "f", value)
		end
		return tostring(math.round(value))
	end

	local function makeRow(id: string, labelText: string, order: number): Frame
		local row = createFrame(id, scroll, UDim2.new(1, -10, 0, 39), UDim2.fromOffset(3, 0), theme.row, 0.22)
		row.LayoutOrder = order
		addCorner(row, 6)
		addStroke(row, theme.strokeSoft, 1, 0.22)
		createLabel("Label", row, string.upper(labelText), UDim2.new(controlStart, -24, 1, 0), UDim2.fromOffset(12, 0), 14, textColor)
		return row
	end

	local function rebuildKeybindConflicts()
		table.clear(keybindConflicts)

		local byBind: {[string]: {string}} = {}
		local fields = schema.Keybinds
		if typeof(fields) == "table" then
			for id, def in pairs(fields) do
				if typeof(def) == "table" and def.type == "Keybind" then
					local bindValue = normalizeKeybind(getNested(settings, def.path or { "Keybinds", id }) or "")
					if bindValue ~= "" then
						byBind[bindValue] = byBind[bindValue] or {}
						table.insert(byBind[bindValue], id)
					end
				end
			end
		end

		for _, ids in pairs(byBind) do
			if #ids > 1 then
				for _, id in ipairs(ids) do
					keybindConflicts[id] = true
				end
			end
		end

		for id, control in pairs(keybindControls) do
			local value = normalizeKeybind(getNested(settings, control.path) or "")
			if value == "" then
				control.button.TextColor3 = warm
				control.button.BackgroundColor3 = theme.row
			elseif keybindConflicts[id] then
				control.button.TextColor3 = theme.danger
				control.button.BackgroundColor3 = theme.dangerBg
			else
				control.button.TextColor3 = theme.text
				control.button.BackgroundColor3 = theme.row
			end
		end
	end

	local function createHeaderRow(sectionName: string, order: number)
		local row = createFrame(sectionName .. "Header", scroll, UDim2.new(1, -10, 0, 28), UDim2.fromOffset(3, 0), Color3.fromRGB(0, 0, 0), 1)
		row.LayoutOrder = order
		createLabel("Text", row, string.upper(sectionName), UDim2.new(1, -12, 1, 0), UDim2.fromOffset(6, 0), 13, warm)
	end

	local function createSliderRow(id: string, def: any, order: number, sectionName: string)
		local path = def.path or { sectionName, id }
		local row = makeRow(id, def.label or id, order)
		local min = tonumber(def.min) or 0
		local max = tonumber(def.max) or 100
		local step = tonumber(def.step) or math.max((max - min) / 10, 1)
		local current = coerceNumber(def, getNested(settings, path))

		local minus = createButton("Minus", row, "<", arrowSize, UDim2.new(controlStart, 0, 0.5, -13))
		local bar = createFrame(
			"Bar",
			row,
			UDim2.new(1 - controlStart, sliderPlusOffset - controlGap - (arrowWidth + controlGap), 0, 10),
			UDim2.new(controlStart, arrowWidth + controlGap, 0.5, -5),
			theme.track,
			0.05
		)
		addCorner(bar, 5)
		addStroke(bar, theme.stroke, 1, 0.15)
		local fill = createFrame("Fill", bar, UDim2.fromScale(0, 1), UDim2.fromScale(0, 0), accent, 0.08)
		addCorner(fill, 5)
		local plus = createButton("Plus", row, ">", arrowSize, UDim2.new(1, sliderPlusOffset, 0.5, -13))
		local valueLabel = createLabel("Value", row, "", UDim2.fromOffset(sliderNumberWidth, 39), UDim2.new(1, -sliderNumberWidth - sliderNumberRight, 0, 0), 14, warm, Enum.TextXAlignment.Right)

		local hitbox = Instance.new("TextButton")
		hitbox.Name = "Hitbox"
		hitbox.Size = UDim2.fromScale(1, 1)
		hitbox.Position = UDim2.fromScale(0, 0)
		hitbox.BackgroundTransparency = 1
		hitbox.BorderSizePixel = 0
		hitbox.Text = ""
		hitbox.AutoButtonColor = false
		hitbox.ZIndex = bar.ZIndex + 2
		hitbox.Parent = bar
		bindControlSounds(hitbox, "SelectIcon")

		local function refresh()
			local alpha = if max == min then 1 else math.clamp((current - min) / (max - min), 0, 1)
			fill.Size = UDim2.fromScale(alpha, 1)
			valueLabel.Text = formatSliderValue(def, current)
		end

		local function setFromScreenX(screenX: number)
			local barWidth = math.max(bar.AbsoluteSize.X, 1)
			local alpha = math.clamp((screenX - bar.AbsolutePosition.X) / barWidth, 0, 1)
			local nextValue = coerceNumber(def, min + (max - min) * alpha)
			if nextValue == current then
				return
			end
			current = nextValue
			updateSetting(path, current)
			refresh()
		end

		local function adjust(direction: number)
			current = coerceNumber(def, current + step * direction)
			updateSetting(path, current)
			refresh()
		end

		local dragging = false

		hitbox.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				setFromScreenX(input.Position.X)
			end
		end)

		local inputChangedConnection = UserInputService.InputChanged:Connect(function(input)
			if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				setFromScreenX(input.Position.X)
			end
		end)

		local inputEndedConnection = UserInputService.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = false
			end
		end)

		hitbox.Destroying:Connect(function()
			dragging = false
			inputChangedConnection:Disconnect()
			inputEndedConnection:Disconnect()
		end)

		minus.MouseButton1Click:Connect(function() adjust(-1) end)
		plus.MouseButton1Click:Connect(function() adjust(1) end)
		refresh()
	end

	local function createToggleRow(id: string, def: any, order: number, sectionName: string)
		local path = def.path or { sectionName, id }
		local row = makeRow(id, def.label or id, order)
		local labels = def.labels or { on = "ON", off = "OFF" }
		local onValue = if def.onValue ~= nil then def.onValue elseif def.labels then labels.on else true
		local offValue = if def.offValue ~= nil then def.offValue elseif def.labels then labels.off else false
		local current = getNested(settings, path)
		local isOn = current == onValue or current == true
		local button = createButton("Value", row, "", UDim2.new(1 - controlStart, -controlRightInset, 0, 28), UDim2.new(controlStart, controlInset, 0.5, -14))

		local function refresh()
			button.Text = string.upper(tostring(isOn and labels.on or labels.off))
			button.TextColor3 = if isOn then warm else theme.mutedText
			button.BackgroundColor3 = if isOn then theme.on else theme.off
		end

		button.MouseButton1Click:Connect(function()
			isOn = not isOn
			updateSetting(path, isOn and onValue or offValue)
			refresh()
		end)
		refresh()
	end

	local function createDropdownRow(id: string, def: any, order: number, sectionName: string)
		local path = def.path or { sectionName, id }
		local row = makeRow(id, def.label or id, order)
		local options = if typeof(def.options) == "table" then def.options else {}
		local current = getNested(settings, path)
		local selectedIndex = table.find(options, current) or table.find(options, def.default) or 1
		local prev = createButton("Prev", row, "<", arrowSize, UDim2.new(controlStart, 0, 0.5, -13))
		local value = createButton("Value", row, "", UDim2.new(1 - controlStart, -(arrowWidth + controlGap + arrowWidth + controlGap + controlRightInset), 0, 28), UDim2.new(controlStart, arrowWidth + controlGap, 0.5, -14))
		local next = createButton("Next", row, ">", arrowSize, UDim2.new(1, controlRightEdge, 0.5, -13))

		local function selectOffset(offset: number)
			if #options == 0 then
				return
			end
			selectedIndex = ((selectedIndex - 1 + offset) % #options) + 1
			local selected = options[selectedIndex]
			value.Text = string.upper(tostring(selected))
			updateSetting(path, selected)
		end

		value.Text = string.upper(tostring(options[selectedIndex] or ""))
		prev.MouseButton1Click:Connect(function() selectOffset(-1) end)
		value.MouseButton1Click:Connect(function() selectOffset(1) end)
		next.MouseButton1Click:Connect(function() selectOffset(1) end)
	end

	local function createKeybindRow(id: string, def: any, order: number, sectionName: string)
		local path = def.path or { sectionName, id }
		local row = makeRow(id, def.label or id, order)
		local button = createButton("Value", row, "", UDim2.new(1 - controlStart, -controlRightInset, 0, 28), UDim2.new(controlStart, controlInset, 0.5, -14))
		local current = normalizeKeybind(getNested(settings, path) or def.default or "")
		local listening = false
		local inputConnection: RBXScriptConnection? = nil
		local outsideConnection: RBXScriptConnection? = nil
		local popover: Frame? = nil
		local captureOverlay: Frame? = nil

		local function refresh()
			button.Text = if current == "" then "UNBOUND" else string.upper(current)
			rebuildKeybindConflicts()
		end

		local function closePopover()
			if outsideConnection then
				outsideConnection:Disconnect()
				outsideConnection = nil
			end
			if popover then
				popover:Destroy()
				popover = nil
			end
		end

		local function closeCaptureOverlay()
			if captureOverlay then
				captureOverlay:Destroy()
				captureOverlay = nil
			end
		end

		local function stopListening(keepPopover: boolean?)
			listening = false
			if inputConnection then
				inputConnection:Disconnect()
				inputConnection = nil
			end
			closeCaptureOverlay()
			if not keepPopover then
				closePopover()
			end
			refresh()
		end

		local function startListening()
			if listening then
				return
			end

			listening = true
			closePopover()
			refresh()

			captureOverlay = createFrame("KeybindCaptureOverlay", settingsFrame, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Color3.fromRGB(66, 68, 70), 0.56)
			captureOverlay.ZIndex = 80

			local modal = createFrame("BindPrompt", captureOverlay, UDim2.fromOffset(390, 150), UDim2.fromScale(0.5, 0.5), theme.panel, 0.04)
			modal.AnchorPoint = Vector2.new(0.5, 0.5)
			modal.ZIndex = 81
			addCorner(modal, 8)
			addStroke(modal, theme.accent, 2, 0.12)

			local prompt = createLabel("Prompt", modal, "PRESS KEY OR MOUSE BUTTON", UDim2.new(1, -36, 0, 42), UDim2.fromOffset(18, 30), 18, theme.text, Enum.TextXAlignment.Center)
			prompt.ZIndex = 82
			prompt.TextTruncate = Enum.TextTruncate.None

			local hint = createLabel("Hint", modal, "ESC TO CANCEL", UDim2.new(1, -36, 0, 28), UDim2.fromOffset(18, 82), 12, warm, Enum.TextXAlignment.Center)
			hint.ZIndex = 82

			task.defer(function()
				if not listening then
					return
				end

				inputConnection = UserInputService.InputBegan:Connect(function(input)
					if not listening then
						return
					end

					if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.Escape then
						stopListening()
						return
					end

					local bindName = inputToBindName(input)
					if not bindName then
						return
					end

					current = normalizeKeybind(bindName)
					updateSetting(path, current)
					rebuildKeybindConflicts()
					stopListening()
				end)
			end)
		end

		local function isInsidePopover(screenPosition: Vector3): boolean
			if not popover then
				return false
			end
			local pos = popover.AbsolutePosition
			local size = popover.AbsoluteSize
			return screenPosition.X >= pos.X
				and screenPosition.X <= pos.X + size.X
				and screenPosition.Y >= pos.Y
				and screenPosition.Y <= pos.Y + size.Y
		end

		local function openPopover()
			if popover then
				closePopover()
				return
			end

			local popoverWidth = 212
			local popoverHeight = 90
			popover = createFrame("KeybindPopover", settingsFrame, UDim2.fromOffset(popoverWidth, popoverHeight), UDim2.fromOffset(0, 0), theme.panel, 0.08)
			popover.ZIndex = 50
			addCorner(popover, 6)
			addStroke(popover, theme.stroke, 1, 0.18)

			local rowPos = row.AbsolutePosition
			local framePos = settingsFrame.AbsolutePosition
			local x = rowPos.X - framePos.X + row.AbsoluteSize.X - popoverWidth - 8
			local y = rowPos.Y - framePos.Y + 34
			local maxX = math.max(8, settingsFrame.AbsoluteSize.X - popoverWidth - 8)
			local maxY = math.max(8, settingsFrame.AbsoluteSize.Y - popoverHeight - 8)
			if y > maxY then
				y = rowPos.Y - framePos.Y - popoverHeight - 6
			end
			popover.Position = UDim2.fromOffset(math.clamp(x, 8, maxX), math.clamp(y, 8, maxY))

			local rebindButton = createButton("Rebind", popover, "REBIND", UDim2.new(1, -16, 0, 32), UDim2.fromOffset(8, 8))
			rebindButton.ZIndex = 51

			local unbindButton = createButton("Unbind", popover, "UNBIND", UDim2.new(1, -16, 0, 32), UDim2.fromOffset(8, 48))
			unbindButton.ZIndex = 51

			rebindButton.MouseButton1Click:Connect(function()
				startListening()
			end)

			unbindButton.MouseButton1Click:Connect(function()
				current = ""
				updateSetting(path, current)
				rebuildKeybindConflicts()
				stopListening()
			end)

			task.defer(function()
				outsideConnection = UserInputService.InputBegan:Connect(function(input)
					if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
						return
					end
					if isInsidePopover(input.Position) then
						return
					end
					stopListening()
				end)
			end)

			refresh()
		end

		button.MouseButton1Click:Connect(openPopover)
		button.Destroying:Connect(function()
			keybindControls[id] = nil
			stopListening()
			rebuildKeybindConflicts()
		end)
		keybindControls[id] = { button = button, path = path }
		refresh()
	end

	local function createTextRow(id: string, def: any, order: number, sectionName: string)
		local path = def.path or { sectionName, id }
		local row = makeRow(id, def.label or id, order)
		local box = Instance.new("TextBox")
		box.Name = "Value"
		box.Size = UDim2.new(1 - controlStart, -controlRightInset, 0, 28)
		box.Position = UDim2.new(controlStart, controlInset, 0.5, -14)
		box.BackgroundColor3 = theme.off
		box.BackgroundTransparency = 0.12
		box.BorderSizePixel = 0
		box.Font = Enum.Font.GothamBold
		box.TextColor3 = warm
		box.TextSize = 13
		box.Text = string.upper(tostring(getNested(settings, path) or def.default or ""))
		box.ClearTextOnFocus = false
		box.Parent = row
		addCorner(box, 6)
		addStroke(box, theme.stroke, 1, 0.25)
		bindControlSounds(box, "SelectIcon")
		box.FocusLost:Connect(function()
			local value: any = box.Text
			if def.type == "Keybind" then
				value = normalizeKeybind(value)
			end
			box.Text = string.upper(tostring(value))
			updateSetting(path, value)
		end)
	end

	local function clearRows()
		table.clear(keybindControls)
		table.clear(keybindConflicts)
		for _, child in ipairs(scroll:GetChildren()) do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
	end

	local function updateTabVisuals()
		for _, config in ipairs(tabConfigs) do
			local button = tabButtons[config.Id]
			if button then
				local active = config.Id == activeTabId
				button.TextColor3 = if active then theme.panelDeep else textColor
				button.BackgroundColor3 = if active then accent else theme.row
				button.BackgroundTransparency = if active then 0.05 else 0.34
			end
		end
	end

	local function renderTab(config)
		activeTabId = config.Id
		pageTitle.Text = config.Label .. " SETTINGS"
		clearRows()
		updateTabVisuals()

		local order = 1
		for _, sectionName in ipairs(config.Sections) do
			local fields = schema[sectionName]
			if typeof(fields) == "table" then
				if #config.Sections > 1 then
					createHeaderRow(sectionName, order)
					order += 1
				end

				for _, item in ipairs(orderedFields(fields)) do
					local def = item.def
					if not shouldShowSetting(item.id, def) then
						continue
					end

					if def.type == "Slider" then
						createSliderRow(item.id, def, order, sectionName)
					elseif def.type == "Toggle" then
						createToggleRow(item.id, def, order, sectionName)
					elseif def.type == "Dropdown" then
						createDropdownRow(item.id, def, order, sectionName)
					elseif def.type == "Keybind" then
						createKeybindRow(item.id, def, order, sectionName)
					elseif def.type == "TextBox" then
						createTextRow(item.id, def, order, sectionName)
					end
					order += 1
				end
			end
		end
	end

	for index, config in ipairs(tabConfigs) do
		local button = createButton(config.Id .. "Tab", tabBar, config.Label, UDim2.fromOffset(94, 26), UDim2.fromOffset(0, 2))
		button.LayoutOrder = index
		button.MouseButton1Click:Connect(function()
			renderTab(config)
		end)
		tabButtons[config.Id] = button
	end

	renderTab(tabConfigs[#tabConfigs])

	local tweenTime = 0.35
	local transparencyCache = cacheOriginalTransparency(settingsFrame)
	local primaryVisibilityCache: {[GuiObject]: boolean} = {}

	local function isSettingsGui(gui: GuiObject): boolean
		if gui == settingsRoot then
			return true
		end
		if gui == settingsFrame or gui == settingsButton then
			return true
		end
		if gui:IsDescendantOf(settingsRoot) then
			return true
		end
		if settingsRoot:IsDescendantOf(gui) then
			return true
		end
		if gui:IsDescendantOf(settingsFrame) or gui:IsDescendantOf(settingsButton) then
			return true
		end
		if settingsFrame:IsDescendantOf(gui) or settingsButton:IsDescendantOf(gui) then
			return true
		end
		return false
	end

	applyInterfaceSettings = function()
		local interface = if typeof(settings.Interface) == "table" then settings.Interface else {}
		local combat = if typeof(settings.Combat) == "table" then settings.Combat else {}
		local showNumbers = interface.ShowDisplayNumbers == true
		local syncedAnimations = interface.SyncedAnimations == true

		playerGui:SetAttribute("ShowHUD", true)
		playerGui:SetAttribute("ShowDisplayNumbers", showNumbers)
		playerGui:SetAttribute("SyncedAnimations", syncedAnimations)
		playerGui:SetAttribute("ShowIFrameIndicator", combat.ShowIFrameIndicator == true)

		for _, descendant in ipairs(playerGui:GetDescendants()) do
			if descendant:IsA("GuiObject") and descendant:GetAttribute("HudHiddenBySetting") == true then
				descendant:SetAttribute("HudHiddenBySetting", nil)
				descendant.Visible = true
			end
		end
		settingsButton.Visible = true

		if settingsFrame:GetAttribute("SettingsOpen") == true then
			settingsRoot.Visible = true
			settingsFrame.Visible = true
		end
	end

	local function setPrimaryUIHiddenForSettings(hidden: boolean)
		if hidden then
			for _, descendant in ipairs(primaryUI:GetDescendants()) do
				if descendant:IsA("GuiObject") and not isSettingsGui(descendant) then
					if primaryVisibilityCache[descendant] == nil then
						primaryVisibilityCache[descendant] = descendant.Visible
					end
					descendant.Visible = false
				end
			end
			settingsButton.Visible = true
			settingsRoot.Visible = true
			settingsFrame.Visible = true
			return
		end

		for gui, wasVisible in pairs(primaryVisibilityCache) do
			if gui.Parent then
				gui.Visible = wasVisible
			end
		end
		table.clear(primaryVisibilityCache)
		settingsButton.Visible = true
		applyInterfaceSettings()
	end

	settingsFrame.Position = hiddenPos
	settingsFrame.Visible = true
	settingsRoot.Visible = false
	settingsRoot:SetAttribute("SettingsOpen", false)
	settingsFrame:SetAttribute("SettingsOpen", false)
	tweenTransparency(transparencyCache, 0, TweenInfo.new(0))
	applyInterfaceSettings()

	playerGui.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("GuiObject") and descendant:GetAttribute("HudHiddenBySetting") == true then
			task.defer(applyInterfaceSettings)
		end
	end)

	local function tweenSettings(show: boolean)
		local info = TweenInfo.new(tweenTime, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		settingsRoot:SetAttribute("SettingsOpen", show)
		settingsFrame:SetAttribute("SettingsOpen", show)
		if show then
			setPrimaryUIHiddenForSettings(true)
		end
		settingsRoot.Visible = true
		settingsFrame.Visible = true
		TweenService:Create(settingsFrame, info, {
			Position = show and shownPos or hiddenPos,
		}):Play()
		tweenTransparency(transparencyCache, show and 1 or 0, info)

		if not show then
			task.delay(tweenTime, function()
				if not isVisible then
					setPrimaryUIHiddenForSettings(false)
					settingsRoot:SetAttribute("SettingsOpen", false)
					settingsFrame:SetAttribute("SettingsOpen", false)
					settingsRoot.Visible = false
				end
			end)
		end
	end

	local bindNonce = (tonumber(settingsButton:GetAttribute("SettingsUIBindNonce")) or 0) + 1
	settingsButton:SetAttribute("SettingsUIBindNonce", bindNonce)

	if settingsButton:GetAttribute("SettingsUISoundsBound") ~= true then
		settingsButton:SetAttribute("SettingsUISoundsBound", true)
		bindControlSounds(settingsButton, "SelectIcon")
	end

	settingsButton.Activated:Connect(function()
		if tonumber(settingsButton:GetAttribute("SettingsUIBindNonce")) ~= bindNonce then
			return
		end

		isVisible = not isVisible
		tweenSettings(isVisible)
	end)
end

return SettingsUI
