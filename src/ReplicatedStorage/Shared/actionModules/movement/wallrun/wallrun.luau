local WallRun = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Player = Players.LocalPlayer

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local Network = require(Player.PlayerScripts.Client.services.NetworkService.client)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local WALL_RUN_CONFIG = GameConfig.Movement.WallRun
local WALL_RUN_SPEED = WALL_RUN_CONFIG.Speed
local GRAVITY_ARC_START = WALL_RUN_CONFIG.GravityArcStart
local GRAVITY_STRENGTH = WALL_RUN_CONFIG.GravityStrength
local WALL_CHECK_DISTANCE = WALL_RUN_CONFIG.ClientWallCheckDistance
local COOLDOWN = GameConfig.Cooldowns.WallRun
local MIN_JUMP_OFF_DELAY = WALL_RUN_CONFIG.MinJumpOffDelay or 0.12
local JUMP_PREPARE_TIME = WALL_RUN_CONFIG.JumpPrepareSeconds

local isWallRunning = false
local lastWall = nil
local activeWallNormal = nil
local wallRunStartedAt = 0
local rollbackWallRunConnection = nil
local wallRunToken = 0
local restoredWallRunTrack = nil

local function nextWallRunToken(): number
	wallRunToken += 1
	return wallRunToken
end

local function startWallRunCooldown()
	Cooldowns:StartCooldown("WallRun", COOLDOWN)
end

local function setStatus(active)
	StateManager:SetClientState("WallRunning", active or nil)
	StateManager:SetClientState("Action", active or nil)
	StateManager:SetClientState("NoLean", active or nil)
	StateManager:SetClientState("Locked", active or nil)
	StateManager:SetClientState("RotationLock", active or nil)
end

local function getAnimationId(animName)
	local animations = ReplicatedStorage:FindFirstChild("Animations")
	local animObj = animations and animations:FindFirstChild(animName)
	if not animObj then return nil end

	local animationId = nil
	if animObj:IsA("Animation") then
		animationId = animObj.AnimationId
	else
		local nested = animObj:FindFirstChildWhichIsA("Animation")
		if nested then
			animationId = nested.AnimationId
		end
	end

	if not animationId or animationId == "" then return nil end
	if string.find(animationId, "rbxassetid://", 1, true) then
		return animationId
	end

	local id = string.match(animationId, "%d+")
	if not id then return nil end
	return "rbxassetid://" .. id
end

local function stopWallRunAnimatorTracks(character, fadeTime)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then return end

	local ids = {}
	for _, animName in ipairs({ "WallrunLeft", "WallrunRight", "WallJumpLeft", "WallJumpRight" }) do
		local animationId = getAnimationId(animName)
		if animationId then
			ids[animationId] = true
		end
	end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		local ok, animation = pcall(function()
			return track.Animation
		end)
		local animationId = ok and animation and getAnimationId(animation.Name) or nil
		if not animationId and ok and animation then
			local rawId = animation.AnimationId
			if rawId and rawId ~= "" then
				if string.find(rawId, "rbxassetid://", 1, true) then
					animationId = rawId
				else
					local id = string.match(rawId, "%d+")
					if id then
						animationId = "rbxassetid://" .. id
					end
				end
			end
		end

		if animationId and ids[animationId] then
			track:Stop(fadeTime or 0.08)
		end
	end
end

local function playWallRunAnimatorTrack(character, animName, fadeTime, timePosition)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local animations = ReplicatedStorage:FindFirstChild("Animations")
	local animObj = animations and animations:FindFirstChild(animName)
	if not animator or not animObj then return nil end

	local animation = animObj
	if not animation:IsA("Animation") then
		animation = animObj:FindFirstChildWhichIsA("Animation")
	end
	if not animation then return nil end

	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not ok or not track then return nil end

	track.Priority = Enum.AnimationPriority.Action2
	track.Looped = true
	track:Play(fadeTime or 0.05)
	if typeof(timePosition) == "number" then
		track.TimePosition = math.max(0, timePosition)
	end
	track:AdjustSpeed(1)
	return track
end

local function destroyWallRunForces(root)
	if not root then return end
	for _, child in ipairs(root:GetChildren()) do
		if child.Name == "WallrunVelocity" or child.Name == "WallrunLinearVelocity" or child.Name == "WallrunAttachment" then
			child:Destroy()
		end
	end
end

local function createWallRunForce(root)
	destroyWallRunForces(root)

	local attachment = Instance.new("Attachment")
	attachment.Name = "WallrunAttachment"
	attachment.Parent = root

	local linear = Instance.new("LinearVelocity")
	linear.Name = "WallrunLinearVelocity"
	linear.Attachment0 = attachment
	linear.MaxForce = math.huge
	linear.RelativeTo = Enum.ActuatorRelativeTo.World
	linear.Parent = root

	local body = Instance.new("BodyVelocity")
	body.Name = "WallrunVelocity"
	body.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
	body.Parent = root

	return linear, body
