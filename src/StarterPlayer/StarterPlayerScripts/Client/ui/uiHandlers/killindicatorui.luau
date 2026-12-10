--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

--| Tables |--
local KillIndicatorUI = {}

--| Constants |--
local SHOW_TIME = 3
local FADE_IN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FADE_OUT = TweenInfo.new(0.28, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
local POP_IN = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

--| Variables |--
local activeToken = 0
local indicator: GuiObject? = nil
local npcNameLabel: TextLabel? = nil
local npcUserLabel: TextLabel? = nil
local killSound: Sound? = nil
local originalPosition: UDim2? = nil
local originalSize: UDim2? = nil
local defaultTransparencies: {[Instance]: {[string]: number}} = {}

--| Local Functions |--
local function getSlotLetter(slot: any): string
	local slotNumber = tonumber(slot) or 1
	slotNumber = math.clamp(math.floor(slotNumber), 1, 26)
	return string.char(string.byte("A") + slotNumber - 1)
end

local function getFullName(entity: any): string
	if typeof(entity) ~= "table" then
		return "UNKNOWN"
	end

	local firstName = tostring(entity.FirstName or entity.Id or "UNKNOWN")
	local surname = tostring(entity.Surname or "")
	local fullName = string.gsub(firstName .. " " .. surname, "^%s*(.-)%s*$", "%1")

	if fullName == "" then
		return "UNKNOWN"
	end

	return string.upper(fullName)
end

local function getFirstName(entity: any): string
	if typeof(entity) ~= "table" then
		return "UNKNOWN"
	end

	local firstName = tostring(entity.FirstName or entity.Id or "UNKNOWN")
	firstName = string.gsub(firstName, "^%s*(.-)%s*$", "%1")

	if firstName == "" then
		return "UNKNOWN"
	end

	return string.upper(firstName)
end

local function cacheTransparency(instance: Instance)
	if defaultTransparencies[instance] then
		return
	end

	local props = {}
	if instance:IsA("GuiObject") then
		props.BackgroundTransparency = instance.BackgroundTransparency
	end
	if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		props.TextTransparency = instance.TextTransparency
		props.TextStrokeTransparency = instance.TextStrokeTransparency
	end
	if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
		props.ImageTransparency = instance.ImageTransparency
	end
	if instance:IsA("UIStroke") then
		props.Transparency = instance.Transparency
	end

	defaultTransparencies[instance] = props
end

local function cacheIndicator(root: GuiObject)
	cacheTransparency(root)
	for _, descendant in ipairs(root:GetDescendants()) do
		cacheTransparency(descendant)
	end
end

local function applyHidden(root: GuiObject)
	for instance in pairs(defaultTransparencies) do
		if instance == root or instance:IsDescendantOf(root) then
			if instance:IsA("GuiObject") then
				instance.BackgroundTransparency = 1
			end
			if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
				instance.TextTransparency = 1
				instance.TextStrokeTransparency = 1
			end
			if instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
				instance.ImageTransparency = 1
			end
			if instance:IsA("UIStroke") then
				instance.Transparency = 1
			end
		end
	end
end

local function tweenToCached(root: GuiObject, tweenInfo: TweenInfo)
	for instance, props in pairs(defaultTransparencies) do
		if (instance == root or instance:IsDescendantOf(root)) and next(props) ~= nil then
			TweenService:Create(instance, tweenInfo, props):Play()
		end
	end
end

local function tweenToHidden(root: GuiObject, tweenInfo: TweenInfo)
	for instance, props in pairs(defaultTransparencies) do
		if instance == root or instance:IsDescendantOf(root) then
			local hiddenProps = {}
			for prop in pairs(props) do
				hiddenProps[prop] = 1
			end
			if next(hiddenProps) ~= nil then
				TweenService:Create(instance, tweenInfo, hiddenProps):Play()
			end
		end
	end
end

local function formatVictimLine(victim: any): string
	if typeof(victim) ~= "table" then
		return "UNKNOWN - NPC"
	end

	local playerName = victim.PlayerName
	local fullName = if typeof(playerName) == "string" and playerName ~= ""
		then playerName
		else getFullName(victim)

	if victim.UserId then
		return string.format("%s - %s:%s", fullName, tostring(victim.UserId), getSlotLetter(victim.Slot))
	end

	return string.format("%s - NPC", fullName)
end

local function bindIndicator(playerGui: PlayerGui): boolean
	local primaryUI = playerGui:FindFirstChild("PrimaryUI")
	local functions = primaryUI and primaryUI:FindFirstChild("Functions")
	local root = functions and functions:FindFirstChild("KillIndicator")

	if not root or not root:IsA("GuiObject") then
		return false
	end

	indicator = root
	npcNameLabel = root:FindFirstChild("NPCName") :: TextLabel?
	npcUserLabel = root:FindFirstChild("NPCUser") :: TextLabel?
	local sound = root:FindFirstChild("KillSound")
	killSound = if sound and sound:IsA("Sound") then sound else nil

	originalPosition = root.Position
	originalSize = root.Size
	cacheIndicator(root)
	applyHidden(root)
	root.Visible = false

	return true
end

local function showKill(data: any)
	if not indicator or not indicator.Parent then
		return
	end

	activeToken += 1
	local token = activeToken
	local root = indicator
	local victim = typeof(data) == "table" and data.Victim or nil
	local victimName = getFirstName(victim)

	if npcNameLabel then
		npcNameLabel.Text = string.format("ELIMINATED %s", victimName)
	end
	if npcUserLabel then
		npcUserLabel.Text = formatVictimLine(victim)
	end

	root.Visible = true
	if originalPosition then
		root.Position = originalPosition + UDim2.fromOffset(0, 8)
	end
	if originalSize then
		root.Size = UDim2.new(originalSize.X.Scale * 0.98, originalSize.X.Offset, originalSize.Y.Scale * 0.98, originalSize.Y.Offset)
	end

	applyHidden(root)
	tweenToCached(root, FADE_IN)
	if originalPosition then
		TweenService:Create(root, POP_IN, {Position = originalPosition}):Play()
	end
	if originalSize then
		TweenService:Create(root, POP_IN, {Size = originalSize}):Play()
	end

	if killSound then
		killSound:Play()
	end

	task.delay(SHOW_TIME, function()
		if token ~= activeToken or not root.Parent then
			return
		end

		tweenToHidden(root, FADE_OUT)
		local fade = TweenService:Create(root, FADE_OUT, {
			Position = (originalPosition or root.Position) + UDim2.fromOffset(0, -8),
		})
		fade:Play()
		fade.Completed:Connect(function()
			if token == activeToken and root.Parent then
				root.Visible = false
				if originalPosition then
					root.Position = originalPosition
				end
				if originalSize then
					root.Size = originalSize
				end
			end
		end)
	end)
end

--| Module Functions |--
function KillIndicatorUI.init(baseCtx: any)
	local playerGui = baseCtx.playerGui :: PlayerGui
	local defaultFunctions = ReplicatedStorage.Remotes:WaitForChild("DefaultFunctions") :: RemoteEvent

	bindIndicator(playerGui)

	playerGui.ChildAdded:Connect(function(child)
		if child.Name == "PrimaryUI" then
			task.defer(function()
				bindIndicator(playerGui)
			end)
		end
	end)

	defaultFunctions.OnClientEvent:Connect(function(id: string, data: any)
		if id ~= "KillConfirmed" then
			return
		end

		if not indicator or not indicator.Parent then
			bindIndicator(playerGui)
		end
		showKill(data)
	end)
end

return KillIndicatorUI
