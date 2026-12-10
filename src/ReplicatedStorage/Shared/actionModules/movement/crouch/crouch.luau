--!strict

local Crouch = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Player = Players.LocalPlayer

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local Network = require(Player.PlayerScripts.Client.services.NetworkService.client)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local CombatLockService = require(ReplicatedStorage.Shared.combat.CombatLockService)
local AnimStack = require(ReplicatedStorage.Shared.animationHandler.AnimStack)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local isCrouching = false
local slideConnection = nil
local slideInterruptConnection = nil
local slideToken = 0
local restoredSlideTrack = nil
local CROUCH_CONFIG = GameConfig.Movement.Crouch
local SLIDE_CONFIG = GameConfig.Movement.Slide
local SLIDE_COOLDOWN = GameConfig.Cooldowns.Slide
local FLAT_VELOCITY_CAP = SLIDE_CONFIG.ClientFlatVelocityCap
local NEUTRAL_FRICTION = SLIDE_CONFIG.ClientNeutralFriction
local GRAVITY_STRENGTH = SLIDE_CONFIG.ClientGravityStrength
local TURN_FRICTION_PENALTY = SLIDE_CONFIG.ClientTurnFrictionPenalty

local CROUCH_ANIMS = {
	Priority = CROUCH_CONFIG.AnimationPriority,
	idle = ReplicatedStorage.Animations.CrouchIdle.AnimationId,
	walk = ReplicatedStorage.Animations.CrouchWalk.AnimationId,
	run = ReplicatedStorage.Animations.CrouchWalk.AnimationId
}

local function HasState(name)
	return StateManager:GetClientState(name) ~= nil
end

local function ShouldInterrupt()
	return HasState("Knocked")
		or HasState("DeathBlowState")
		or HasState("BlockBroken")
		or HasState("Stun")
		or HasState("Stunned")
		or HasState("Ragdoll")
		or HasState("Dashing")
		or HasState("SpawnProtected")
		or CombatLockService:ShouldForceCancel()
end

local function nextSlideToken()
	slideToken += 1
	return slideToken
end

local function startSlideCooldown()
	Cooldowns:StartCooldown("Slide", SLIDE_COOLDOWN)
end

local function stopSlideTrack(character)
	AnimationHandler.GetShared():StopAnimation("SlideLoop")
	if restoredSlideTrack then
		restoredSlideTrack:Stop(0.08)
		restoredSlideTrack = nil
	end

	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local slideAnim = ReplicatedStorage.Animations:FindFirstChild("SlideLoop")
	local slideId = slideAnim and slideAnim.AnimationId
	if not animator or not slideId then return end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		local ok, animation = pcall(function()
			return track.Animation
		end)
		if ok and animation and animation.AnimationId == slideId then
			track:Stop(0.08)
		end
	end
end

local function playSlideTrack(character, elapsed)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local slideAnim = ReplicatedStorage.Animations:FindFirstChild("SlideLoop")
	if not animator or not slideAnim then return nil end

	local ok, track = pcall(function()
		return animator:LoadAnimation(slideAnim)
	end)
	if not ok or not track then return nil end

	track.Priority = Enum.AnimationPriority.Action2
	track.Looped = true
	track:Play(0.05)
	track.TimePosition = math.max(0, elapsed or 0)
	track:AdjustSpeed(1)
	return track
end

local function clearSlideRuntime(character, root)
	nextSlideToken()
	if slideConnection then
		slideConnection:Disconnect()
		slideConnection = nil
	end
	if slideInterruptConnection then
		slideInterruptConnection:Disconnect()
		slideInterruptConnection = nil
	end

	if root then
		local align = root:FindFirstChild("SlideAlign")
		if align then align:Destroy() end
	end

	stopSlideTrack(character)
	StateManager:SetClientState("Sliding", nil)
	StateManager:SetClientState("Action", nil)
	StateManager:SetClientState("Locked", nil)
	StateManager:SetClientState("NoLean", nil)
end

local function ensureSlideAlign(root)
	local align = root:FindFirstChild("SlideAlign") or Instance.new("AlignOrientation")
	align.Name = "SlideAlign"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = root:FindFirstChild("RootAttachment") or Instance.new("Attachment", root)
	align.RigidityEnabled = true
	align.Parent = root
	return align
