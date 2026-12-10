local Dash = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local Network = require(game.Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.client)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local CombatLockService = require(ReplicatedStorage.Shared.combat.CombatLockService)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local DASH_CONFIG = GameConfig.Movement.Dash
local DASH_COOLDOWN = GameConfig.Cooldowns.Dash
local DASH_CLIENT_TOKEN = 0
local activeDashConnection: RBXScriptConnection? = nil

local function HasState(name)
	return StateManager:GetClientState(name) ~= nil
end

local function stopDashClientStates()
	StateManager:SetClientState("Dashing", nil)
	StateManager:SetClientState("NoLean", nil)
end

local function startDashCooldown()
	Cooldowns:StartCooldown("Dash", DASH_COOLDOWN)
end

local function getDashDistanceAt(elapsedTime: number, rollTime: number, rollDistance: number): number
	local alpha = math.clamp(elapsedTime / rollTime, 0, 1)
	local integralAlpha = (1.5 * alpha) - (0.5 * alpha * alpha)
	return rollDistance * integralAlpha
end

local function getFlatDirectionFromAngle(root: BasePart, angle: number): Vector3
	local lookVector = (root.CFrame * CFrame.Angles(0, math.rad(angle), 0)).LookVector
	local flat = lookVector * Vector3.new(1, 0, 1)
	if flat.Magnitude < 1e-4 then
		return Vector3.new(0, 0, -1)
	end
	return flat.Unit
end

local function playDashAnimation(direction: string, elapsedTime: number?)
	local animName = direction .. "Roll"
	local animHandler = AnimationHandler.GetShared()
	local animObj = ReplicatedStorage.Animations:FindFirstChild(animName)

	if not animObj then
		return animName, nil
	end

	animHandler:LoadAnimation(animObj)
	local track = animHandler:PlayAnimation(animName)
	if track then
		track.Priority = Enum.AnimationPriority.Action3
		if elapsedTime and elapsedTime > 0 then
			task.spawn(function()
				local startedAt = os.clock()
				while track.Length == 0 and os.clock() - startedAt < 1 do
					RunService.Heartbeat:Wait()
				end
				if track.Length > 0 then
					track.TimePosition = math.clamp(elapsedTime, 0, track.Length)
				end
			end)
		end
	end

	return animName, track
end

local function beginDashRuntime(character: Model, config: {
	angle: number,
	direction: string,
	moveDir: Vector3?,
	rollTime: number,
	rollDistance: number,
	elapsedTime: number,
	playFx: boolean?,
	playAnimation: boolean?,
	})
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end

	DASH_CLIENT_TOKEN += 1
	local dashToken = DASH_CLIENT_TOKEN
	if activeDashConnection then
		activeDashConnection:Disconnect()
		activeDashConnection = nil
	end

	StateManager:SetClientState("Dashing", true)
	StateManager:SetClientState("NoLean", true)

	local angle = config.angle
	local direction = config.direction
	local rollTime = config.rollTime
	local rollDistance = config.rollDistance
	local elapsedTime = math.clamp(config.elapsedTime or 0, 0, rollTime)
	local lastDistance = getDashDistanceAt(elapsedTime, rollTime, rollDistance)
	local fixedMoveDir = config.moveDir
	if fixedMoveDir and fixedMoveDir.Magnitude > 1e-4 then
		fixedMoveDir = Vector3.new(fixedMoveDir.X, 0, fixedMoveDir.Z).Unit
	else
		fixedMoveDir = nil
	end

	local currentCamera = workspace.CurrentCamera
	local animName
	if config.playAnimation ~= false then
		animName = playDashAnimation(direction, elapsedTime)
	end

	if config.playFx ~= false then
		FXManager.Play("DashFX", character, { Type = "Normal", Angle = angle })
	end

	local params = RaycastParams.new()
	local filter = { character }
	local debris = workspace:FindFirstChild("Debris")
	if debris then
		table.insert(filter, debris)
	end
	params.FilterDescendantsInstances = filter
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true

	local function finishDash(clearDelay: number?)
		if dashToken ~= DASH_CLIENT_TOKEN then return end
		if activeDashConnection then
			activeDashConnection:Disconnect()
			activeDashConnection = nil
		end

		task.delay(clearDelay or 0.2, function()
			if dashToken == DASH_CLIENT_TOKEN then
				stopDashClientStates()
			end
		end)

		startDashCooldown()
	end

	activeDashConnection = RunService.Heartbeat:Connect(function(dt)
		if dashToken ~= DASH_CLIENT_TOKEN or not HasState("Dashing") then
			finishDash(0)
			return
		end

		if HasState("Knocked")
			or HasState("DeathBlowState")
			or HasState("BlockBroken")
			or HasState("Stun")
			or HasState("Stunned")
			or HasState("Ragdoll")
			or HasState("Blocking")
			or HasState("SpawnProtected")
			or CombatLockService:ShouldForceCancel() then
			if animName then
				AnimationHandler.GetShared():StopAnimation(animName)
			end
			Dash.CancelLocalDash()
			return
		end

		elapsedTime += dt
		if elapsedTime >= rollTime then
			finishDash(0.2)
			return
		end

		local moveDir = fixedMoveDir
		if not moveDir then
			local cameraLook = currentCamera.CFrame.LookVector * Vector3.new(1, 0, 1)
			if cameraLook.Magnitude > 1e-4 then
				root.CFrame = CFrame.new(root.Position, root.Position + cameraLook)
			end
			moveDir = getFlatDirectionFromAngle(root, angle)
		else
			root.CFrame = CFrame.lookAt(root.Position, root.Position + moveDir)
		end

		local nextDistance = getDashDistanceAt(elapsedTime, rollTime, rollDistance)
		local deltaDistance = math.max(0, nextDistance - lastDistance)
		lastDistance = nextDistance
		if deltaDistance <= 0 then return end

		local offset = moveDir * deltaDistance
		local hit = workspace:Raycast(root.Position, offset, params)
		if not hit then
			root.CFrame += offset
		else
			finishDash(0)
		end
	end)
