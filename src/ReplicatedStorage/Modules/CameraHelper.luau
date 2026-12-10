--!strict

--| Services |--
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

--| Module |--
local CameraHelper = {}

--| Variables |--
local Camera = workspace.CurrentCamera
local Player = Players.LocalPlayer
local currentTween: Tween? = nil
local sequenceActive = false
local subjectModeEnabled = false
local subjectHeartbeat: RBXScriptConnection? = nil
local fpsBuffer: {number} = {}

local FPS_SAMPLE_SIZE = 30

--| Local Functions |--
local function getAverageFPS(): number
	if #fpsBuffer == 0 then
		return 60
	end

	local sum = 0
	for _, value in ipairs(fpsBuffer) do
		sum += value
	end
	return sum / #fpsBuffer
end

local function getPerfScalar(): number
	return math.clamp((getAverageFPS() - 15) / 30, 0, 1)
end

local function safeTweenWait(tweenObject: Tween, maxTime: number)
	local completed = false
	local connection = tweenObject.Completed:Connect(function()
		completed = true
	end)
	local elapsed = 0

	while not completed and elapsed < maxTime do
		task.wait(0.05)
		elapsed += 0.05
	end
	connection:Disconnect()

	if not completed then
		tweenObject:Cancel()
	end
end

local function safeWait(duration: number, maxTime: number?): number
	local cap = maxTime or duration * 2
	local startedAt = os.clock()
	task.wait(math.min(duration, cap))
	return os.clock() - startedAt
end

local function streamAround(position: Vector3, radius: number?)
	task.spawn(function()
		pcall(function()
			Player:RequestStreamAroundAsync(position, radius or 15)
		end)
	end)
end

local function buildFlatSequence(folder: Folder): {BasePart}
	local sequence: {BasePart} = {}
	local middleParts: {BasePart} = {}
	local startPart = folder:FindFirstChild("Start")
	local endPart = folder:FindFirstChild("End")

	for _, child in ipairs(folder:GetChildren()) do
		if child.Name == "Start" or child.Name == "End" or not child:IsA("BasePart") then
			continue
		end
		if tonumber((child.Name:gsub("%D+", ""))) then
			table.insert(middleParts, child)
		end
	end

	table.sort(middleParts, function(a, b)
		local numberA = tonumber((a.Name:gsub("%D+", ""))) or 0
		local numberB = tonumber((b.Name:gsub("%D+", ""))) or 0
		return numberA < numberB
	end)

	if startPart and startPart:IsA("BasePart") then
		table.insert(sequence, startPart)
	end
	for _, part in ipairs(middleParts) do
		table.insert(sequence, part)
	end
	if endPart and endPart:IsA("BasePart") then
		table.insert(sequence, endPart)
	end
	return sequence
end

local function stopSubjectTracking()
	if subjectHeartbeat then
		subjectHeartbeat:Disconnect()
		subjectHeartbeat = nil
	end
	Camera.CameraSubject = nil
end

local function setSubject(part: BasePart)
	Player.ReplicationFocus = part
	streamAround(part.Position, 10)
	Camera.CameraSubject = part
	Camera.CFrame = part.CFrame

	if subjectHeartbeat then
		subjectHeartbeat:Disconnect()
	end
	subjectHeartbeat = RunService.Heartbeat:Connect(function()
		if Camera.CameraSubject == part then
			Camera.CFrame = part.CFrame
		end
	end)
end

--| Module Functions |--
function CameraHelper.StopCurrentTween()
	if currentTween then
		currentTween:Cancel()
		currentTween = nil
	end
	sequenceActive = false
	Player.ReplicationFocus = nil
	stopSubjectTracking()
end

function CameraHelper.SetMode(scriptable: boolean)
	Camera.CameraType = if scriptable then Enum.CameraType.Scriptable else Enum.CameraType.Custom
end

function CameraHelper.SetSubjectMode(enabled: boolean)
	subjectModeEnabled = enabled
	if not enabled then
		stopSubjectTracking()
	end
end

function CameraHelper.SetSequenceStart(rootFolder: Folder): boolean
	local sequence = buildFlatSequence(rootFolder)
	local firstPart = sequence[1]
	if not firstPart then
		return false
	end

	CameraHelper.StopCurrentTween()
	CameraHelper.SetMode(true)
	Player.ReplicationFocus = firstPart
	streamAround(firstPart.Position, 20)
	Camera.CFrame = firstPart.CFrame
	return true
end

function CameraHelper.PlaySpawnSequence(
	rootFolder: Folder,
	tweenTime: number,
	waitTime: number,
	transitionDuration: number,
	transitionCallback: ((boolean) -> ())?
)
	CameraHelper.StopCurrentTween()
	CameraHelper.SetMode(true)
	sequenceActive = true

	local fullSequence = buildFlatSequence(rootFolder)
	if #fullSequence == 0 then
		sequenceActive = false
		return
	end

	local callback = transitionCallback or function() end
	task.spawn(function()
		while sequenceActive do
			for index, part in ipairs(fullSequence) do
				if not sequenceActive then
					break
				end

				local perf = getPerfScalar()
				local scaledTweenTime = tweenTime * (0.6 + perf * 0.4)
				local scaledWaitTime = waitTime * (0.5 + perf * 0.5)

				if index == 1 then
					callback(true)
					if transitionDuration > 0 then
						safeWait(transitionDuration)
					end
					if not sequenceActive then
						break
					end

					Player.ReplicationFocus = part
					streamAround(part.Position, 20)
					if subjectModeEnabled then
						stopSubjectTracking()
						setSubject(part)
					else
						Camera.CFrame = part.CFrame
					end
					callback(false)
				elseif subjectModeEnabled then
					stopSubjectTracking()
					setSubject(part)
				else
					Player.ReplicationFocus = part
					streamAround(part.Position, 10)
					local tweenInfo = TweenInfo.new(scaledTweenTime, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
					local cameraTween = TweenService:Create(Camera, tweenInfo, {CFrame = part.CFrame})
					currentTween = cameraTween
					cameraTween:Play()
					safeTweenWait(cameraTween, scaledTweenTime * 1.5)
				end

				if sequenceActive then
					task.wait(scaledWaitTime)
				end
			end
			task.wait()
		end
	end)
end

RunService.Heartbeat:Connect(function(deltaTime: number)
	if deltaTime <= 0 then
		return
	end
	table.insert(fpsBuffer, 1 / deltaTime)
	if #fpsBuffer > FPS_SAMPLE_SIZE then
		table.remove(fpsBuffer, 1)
	end
end)

return CameraHelper
