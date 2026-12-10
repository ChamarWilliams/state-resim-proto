ForceDash = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local Network = require(game.Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.client)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local CombatLockService = require(ReplicatedStorage.Shared.combat.CombatLockService)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)

local FORCE_DASH_COOLDOWN = 0.8

local function HasState(name)
	return StateManager:GetClientState(name) ~= nil
end

local function startForceDashCooldown()
	Cooldowns:StartCooldown("ForceDash", FORCE_DASH_COOLDOWN)
end

function ForceDash.Start(_, character, currentTick)
	if Cooldowns:IsOnCooldown("ForceDash") or HasState("Dashing") then return end
	if not character then return end

	if HasState("Knocked")
		or HasState("DeathBlowState")
		or HasState("BlockBroken")
		or HasState("Ragdoll") then
		return
	end

	if CombatLockService:BlocksNewActions() then
		if not HasState("Cool") then
			return
		end
	end

	if (character:GetAttribute("DashCount") or 0) < 1 then
		print("No Charges Avialable")
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local CurrentCamera = workspace.CurrentCamera
	local Finished = false
	local Angle = 180
	local Direction = "Back"

	if UserInputService:IsKeyDown(Enum.KeyCode.A) then
		Angle = 90
		Direction = "Left"
	elseif UserInputService:IsKeyDown(Enum.KeyCode.D) then
		Angle = -90
		Direction = "Right"
	elseif UserInputService:IsKeyDown(Enum.KeyCode.W) then
		Angle = 0
		Direction = "Front"
	elseif UserInputService:IsKeyDown(Enum.KeyCode.S) then
		Angle = 180
		Direction = "Back"
	end

	StateManager:SetClientState("Dashing", true)
	StateManager:SetClientState("NoLean", true)

	Network:SendAction("Movement", "Dash", {
		Category = "dash",
		Style = "forceDash",
		tick = currentTick,
		direction = Direction,
		angle = Angle,
		cameraLook = CurrentCamera.CFrame.LookVector
	})

	local animName = Direction .. "Dash"
	local AnimHandler = AnimationHandler.GetShared()
	local animObj = ReplicatedStorage.Animations:FindFirstChild(animName)

	if animObj then
		AnimHandler:LoadAnimation(animObj)
		local track = AnimHandler:PlayAnimation(animName)
		if track then
			track.Priority = Enum.AnimationPriority.Action3
		end
	end

	FXManager.Play("ForceDashFX", character, { Type = "Normal", Angle = Angle })

	task.spawn(function()
		while not Finished do
			root.CFrame = CFrame.new(
				root.Position,
				root.Position + CurrentCamera.CFrame.LookVector * Vector3.new(1, 0, 1)
			)
			RunService.Heartbeat:Wait()
		end
	end)

	local rolltime = 0.2
	local rolldistance = 18
	local dashInterrupted = false

	task.spawn(function()
		while task.wait() do
			if dashInterrupted then return end
			if HasState("Knocked")
				or HasState("DeathBlowState")
				or HasState("BlockBroken")
				or HasState("Stun")
				or HasState("Stunned")
				or HasState("Ragdoll")
				or HasState("Blocking")
				or CombatLockService:ShouldForceCancel() then
				dashInterrupted = true
				AnimHandler:StopAnimation(animName)
				return
			end
		end
	end)

	local startTime = os.clock()
	local lastTime = startTime

	while os.clock() - startTime < rolltime do
		if dashInterrupted then break end

		local now = os.clock()
		local step = now - lastTime
		lastTime = now

		local elapsed = now - startTime
		local alpha = math.clamp(elapsed / rolltime, 0, 1)
		local makequad = 1.5 - (1 * alpha)

		local lookVector = (root.CFrame * CFrame.Angles(0, math.rad(Angle), 0)).LookVector
		local distance = rolldistance * makequad * (step / rolltime)
		local offset = lookVector * Vector3.new(1, 0, 1) * distance

		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { character, workspace.Debris }
		params.FilterType = Enum.RaycastFilterType.Exclude

		local hit = workspace:Raycast(root.Position, offset, params)
		if not hit then
			root.CFrame = root.CFrame + offset
		end

		RunService.Heartbeat:Wait()
	end

	dashInterrupted = true
	Finished = true

	task.delay(0.2, function()
		StateManager:SetClientState("Dashing", nil)
		StateManager:SetClientState("NoLean", nil)
	end)

	startForceDashCooldown()
end

return ForceDash