end

function Crouch.Start(_, character, currentTick)
	local root = character:FindFirstChild("HumanoidRootPart")
	if character:GetAttribute("SpawnProtected") == true then return end
	if not root or ShouldInterrupt() then return end

	if StateManager:GetClientState("Action") and not StateManager:GetClientState("Sliding") then return end

	local isSprinting = StateManager:GetClientState("Sprinting")
	local isMovingForward = UserInputService:IsKeyDown(Enum.KeyCode.W)

	local InputHandler = require(game.Players.LocalPlayer.PlayerScripts.Client.input.inputs)
	local ActiveRunModule = InputHandler:GetModule("Run")

	if not isCrouching then
		if isSprinting then
			if ActiveRunModule and ActiveRunModule.Stop then
				ActiveRunModule.Stop(ActiveRunModule, character, nil, nil, currentTick)
			end

			if isMovingForward then
				local rayParams = RaycastParams.new()
				rayParams.FilterDescendantsInstances = {character, workspace.Debris}
				rayParams.FilterType = Enum.RaycastFilterType.Exclude
				local floorHit = workspace:Raycast(root.Position, Vector3.new(0, -7, 0), rayParams)

				if floorHit then
					local slopeCheck = root.CFrame.LookVector:Dot(floorHit.Normal)
					if slopeCheck > -0.05 and not Cooldowns:IsOnCooldown("Slide") and not HasState("Sliding") then
						Crouch.StartSlide(character, root)
						return
					end
				end
			end
		end
		Crouch.StartCrouch(character)
	else
		Crouch.EndCrouch(character)
	end
end

function Crouch.StartSlide(character, root)
	clearSlideRuntime(character, root)
	local myToken = nextSlideToken()
	local animHandler = AnimationHandler.GetShared()
	local slideInterrupted = false

	StateManager:SetClientState("Sliding", true)
	StateManager:SetClientState("Action", true)
	StateManager:SetClientState("Locked", true)
	FXManager.Play("CrouchFX", character, { Type = "Slide" })

	Network:SendAction("Movement", "SlideStart", { Category = "crouch", startPos = root.Position, timestamp = tick() })
	animHandler:LoadAnimation(ReplicatedStorage.Animations.SlideLoop)
	animHandler:PlayAnimation("SlideLoop")

	local align = ensureSlideAlign(root)

	slideInterruptConnection = RunService.Heartbeat:Connect(function()
		if slideInterrupted or slideToken ~= myToken then
			if slideInterruptConnection then
				slideInterruptConnection:Disconnect()
				slideInterruptConnection = nil
			end
			return
		end
		if ShouldInterrupt() or HasState("Sprinting") or HasState("Blocking") then
			slideInterrupted = true
			Crouch.EndSlide(character, root)
			return
		end
	end)

	local velocity = FLAT_VELOCITY_CAP
	slideConnection = RunService.Heartbeat:Connect(function()
		if not root or not root.Parent or slideInterrupted then
			if slideConnection then
				slideConnection:Disconnect()
				slideConnection = nil
			end
			return
		end
		if slideToken ~= myToken then return end

		if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
			if slideConnection then
				slideConnection:Disconnect()
				slideConnection = nil
			end
			slideInterrupted = true
			Crouch.PerformSlideJump(character, root, velocity)
			return
		end

		local rayParams = RaycastParams.new()
		rayParams.FilterDescendantsInstances = {character, workspace.Debris}
		rayParams.FilterType = Enum.RaycastFilterType.Exclude

		local floorHit = workspace:Raycast(root.Position, Vector3.new(0, -15, 0), rayParams)
		local wallHit = workspace:Raycast(root.Position, root.CFrame.LookVector * 2.5, rayParams)

		if not floorHit or wallHit then
			if slideConnection then
				slideConnection:Disconnect()
				slideConnection = nil
			end
			slideInterrupted = true
			Crouch.EndSlide(character, root)
			return
		end

		local floorNormal = floorHit.Normal
		local lookDir = root.CFrame.LookVector

		local downhillDir = (Vector3.new(0, -1, 0) - (Vector3.new(0, -1, 0):Dot(floorNormal) * floorNormal)).Unit
		local lookDownhillDot = lookDir:Dot(downhillDir)
		local steepness = 1 - floorNormal.Y 

		if steepness > 0.015 then
			if lookDownhillDot > 0.3 then
				local pull = lookDownhillDot * steepness * GRAVITY_STRENGTH
				velocity = velocity + pull
			else
				local uphillResistance = math.abs(lookDownhillDot) * steepness * 0.8
				velocity = velocity - uphillResistance
				velocity = velocity * TURN_FRICTION_PENALTY
			end
		else
			velocity = velocity * NEUTRAL_FRICTION
		end

		if (velocity < 0.3 and steepness <= 0.015) or (lookDownhillDot < 0 and velocity < 0.4) then
			if slideConnection then
				slideConnection:Disconnect()
				slideConnection = nil
			end
			slideInterrupted = true
			Crouch.EndSlide(character, root)
			return
		end

		local right = root.CFrame.RightVector
		local forward = right:Cross(floorNormal).Unit

		align.CFrame = CFrame.fromMatrix(Vector3.zero, right, floorNormal, -forward)
		root.CFrame = root.CFrame + (forward * -velocity)
	end)
