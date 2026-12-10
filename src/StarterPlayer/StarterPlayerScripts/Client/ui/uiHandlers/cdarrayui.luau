--!strict
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

local CDArrayUI = {}

local DASH_ON_COLOR = Color3.new(1, 1, 1)
local DASH_OFF_COLOR = Color3.new(0, 0, 0)
local STROKE_COLOR = Color3.new(1, 1, 1)
local TWEEN_SPEED = 0.1

local currentConnections = {}

local function getOrCreateTemplate(container: Frame): Frame
    local template = container:FindFirstChild("Template", true) :: Frame
    if not template then
        template = Instance.new("Frame")
        template.Name = "Template"
        template.Size = UDim2.fromOffset(15, 15)
        template.BackgroundColor3 = DASH_OFF_COLOR
        template.BorderSizePixel = 0
        template.Visible = false
        template.Parent = container

        local stroke = Instance.new("UIStroke")
        stroke.Thickness = 1
        stroke.Color = STROKE_COLOR
        stroke.Parent = template
        
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 2)
        corner.Parent = template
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

local function updateDashDisplay(container: Frame, character: Model)
    local currentDashes = character:GetAttribute("DashCount") or 0
    local maxDashes = character:GetAttribute("MaxDashCount") or 1

    local template = getOrCreateTemplate(container)
    ensureLayout(container)

    local dashFrames = {}
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("Frame") and child.Name:match("^Dash%d+") then
            table.insert(dashFrames, child)
        end
    end
    table.sort(dashFrames, function(a, b) return a.Name < b.Name end)

    if #dashFrames < maxDashes then
        for i = #dashFrames + 1, maxDashes do
            local newFrame = template:Clone()
            newFrame.Name = string.format("Dash%02d", i)
            newFrame.Visible = true
            newFrame.Parent = container
            table.insert(dashFrames, newFrame)
        end
    elseif #dashFrames > maxDashes then
        for i = maxDashes + 1, #dashFrames do
            if dashFrames[i] then dashFrames[i]:Destroy() end
        end
    end

    for i, frame in ipairs(dashFrames) do
        local isReady = i <= currentDashes
        local targetColor = isReady and DASH_ON_COLOR or DASH_OFF_COLOR
        if frame.BackgroundColor3 ~= targetColor then
            TweenService:Create(frame, TweenInfo.new(TWEEN_SPEED), {BackgroundColor3 = targetColor}):Play()
        end
    end
end

function CDArrayUI.init(baseCtx)
    local player = baseCtx.player
    local playerGui = baseCtx.playerGui

    local function findCDArray(): Frame?
        local primaryUI = playerGui:FindFirstChild("PrimaryUI")
        local cdArray = primaryUI and primaryUI:FindFirstChild("CDArray", true)
        return if cdArray and cdArray:IsA("Frame") then cdArray else nil
    end
    
    local function bindCharacter(char: Model)
        for _, conn in ipairs(currentConnections) do conn:Disconnect() end
        table.clear(currentConnections)

        local cdArray = findCDArray()
        if not cdArray then
            return
        end

        local hum = char:WaitForChild("Humanoid", 10) :: Humanoid
        if not hum then return end

        updateDashDisplay(cdArray, char)

        table.insert(currentConnections, char:GetAttributeChangedSignal("DashCount"):Connect(function()
            updateDashDisplay(cdArray, char)
        end))
        
        table.insert(currentConnections, char:GetAttributeChangedSignal("MaxDashCount"):Connect(function()
            updateDashDisplay(cdArray, char)
        end))
    end

    if player.Character then
        task.spawn(function() bindCharacter(player.Character) end)
    end

    player.CharacterAdded:Connect(bindCharacter)
    playerGui.DescendantAdded:Connect(function(child)
        if child.Name == "CDArray" and player.Character then
            bindCharacter(player.Character)
        end
    end)
end

return CDArrayUI