end

local function findWallHit(origin, sideDir, forwardDir, params)
	local forwardHit = workspace:Raycast(origin, (forwardDir + sideDir).Unit * WALL_CHECK_DISTANCE, params)
	if forwardHit and math.abs(forwardHit.Normal.Y) < 0.35 then
		return forwardHit
	end

	local angles = {0, 15, 30, 45, -15, -30} 
	for _, deg in ipairs(angles) do
		local r = math.rad(deg)
		local dir = (sideDir * math.cos(r) + forwardDir * math.sin(r)).Unit
		local hit = workspace:Raycast(origin, dir * WALL_CHECK_DISTANCE, params)
		if hit and math.abs(hit.Normal.Y) < 0.35 then
			return hit
		end
	end
	return nil
end

local function stopLocalWallRun(character, root, humanoid, sendEnd)
	local hadWallRunForce = root
		and (root:FindFirstChild("WallrunVelocity") ~= nil or root:FindFirstChild("WallrunLinearVelocity") ~= nil)
	if not isWallRunning and not rollbackWallRunConnection and not hadWallRunForce and not restoredWallRunTrack then return end
	nextWallRunToken()
	isWallRunning = false
	if rollbackWallRunConnection then
		rollbackWallRunConnection:Disconnect()
		rollbackWallRunConnection = nil
	end
	if restoredWallRunTrack then
		restoredWallRunTrack:Stop(0.08)
		restoredWallRunTrack = nil
	end

	if character then
		FXManager.Play("WallRunFX", character, { Type = "End" })
	end

	destroyWallRunForces(root)

	if humanoid then
		humanoid.AutoRotate = true
		humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
	end

	local AnimHandler = AnimationHandler.GetShared()
	AnimHandler:StopAnimation("WallrunLeft")
	AnimHandler:StopAnimation("WallrunRight")
	stopWallRunAnimatorTracks(character, 0.08)

	setStatus(false)
	if sendEnd then
		Network:SendAction("Movement", "WallRunEnd", { Category = "wallrun", Style = "basewallrun" })
	end

	startWallRunCooldown()
	lastWall = nil
	activeWallNormal = nil
	wallRunStartedAt = 0
end

function WallRun:End(character, root, humanoid)
	stopLocalWallRun(character, root, humanoid, true)
end

function WallRun:PerformJump(character, root, wallNormal)
	if not isWallRunning then return end
	if os.clock() - wallRunStartedAt < MIN_JUMP_OFF_DELAY then return true end

	isWallRunning = false
	local jumpToken = nextWallRunToken()
	if rollbackWallRunConnection then
		rollbackWallRunConnection:Disconnect()
		rollbackWallRunConnection = nil
	end
	if restoredWallRunTrack then
		restoredWallRunTrack:Stop(0.05)
		restoredWallRunTrack = nil
	end

	FXManager.Play("WallRunFX", character, { Type = "End" })

	local AnimHandler = AnimationHandler.GetShared()
	local jumpOffVelocity = (root.CFrame.LookVector * WALL_RUN_CONFIG.JumpForwardVelocity)
		+ Vector3.new(0, WALL_RUN_CONFIG.JumpUpVelocity, 0)
		+ (wallNormal * WALL_RUN_CONFIG.JumpAwayVelocity)

	destroyWallRunForces(root)
	character.Humanoid.AutoRotate = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero

	AnimHandler:StopAnimation("WallrunLeft")
	AnimHandler:StopAnimation("WallrunRight")
	stopWallRunAnimatorTracks(character, 0.05)

	local jumpAnim = (wallNormal:Dot(root.CFrame.RightVector) < 0) and "WallJumpRight" or "WallJumpLeft"
	local jumpObj = ReplicatedStorage.Animations:FindFirstChild(jumpAnim)
	if jumpObj then
		AnimHandler:LoadAnimation(jumpObj)
		AnimHandler:PlayAnimation(jumpAnim)
	end

	startWallRunCooldown()
	lastWall = nil
	activeWallNormal = nil
	wallRunStartedAt = 0

	task.delay(JUMP_PREPARE_TIME, function()
		if wallRunToken ~= jumpToken or not character.Parent or not root.Parent then
			return
		end

		FXManager.Play("WallRunFX", character, { Type = "Jump" })
		root.AssemblyLinearVelocity = jumpOffVelocity
		setStatus(false)

		Network:SendAction("Movement", "WallJump", {
			Category = "wallrun",
			Style = "basewallrun",
			jumpVelocity = jumpOffVelocity,
			prepareDuration = JUMP_PREPARE_TIME,
			timestamp = tick(),
		})
	end)
