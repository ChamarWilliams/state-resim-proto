--!strict
--|| Services ||--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

--|| Imports ||--
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local StatsService = require(ServerScriptService.Server.services.stats.stats)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local forceDash = {}
local FORCE_DASH_COOLDOWN = 0.8
local DASH_CONFIG = GameConfig.Movement.Dash

function forceDash.Dash(player: Player, data: any, dashTick: number)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart
	local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid
	if not char or not root or not hum then return end

	local ServerNetwork = require(ServerScriptService.Server.services.NetworkService.server)
	local guid = char:GetAttribute("NPC_GUID") or char.Name

	if StateManager:GetServerState(guid, "Action") then return end
	if Cooldowns:Has(player, "ForceDash") then return false end

	local current = StatsService.GetCurrent(player, "DashCount")
	if current < 1 then return false end
	StatsService.IncrementCurrent(player, "DashCount", -1)
	Cooldowns:Start(player, "ForceDash", FORCE_DASH_COOLDOWN)

	local ROLL_TIME = 0.20
	local ROLL_DISTANCE = 18
	local BASE_SAFETY_BUFFER = 4.0
	local FORWARD_EXTRA_BUFFER = 1.0
	local END_GRACE = 0.12

	local IFRAME_START = DASH_CONFIG.IFrameStartSeconds
	local IFRAME_DURATION = DASH_CONFIG.IFrameDurationSeconds

	local BASE_MAX_LATERAL_DRIFT = 3.0
	local BASE_MAX_VERTICAL_DRIFT = 4.5
	local COLLISION_BACKOFF = 0.15

	local angle = data.angle or 0
	local direction = data.direction or "Back"
	local cameraLook = data.cameraLook or root.CFrame.LookVector

	local flat = Vector3.new(cameraLook.X, 0, cameraLook.Z)
	if flat.Magnitude < 1e-4 then
		flat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	end
	if flat.Magnitude < 1e-4 then
		flat = Vector3.new(0, 0, -1)
	end

	local flatLook = flat.Unit
	local moveDir = (CFrame.new(Vector3.zero, flatLook) * CFrame.Angles(0, math.rad(angle), 0)).LookVector
	if moveDir.Magnitude < 1e-4 then
		moveDir = Vector3.new(0, 0, -1)
	else
		moveDir = moveDir.Unit
	end

	local rtt = (ServerNetwork.GetRTT and ServerNetwork:GetRTT(player)) or player:GetNetworkPing()
	local halfPing = math.clamp((rtt or 0) * 0.5, 0, 0.25)

	local estimatedDashSpeed = ROLL_DISTANCE / ROLL_TIME
	local lagTolerance = (estimatedDashSpeed * halfPing) + BASE_SAFETY_BUFFER
	local maxLateralDrift = BASE_MAX_LATERAL_DRIFT + math.clamp((halfPing * estimatedDashSpeed) * 0.15, 0, 1.2)
	local maxVerticalDrift = BASE_MAX_VERTICAL_DRIFT + math.clamp((halfPing * estimatedDashSpeed) * 0.2, 0, 1.8)

	local startPos = root.Position
	local startTime = os.clock()

	local serverDuration = ROLL_TIME + halfPing + END_GRACE
	local durationTicks = math.ceil(serverDuration / ServerNetwork.TICK_DT)

	local nowTick = ServerNetwork:GetTick()
	local endTick = nowTick + durationTicks

	StateManager:AddState(guid, "Dashing", true, {
		StartTick = nowTick,
		EndTick = endTick,
		Public = true,
		ReplicateToClient = true,
		DodgeImmune = true,
	})
	StateManager:AddState(guid, "Action", true, { StartTick = nowTick, EndTick = endTick, ReplicateToClient = true })
	StateManager:AddState(guid, "NoLean", true, { StartTick = nowTick, EndTick = endTick, ReplicateToClient = true })

	local animName = direction .. "Dash"
	local animObj = ReplicatedStorage:FindFirstChild("Animations")
		and ReplicatedStorage.Animations:FindFirstChild(animName)

	if animObj then
		local animationId

		if animObj:IsA("Animation") then
			animationId = animObj.AnimationId
		else
			local nested = animObj:FindFirstChildWhichIsA("Animation")
			if nested then
				animationId = nested.AnimationId
			end
		end

		if animationId and animationId ~= "" then
			if not string.find(animationId, "rbxassetid://", 1, true) then
				local id = string.match(animationId, "%d+")
				if id then
					animationId = "rbxassetid://" .. id
				end
			end

			local trackId = "ForceDash_" .. tostring(player.UserId)

			ServerNetwork.remotes.AnimationBroadcast:FireAllClients({
				Action = "Play",
				AnimationId = animationId,
				TrackId = trackId,
				Character = char,
				StartServerTime = Workspace:GetServerTimeNow(),
				Speed = 1,
				BaseSpeed = 1,
				Looped = false,
				Priority = Enum.AnimationPriority.Action3,
				TransitionTime = 0.05,
			})
		end
	end

	local iframeStartTick = nowTick + math.max(0, math.floor((IFRAME_START / ServerNetwork.TICK_DT) + 0.5))
	local iframeEndTick = iframeStartTick + math.max(1, math.floor((IFRAME_DURATION / ServerNetwork.TICK_DT) + 0.5))
	StateManager:AddState(guid, "IFrame", true, {
		StartTick = iframeStartTick,
		EndTick = iframeEndTick,
		Public = true,
		ReplicateToClient = true,
	})

	FXManager.Play("ForceDashFX", char, {
		Type = "Force",
		Angle = angle,
		ExcludePlayer = player,
	})

	local cleaned = false
	local lastPos = startPos

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { char, Workspace.Debris }
	rayParams.IgnoreWater = true

	local function cleanup()
		if cleaned then return end
		cleaned = true
		ServerNetwork:RemoveMovementOverride(player, "ForceDash")
		StateManager:AddState(guid, "Dashing", nil)
		StateManager:AddState(guid, "Action", nil)
		StateManager:AddState(guid, "NoLean", nil)
		StateManager:AddState(guid, "IFrame", nil)
	end

	local function makeCF(pos: Vector3)
		local look = Vector3.new(moveDir.X, 0, moveDir.Z)
		if look.Magnitude < 1e-4 then
			look = Vector3.new(0, 0, -1)
		else
			look = look.Unit
		end
		return CFrame.lookAt(pos, pos + look)
	end

	local function clampToLane(pos: Vector3, expectedDist: number): Vector3
		local toPos = pos - startPos

		local forward = toPos:Dot(moveDir)
		if forward < 0 then
			forward = 0
		end

		local maxForward = expectedDist + lagTolerance + FORWARD_EXTRA_BUFFER
		if forward > maxForward then
			forward = expectedDist
		end

		local lanePoint = startPos + moveDir * forward
		local lateralVec = pos - lanePoint

		local vertical = lateralVec.Y
		local horizontalLateral = Vector3.new(lateralVec.X, 0, lateralVec.Z)

		local clampedHorizontal = horizontalLateral
		if horizontalLateral.Magnitude > maxLateralDrift then
			clampedHorizontal = horizontalLateral.Unit * maxLateralDrift
		end

		local clampedVertical = math.clamp(vertical, -maxVerticalDrift, maxVerticalDrift)

		return lanePoint + clampedHorizontal + Vector3.new(0, clampedVertical, 0)
	end

	local function dashValidator(_: number, currentPhysics: { Position: Vector3, Velocity: Vector3 })
		local elapsed = os.clock() - startTime

		if elapsed >= serverDuration then
			cleanup()
			return true
		end

		local pos = currentPhysics.Position

		local delta = pos - lastPos
		if delta.Magnitude > 1e-4 then
			local hit = Workspace:Raycast(lastPos, delta, rayParams)
			if hit then
				local clamped = hit.Position - (delta.Unit * COLLISION_BACKOFF)
				lastPos = clamped
				return false, makeCF(clamped)
			end
		end

		if elapsed <= (ROLL_TIME + END_GRACE) then
			local alpha = math.clamp(elapsed / ROLL_TIME, 0, 1)
			local integralAlpha = (1.5 * alpha) - (0.5 * alpha * alpha)
			local expectedDist = ROLL_DISTANCE * integralAlpha

			local clampedPos = clampToLane(pos, expectedDist)

			if (clampedPos - pos).Magnitude > 0.05 then
				lastPos = clampedPos
				return false, makeCF(clampedPos)
			end
		end

		lastPos = pos
		return true
	end

	ServerNetwork:RegisterMovementOverride(player, {
		Name = "ForceDash",
		Fn = dashValidator,
		SuppressCorrection = true,
		RefreshApprovedPosition = true,
	})
end

return forceDash