end

function Dash.CancelLocalDash()
	DASH_CLIENT_TOKEN += 1
	if activeDashConnection then
		activeDashConnection:Disconnect()
		activeDashConnection = nil
	end
	stopDashClientStates()
	startDashCooldown()
end

function Dash.ResumeFromRollback(character: Model, payload: any, dashData: any)
	if not character or typeof(dashData) ~= "table" then return false end

	local rollTime = dashData.RollTime or DASH_CONFIG.RollTimeSeconds
	local rollDistance = dashData.RollDistance or DASH_CONFIG.RollDistance
	local elapsedTime = 0

	if typeof(dashData.StartTick) == "number" and typeof(payload.sourceTick) == "number" then
		elapsedTime = math.max(0, (payload.sourceTick - dashData.StartTick) * Network.TICK_DT)
	elseif typeof(dashData.StartTick) == "number" and typeof(payload.serverTick) == "number" then
		elapsedTime = math.max(0, (payload.serverTick - dashData.StartTick) * Network.TICK_DT)
	end

	if elapsedTime >= rollTime then
		return false
	end

	beginDashRuntime(character, {
		angle = dashData.Angle or 180,
		direction = dashData.Direction or "Back",
		moveDir = dashData.MoveDir,
		rollTime = rollTime,
		rollDistance = rollDistance,
		elapsedTime = elapsedTime,
		playFx = false,
		playAnimation = false,
	})

	return true
end

function Dash.Start(_, character, currentTick)
	if Cooldowns:IsOnCooldown("Dash") or HasState("Dashing") then return end
	if not character then return end

	if HasState("Knocked")
		or HasState("DeathBlowState")
		or HasState("BlockBroken")
		or HasState("Ragdoll")
		or HasState("SpawnProtected")
		or character:GetAttribute("SpawnProtected") == true then
		return
	end

	if CombatLockService:BlocksNewActions() and not HasState("Cool") then
		return
	end

	if (character:GetAttribute("DashCount") or 0) < 1 then
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local currentCamera = workspace.CurrentCamera
	local angle = 180
	local direction = "Back"

	if UserInputService:IsKeyDown(Enum.KeyCode.A) then
		angle = 90
		direction = "Left"
	elseif UserInputService:IsKeyDown(Enum.KeyCode.D) then
		angle = -90
		direction = "Right"
	elseif UserInputService:IsKeyDown(Enum.KeyCode.W) then
		angle = 0
		direction = "Front"
	elseif UserInputService:IsKeyDown(Enum.KeyCode.S) then
		angle = 180
		direction = "Back"
	end

	Network:SendAction("Movement", "Dash", {
		Category = "dash",
		tick = currentTick or Network:GetTick(),
		direction = direction,
		angle = angle,
		cameraLook = currentCamera.CFrame.LookVector,
	})

	beginDashRuntime(character, {
		angle = angle,
		direction = direction,
		moveDir = nil,
		rollTime = DASH_CONFIG.RollTimeSeconds,
		rollDistance = DASH_CONFIG.RollDistance,
		elapsedTime = 0,
		playFx = true,
		playAnimation = true,
	})
end

return Dash