end

function WallRun:Start(character, root, humanoid)
	if humanoid.FloorMaterial ~= Enum.Material.Air then return false end
	if StateManager:GetClientState("SpawnProtected") or character:GetAttribute("SpawnProtected") == true then return false end
	if isWallRunning then
		self:PerformJump(character, root, activeWallNormal or root.CFrame.RightVector)
		return true
	end
	if Cooldowns:IsOnCooldown("WallRun") or StateManager:GetClientState("Action") then return false end

	local raycastParams = RaycastParams.new()
	raycastParams.FilterDescendantsInstances = {character}
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude

	local resLeft = workspace:Raycast(root.Position, -root.CFrame.RightVector * 3.5, raycastParams)
	local resRight = workspace:Raycast(root.Position, root.CFrame.RightVector * 3.5, raycastParams)
	local hit = resLeft or resRight

	if not hit or hit.Instance == lastWall then return false end

	local approachAngle = math.abs(root.CFrame.LookVector:Dot(hit.Normal))
	if approachAngle > 0.65 then return false end

	isWallRunning = true
	local myToken = nextWallRunToken()
	lastWall = hit.Instance
	activeWallNormal = hit.Normal
	wallRunStartedAt = os.clock()
	humanoid.AutoRotate = false
	setStatus(true)

	FXManager.Play("WallRunFX", character, { Type = "Start" })

	local velocity = Instance.new("BodyVelocity")
	velocity.Name = "WallrunVelocity"
	velocity.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
	velocity.Parent = root

	local animName = (hit == resLeft) and "WallrunLeft" or "WallrunRight"
	local AnimHandler = AnimationHandler.GetShared()
	stopWallRunAnimatorTracks(character, 0)
	local animObj = ReplicatedStorage.Animations:FindFirstChild(animName)
	if animObj then
		AnimHandler:LoadAnimation(animObj)
		AnimHandler:PlayAnimation(animName)
	end

	Network:SendAction("Movement", "WallRunStart", {
		Category = "wallrun",
		Style = "basewallrun",
		side = (hit == resLeft) and "Left" or "Right",
		wallNormal = hit.Normal,
		startPosition = root.Position,
	})

	local startTime = tick()
	local currentWallNormal = hit.Normal

	task.spawn(function()
		while isWallRunning and wallRunToken == myToken do
			local elapsed = tick() - startTime
			RunService.Heartbeat:Wait()
			if not root or not root.Parent then break end
			if wallRunToken ~= myToken then return end

			local sideDir = (animName == "WallrunLeft") and -root.CFrame.RightVector or root.CFrame.RightVector
			local wallHit = findWallHit(root.Position, sideDir, root.CFrame.LookVector, raycastParams)

			if not wallHit then break end

			currentWallNormal = wallHit.Normal
			activeWallNormal = currentWallNormal
			lastWall = wallHit.Instance

			local moveDir
			if animName == "WallrunLeft" then
				moveDir = Vector3.new(0, 1, 0):Cross(currentWallNormal).Unit
			else
				moveDir = currentWallNormal:Cross(Vector3.new(0, 1, 0)).Unit
			end

			if moveDir:Dot(root.CFrame.LookVector) < 0 then
				moveDir = -moveDir
			end

			local yVel = 0
			if elapsed > GRAVITY_ARC_START then
				yVel = -((elapsed - GRAVITY_ARC_START) * GRAVITY_STRENGTH)
			end

			velocity.Velocity = (moveDir * WALL_RUN_SPEED) + Vector3.new(0, yVel, 0)
			velocity.Velocity -= currentWallNormal * 2

			local tiltAmount = (animName == "WallrunLeft") and -15 or 15
			root.CFrame = CFrame.lookAt(root.Position, root.Position + moveDir) * CFrame.Angles(0, 0, math.rad(tiltAmount))

			if yVel < -10 and workspace:Raycast(root.Position, Vector3.new(0, -3.5, 0), raycastParams) then break end
		end

		if isWallRunning and wallRunToken == myToken then self:End(character, root, humanoid) end
	end)

	return true
end