end

function Crouch.StartCrouch(character)
	if isCrouching then return end
	isCrouching = true

	AnimStack.Push(character, "CrouchState", CROUCH_ANIMS)
	print("Push to stack")

	FXManager.Play("CrouchFX", character, { Type = "Crouch" })
	SpeedService:AddModifier(character, "Crouching", "Mult", CROUCH_CONFIG.SpeedMultiplier)
	StateManager:SetClientState("Crouching", true)
	Network:SendAction("Movement", "CrouchStart", { Category = "crouch" })

	task.spawn(function()
		while isCrouching do
			if ShouldInterrupt() or HasState("Sprinting") or HasState("Blocking") then
				Crouch.EndCrouch(character)
				return
			end
			RunService.Heartbeat:Wait()
		end
	end)
end

function Crouch.EndSlide(character, root)
	clearSlideRuntime(character, root)

	Network:SendAction("Movement", "SlideEnd", { Category = "crouch" })
	startSlideCooldown()
end

function Crouch.EndCrouch(character)
	if not isCrouching then return end
	isCrouching = false

	print("Pop from stack")

	AnimStack.Pop(character, "CrouchState")

	SpeedService:RemoveModifier(character, "Crouching")
	StateManager:SetClientState("Crouching", nil)
	Network:SendAction("Movement", "CrouchEnd", { Category = "crouch" })

	task.defer(function()
		if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) and not ShouldInterrupt() then
			local InputHandler = require(game.Players.LocalPlayer.PlayerScripts.Client.input.inputs)
			local RunMod = InputHandler:GetModule("Run")
			if RunMod and RunMod.Start then
				RunMod.Start(RunMod, character, nil, nil, tick())
			end
		end
	end)
end

function Crouch.Stop(_, character)
	if StateManager:GetClientState("Crouching") then
		Crouch.EndCrouch(character)
	end
end

function Crouch.PerformSlideJump(character, root, slideVelocity)
	local hum = character:FindFirstChildOfClass("Humanoid")
	local animHandler = AnimationHandler.GetShared()

	animHandler:StopAnimation("SlideLoop")
	stopSlideTrack(character)

	clearSlideRuntime(character, root)

	local jumpAnim = ReplicatedStorage.Animations:FindFirstChild("SlideJump")
	if jumpAnim then
		animHandler:LoadAnimation(jumpAnim, {"JumpEvent"})
		animHandler:PlayAnimation("SlideJump")
	end

	animHandler:ConnectToMarker("SlideJump", "JumpEvent", function()
		if not root or not root.Parent or not hum then return end

		FXManager.Play("CrouchFX", character, { Type = "SlideJump" })

		local boost = math.clamp(slideVelocity, 1.2, 3.5)
		local jumpVelocity = (root.CFrame.LookVector * (55 * boost)) + Vector3.new(0, 60, 0)

		root.CFrame = root.CFrame * CFrame.new(0, 0.1, 0)
		root.AssemblyLinearVelocity = jumpVelocity

		Network:SendAction("Movement", "SlideJump", { 
			Category = "crouch", 
			velocity = jumpVelocity, 
			timestamp = tick() 
		})
	end)

	StateManager:SetClientState("Sliding", nil)
	StateManager:SetClientState("Action", nil)
	StateManager:SetClientState("Locked", nil)

	startSlideCooldown()
