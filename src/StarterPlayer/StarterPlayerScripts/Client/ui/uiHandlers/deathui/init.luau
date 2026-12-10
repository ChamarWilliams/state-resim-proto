--!strict
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DeathMessages = require(script:WaitForChild("DeathMessages"))

local DeathUI = {}

local isActive = false
local SHOW_DURATION = 7 
local FADE_TIME = 1.2
local STAGGER_ATMOS = 0.3
local STAGGER_TEXT = 0.7
local ROTATION_SPEED_MAX = 45 

local cachedTransparencies = {}
local rotationConnections = {} 

local function tween(obj: Instance, props: {[string]: any}, time: number, style: Enum.EasingStyle?)
	local t = TweenService:Create(
		obj,
		TweenInfo.new(time, style or Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		props
	)
	t:Play()
	return t
end

local function initializeOriginalStates(root: Instance)
	for _, obj in ipairs(root:GetDescendants()) do
		if obj:IsA("TextLabel") or obj:IsA("TextButton") then
			cachedTransparencies[obj] = {TextTransparency = obj.TextTransparency}
		elseif obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
			cachedTransparencies[obj] = {ImageTransparency = obj.ImageTransparency}
		elseif obj:IsA("Frame") and obj.Name ~= "BlackScreen" then
			cachedTransparencies[obj] = {BackgroundTransparency = obj.BackgroundTransparency}
		elseif obj:IsA("UIStroke") then
			cachedTransparencies[obj] = {Transparency = obj.Transparency}
		end
	end
end

local function hideAll()
	for obj, props in pairs(cachedTransparencies) do
		for propName, _ in pairs(props) do
			(obj :: any)[propName] = 1
		end
	end
end

local function stopRotations()
	for _, connection in pairs(rotationConnections) do
		connection:Disconnect()
	end
	table.clear(rotationConnections)
end

local function startRotations(root: Instance)
	stopRotations()
	for _, obj in ipairs(root:GetDescendants()) do
		if obj.Name == "Circle" and (obj:IsA("ImageLabel") or obj:IsA("Frame")) then
			local speed = (math.random() * ROTATION_SPEED_MAX) + 10
			local direction = math.random() > 0.5 and 1 or -1
			local connection = RunService.RenderStepped:Connect(function(dt)
				obj.Rotation += (speed * direction * dt)
			end)
			table.insert(rotationConnections, connection)
		end
	end
end

local function getRelativeUDim2(target: GuiObject, reference: GuiObject): UDim2
	local targetCenter = target.AbsolutePosition + (target.AbsoluteSize / 2)
	local refParent = reference.Parent :: GuiObject
	local topLeft = refParent.AbsolutePosition
	local size = refParent.AbsoluteSize
	local relX = (targetCenter.X - topLeft.X) / size.X
	local relY = (targetCenter.Y - topLeft.Y) / size.Y
	return UDim2.fromScale(relX, relY)
end

local function animateDots(root: Instance)
	for _, dot in ipairs(root:GetDescendants()) do
		if dot.Name == "Dot" and dot:IsA("GuiObject") then
			local lineName = dot:GetAttribute("TweenWith")
			local line = root:FindFirstChild(lineName, true) :: GuiObject
			if line then
				local startMarker = line:FindFirstChild("StartPoint") :: GuiObject
				local endMarker = line:FindFirstChild("EndPoint") :: GuiObject
				if startMarker and endMarker then
					dot.AnchorPoint = Vector2.new(0.5, 0.5)
					dot.Position = getRelativeUDim2(startMarker, dot)
					local randomSpeed = 2.0 + (math.random() * 2.5)
					local info = TweenInfo.new(randomSpeed, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, true)
					TweenService:Create(dot, info, {Position = getRelativeUDim2(endMarker, dot)}):Play()
				end
			end
		end
	end
end

local function show(root: Instance, data: any?)
	if isActive then return end
	isActive = true

	local black = root:WaitForChild("BlackScreen") :: Frame
	local slainByLabel = root:FindFirstChild("SlainBy", true) :: TextLabel?
	local killerIdLabel = root:FindFirstChild("KillerID", true) :: TextLabel?
	local messageLabel = root:FindFirstChild("Message", true) :: TextLabel?

	if data and data.Killer then
		local killer = data.Killer
		local firstName = killer.FirstName or "Unknown"
		local surname = killer.Surname or ""
		local fullName = string.upper(firstName .. " " .. surname)

		if killerIdLabel then 
			killerIdLabel.Text = killer.UserId and "ID: " .. tostring(killer.UserId) or "" 
		end

		if slainByLabel then 
			slainByLabel.Text = "YOU WERE SLAIN BY " .. fullName 
		end

		if messageLabel then 
			messageLabel.Text = DeathMessages:GetRandomDeathLine() 
		end
	else
		if slainByLabel then slainByLabel.Text = "SYSTEM RESET" end
		if killerIdLabel then killerIdLabel.Text = "VOID" end
		if messageLabel then messageLabel.Text = DeathMessages:GetRandomResetLine() end
	end

	root.GroupTransparency = 0
	black.BackgroundTransparency = 1
	hideAll()
	root.Visible = true

	startRotations(root)
	
	--[[local deathSound = DeathUI:FindFirstChild("Death")
	deathSound:Play()]]

	task.spawn(function()
		tween(black, { BackgroundTransparency = 0 }, FADE_TIME)

		task.delay(STAGGER_ATMOS, function()
			animateDots(root)
			for obj, props in pairs(cachedTransparencies) do
				if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
					tween(obj, props, FADE_TIME)
				end
			end
		end)

		task.delay(STAGGER_TEXT, function()
			for obj, props in pairs(cachedTransparencies) do
				if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("UIStroke") then
					tween(obj, props, 0.5, Enum.EasingStyle.Back)
				end
			end
		end)

		task.wait(SHOW_DURATION)
		local fadeOut = tween(root, { GroupTransparency = 1 }, FADE_TIME)
		fadeOut.Completed:Wait()

		stopRotations()
		root.Visible = false
		isActive = false
	end)
end

function DeathUI.init(baseCtx)
	local player = baseCtx.player
	local playerGui = baseCtx.playerGui
	local DefaultFunctions = ReplicatedStorage.Remotes:WaitForChild("DefaultFunctions")

	local function bind()
		local primaryUI = playerGui:FindFirstChild("PrimaryUI")
		local deathUI = primaryUI and primaryUI:FindFirstChild("Death") :: CanvasGroup?
		if not deathUI then
			return false
		end

		initializeOriginalStates(deathUI)
		deathUI.Visible = false 

		DefaultFunctions.OnClientEvent:Connect(function(id: string, data: any)
			if id == "DeathData" then
				show(deathUI, data)
			end
		end)

		local function hookCharacter(character: Model)
			local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10) :: Humanoid?
			if humanoid then
				humanoid.Died:Connect(function()
					task.wait(0.1) 
					if not isActive then
						show(deathUI, nil)
					end
				end)
			end
		end

		if player.Character then hookCharacter(player.Character) end
		player.CharacterAdded:Connect(hookCharacter)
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

return DeathUI