function WallRun.ResumeFromRollback(character, payload, wallRunData)
	if typeof(wallRunData) ~= "table" or wallRunData.Kind ~= "BaseWallRun" then
		return false
	end

	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return false
	end

	if rollbackWallRunConnection then
		rollbackWallRunConnection:Disconnect()
		rollbackWallRunConnection = nil
	end
	local myToken = nextWallRunToken()

	local moveDir = wallRunData.MoveDir
	if typeof(moveDir) ~= "Vector3" or moveDir.Magnitude < 1e-4 then
		return false
	end
	moveDir = moveDir.Unit

	local elapsed = 0
	local tickDt = (Network and Network.TICK_DT) or (1 / 30)
	if typeof(payload.sourceTick) == "number" and typeof(wallRunData.StartTick) == "number" then
		elapsed = math.max(0, (payload.sourceTick - wallRunData.StartTick) * tickDt)
	elseif typeof(payload.serverTick) == "number" and typeof(wallRunData.StartTick) == "number" then
		elapsed = math.max(0, (payload.serverTick - wallRunData.StartTick) * tickDt)
	end

	local endTick = wallRunData.EndTick
	if typeof(endTick) == "number" and typeof(payload.sourceTick) == "number" and payload.sourceTick >= endTick then
		return false
	end

	local speed = wallRunData.Speed or WALL_RUN_SPEED
	local gravityStart = wallRunData.GravityArcStart or GRAVITY_ARC_START
	local gravityStrength = wallRunData.GravityStrength or GRAVITY_STRENGTH
	local maxDuration = wallRunData.MaxWallRunTime or 1.8
	if elapsed >= maxDuration then
		return false
	end

	root.CFrame = CFrame.lookAt(root.Position, root.Position + moveDir)

	isWallRunning = true
	activeWallNormal = wallRunData.WallNormal
	wallRunStartedAt = os.clock() - elapsed
	humanoid.AutoRotate = false
	setStatus(true)

	FXManager.Play("WallRunFX", character, { Type = "Start" })

	local linearVelocity, bodyVelocity = createWallRunForce(root)

	local animName = (wallRunData.Side == "Left") and "WallrunLeft" or "WallrunRight"
	local animObj = ReplicatedStorage.Animations:FindFirstChild(animName)
	stopWallRunAnimatorTracks(character, 0)
	if animObj then
		local animHandler = AnimationHandler.GetShared()
		animHandler:LoadAnimation(animObj)
		animHandler:PlayAnimation(animName)
	end
	restoredWallRunTrack = playWallRunAnimatorTrack(character, animName, 0.05, elapsed)

	local raycastParams = RaycastParams.new()
	raycastParams.FilterDescendantsInstances = { character }
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude

	local wallNormal = wallRunData.WallNormal
	local wallSideDir = Vector3.zero
	if typeof(wallNormal) == "Vector3" and wallNormal.Magnitude > 1e-4 then
		wallSideDir = -wallNormal.Unit
	end

	local function applyRestoredVelocity()
		local yVel = 0
		if elapsed > gravityStart then
			yVel = -((elapsed - gravityStart) * gravityStrength)
		end

		local wallPush = Vector3.zero
		if typeof(wallNormal) == "Vector3" and wallNormal.Magnitude > 1e-4 then
			wallPush = wallNormal.Unit * -2
		end

		local velocity = (moveDir * speed) + Vector3.new(0, yVel, 0) + wallPush
		if linearVelocity and linearVelocity.Parent then
			linearVelocity.VectorVelocity = velocity
		end
		if bodyVelocity and bodyVelocity.Parent then
			bodyVelocity.Velocity = velocity
		end
		root.AssemblyLinearVelocity = velocity
		root.CFrame = root.CFrame:Lerp(CFrame.lookAt(root.Position, root.Position + moveDir), 0.85)
		return yVel
	end

	applyRestoredVelocity()

	rollbackWallRunConnection = RunService.Heartbeat:Connect(function(dt)
		if wallRunToken ~= myToken then
			if rollbackWallRunConnection then
				rollbackWallRunConnection:Disconnect()
				rollbackWallRunConnection = nil
			end
			return
		end

		if not root.Parent or not isWallRunning then
			stopLocalWallRun(character, root, humanoid, false)
			return
		end

		elapsed += dt
		if elapsed >= maxDuration then
			stopLocalWallRun(character, root, humanoid, true)
			return
		end

		local yVel = applyRestoredVelocity()
		if wallSideDir.Magnitude > 1e-4 then
			local wallHit = findWallHit(root.Position, wallSideDir, moveDir, raycastParams)
			if not wallHit then
				stopLocalWallRun(character, root, humanoid, true)
				return
			end
			wallNormal = wallHit.Normal
			activeWallNormal = wallNormal
			wallSideDir = -wallNormal.Unit
		end

		if yVel < -10 and workspace:Raycast(root.Position, Vector3.new(0, -3.5, 0), raycastParams) then
			stopLocalWallRun(character, root, humanoid, true)
			return
		end
	end)

	return true
end

function WallRun.CancelRollbackRestore(character)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	stopLocalWallRun(character, root, humanoid, false)
end

return WallRun