end

function Crouch.ApplyCrouchFromRollback(character, active)
	isCrouching = active == true
	if active then
		AnimStack.Push(character, "CrouchState", CROUCH_ANIMS)
		SpeedService:AddModifier(character, "Crouching", "Mult", CROUCH_CONFIG.SpeedMultiplier)
		StateManager:SetClientState("Crouching", true)
	else
		AnimStack.Pop(character, "CrouchState")
		SpeedService:RemoveModifier(character, "Crouching")
		StateManager:SetClientState("Crouching", nil)
	end
end

function Crouch.CancelRollbackRestore(character)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	clearSlideRuntime(character, root)
end

function Crouch.ResumeSlideFromRollback(character, payload, slideData)
	if typeof(slideData) ~= "table" or slideData.Kind ~= "BaseSlide" then
		return false
	end

	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return false end

	clearSlideRuntime(character, root)
	local myToken = nextSlideToken()

	local tickDt = (Network and Network.TICK_DT) or (1 / 30)
	local elapsed = 0
	if typeof(payload.sourceTick) == "number" and typeof(slideData.StartTick) == "number" then
		elapsed = math.max(0, (payload.sourceTick - slideData.StartTick) * tickDt)
	end

	local maxDuration = slideData.MaxDuration or 10
	if elapsed >= maxDuration then
		return false
	end

	local velocity = slideData.CurrentVelocity or slideData.BaseVelocity or FLAT_VELOCITY_CAP
	StateManager:SetClientState("Sliding", true)
	StateManager:SetClientState("Action", true)
	StateManager:SetClientState("Locked", true)
	StateManager:SetClientState("NoLean", true)
	FXManager.Play("CrouchFX", character, { Type = "Slide" })

	local align = ensureSlideAlign(root)
	restoredSlideTrack = playSlideTrack(character, elapsed)

	local rayParams = RaycastParams.new()
	rayParams.FilterDescendantsInstances = { character, workspace.Debris }
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	slideConnection = RunService.Heartbeat:Connect(function(dt)
		if slideToken ~= myToken then return end
		if not root.Parent or ShouldInterrupt() or HasState("Sprinting") or HasState("Blocking") then
			Crouch.EndSlide(character, root)
			return
		end

		elapsed += dt
		if elapsed >= maxDuration then
			Crouch.EndSlide(character, root)
			return
		end

		if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
			Crouch.PerformSlideJump(character, root, velocity)
			return
		end

		local floorHit = workspace:Raycast(root.Position, Vector3.new(0, -15, 0), rayParams)
		local wallHit = workspace:Raycast(root.Position, root.CFrame.LookVector * 2.5, rayParams)
		if not floorHit or wallHit then
			Crouch.EndSlide(character, root)
			return
		end

		local floorNormal = floorHit.Normal
		local lookDir = root.CFrame.LookVector
		local downhillDir = (Vector3.new(0, -1, 0) - (Vector3.new(0, -1, 0):Dot(floorNormal) * floorNormal)).Unit
		local lookDownhillDot = lookDir:Dot(downhillDir)
		local steepness = 1 - floorNormal.Y

		if steepness > 0.015 then
			if lookDownhillDot > 0.3 then
				velocity += lookDownhillDot * steepness * GRAVITY_STRENGTH
			else
				velocity -= math.abs(lookDownhillDot) * steepness * 0.8
				velocity *= TURN_FRICTION_PENALTY
			end
		else
			velocity *= NEUTRAL_FRICTION
		end

		if (velocity < 0.3 and steepness <= 0.015) or (lookDownhillDot < 0 and velocity < 0.4) then
			Crouch.EndSlide(character, root)
			return
		end

		local right = root.CFrame.RightVector
		local forward = right:Cross(floorNormal).Unit
		align.CFrame = CFrame.fromMatrix(Vector3.zero, right, floorNormal, -forward)
		root.CFrame = root.CFrame + (forward * -velocity)
	end)

	return true
end

return Crouch
