local defaultConfigModule = script:FindFirstChild("DefaultConfig") or script.Parent:FindFirstChild("DefaultConfig")

assert(defaultConfigModule, "StateValidator could not find DefaultConfig")

local DefaultConfig = require(defaultConfigModule)

local StateValidator = {}
StateValidator.__index = StateValidator

local function mergeConfig(overrides)
	local config = table.clone(DefaultConfig)

	if overrides then
		for key, value in overrides do
			config[key] = value
		end
	end

	return config
end

local function horizontalMagnitude(vector: Vector3): number
	return Vector3.new(vector.X, 0, vector.Z).Magnitude
end

local function pushViolation(violations, scoreRef, code, message, severity, details)
	table.insert(violations, {
		code = code,
		message = message,
		severity = severity,
		details = details,
	})

	scoreRef.value += severity
end

function StateValidator.new(config)
	local self = setmetatable({}, StateValidator)
	self.config = mergeConfig(config)
	return self
end

function StateValidator:capture(character: Model, timestamp: number)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")

	assert(humanoid, "StateValidator:capture expected a Humanoid")
	assert(rootPart and rootPart:IsA("BasePart"), "StateValidator:capture expected a HumanoidRootPart")

	local state = humanoid:GetState()
	local velocity = rootPart.AssemblyLinearVelocity
	local floorMaterial = humanoid.FloorMaterial

	return {
		timestamp = timestamp,
		position = rootPart.Position,
		velocity = velocity,
		moveDirection = humanoid.MoveDirection,
		floorMaterial = floorMaterial,
		state = state,
		health = humanoid.Health,
		walkSpeed = humanoid.WalkSpeed,
		jumpPower = humanoid.JumpPower,
		isGrounded = floorMaterial ~= Enum.Material.Air,
	}
end

function StateValidator:isCharacterMovementBlocked(character: Model): boolean
	local config = self.config

	if config.stunnedAttribute and character:GetAttribute(config.stunnedAttribute) then
		return true
	end

	if config.blockedAttribute and character:GetAttribute(config.blockedAttribute) then
		return true
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return true
	end

	return false
end

function StateValidator:getStateInfoFromSnapshot(snapshot, previousStateName)
	local config = self.config
	local horizontalSpeed = horizontalMagnitude(snapshot.velocity)
	local verticalSpeed = snapshot.velocity.Y
	local state = snapshot.state
	local isGrounded = snapshot.isGrounded

	local hasMoveInput = snapshot.moveDirection.Magnitude > config.moveDirectionThreshold
	local hasHorizontalMotion = horizontalSpeed > config.horizontalMovementThreshold
	local isMoving = hasMoveInput or hasHorizontalMotion

	local isJumping = config.allowJump and (
		state == Enum.HumanoidStateType.Jumping
			or (not isGrounded and verticalSpeed > config.jumpVelocityGrace)
	)

	local isFalling = config.allowFall and (
		state == Enum.HumanoidStateType.Freefall
			or (not isGrounded and verticalSpeed < -config.verticalMovementThreshold)
	)

	local isRising = not isGrounded and verticalSpeed > config.verticalMovementThreshold

	local isClimbing = config.allowClimb and (
		state == Enum.HumanoidStateType.Climbing
			and math.abs(verticalSpeed) >= config.climbSpeedThreshold
	)

	local isWalking = false
	local isRunning = false

	if isGrounded and isMoving and not isClimbing then
		if previousStateName == "Run" then
			isRunning = config.allowRun and horizontalSpeed >= config.runStopSpeed
		else
			isRunning = config.allowRun and horizontalSpeed >= config.runStartSpeed
		end

		if not isRunning then
			if previousStateName == "Walk" then
				isWalking = horizontalSpeed >= config.walkStopSpeed
			else
				isWalking = horizontalSpeed >= config.walkStartSpeed
			end
		end
	end

	local isIdle = isGrounded and not isMoving and math.abs(verticalSpeed) <= config.groundedYVelocitySlack

	local locomotionState = "Unknown"

	if isClimbing then
		locomotionState = "Climb"
	elseif isJumping then
		locomotionState = "Jump"
	elseif isFalling then
		locomotionState = "Fall"
	elseif isRunning then
		locomotionState = "Run"
	elseif isWalking then
		locomotionState = "Walk"
	elseif isIdle then
		locomotionState = "Idle"
	end

	return {
		state = state,
		position = snapshot.position,
		velocity = snapshot.velocity,
		moveDirection = snapshot.moveDirection,
		horizontalSpeed = horizontalSpeed,
		verticalSpeed = verticalSpeed,
		isGrounded = isGrounded,
		isMoving = isMoving,
		isIdle = isIdle,
		isJumping = isJumping,
		isFalling = isFalling,
		isRising = isRising,
		isClimbing = isClimbing,
		isRunning = isRunning,
		isWalking = isWalking,
		locomotionState = locomotionState,
	}
end

function StateValidator:getStateInfo(character: Model, timestamp: number, previousStateName: string?)
	local snapshot = self:capture(character, timestamp)
	return self:getStateInfoFromSnapshot(snapshot, previousStateName), snapshot
end

function StateValidator:getLocomotionState(character: Model, timestamp: number, previousStateName: string?)
	local info = self:getStateInfo(character, timestamp, previousStateName)
	return info.locomotionState
end

function StateValidator:getLocomotionStateFromSnapshot(snapshot, previousStateName: string?)
	local info = self:getStateInfoFromSnapshot(snapshot, previousStateName)
	return info.locomotionState
end

function StateValidator:isMoving(character: Model, timestamp: number)
	return self:getStateInfo(character, timestamp).isMoving
end

function StateValidator:isIdle(character: Model, timestamp: number, previousStateName: string?)
	return self:getStateInfo(character, timestamp, previousStateName).isIdle
end

function StateValidator:isGrounded(character: Model, timestamp: number)
	return self:getStateInfo(character, timestamp).isGrounded
end

function StateValidator:isJumping(character: Model, timestamp: number, previousStateName: string?)
	return self:getStateInfo(character, timestamp, previousStateName).isJumping
end

function StateValidator:isFalling(character: Model, timestamp: number, previousStateName: string?)
	return self:getStateInfo(character, timestamp, previousStateName).isFalling
end

function StateValidator:isRising(character: Model, timestamp: number, previousStateName: string?)
	return self:getStateInfo(character, timestamp, previousStateName).isRising
end

function StateValidator:isRunning(character: Model, timestamp: number, previousStateName: string?)
	return self:getStateInfo(character, timestamp, previousStateName).isRunning
end

function StateValidator:isWalking(character: Model, timestamp: number, previousStateName: string?)
	return self:getStateInfo(character, timestamp, previousStateName).isWalking
end

function StateValidator:isClimbing(character: Model, timestamp: number, previousStateName: string?)
	return self:getStateInfo(character, timestamp, previousStateName).isClimbing
end

function StateValidator:canReplicateState(character: Model, requestedState: string, timestamp: number, previousStateName: string?)
	if self:isCharacterMovementBlocked(character) then
		return false, "MovementBlocked"
	end

	local state = self:getLocomotionState(character, timestamp, previousStateName)

	if requestedState == "Walk" then
		return state == "Walk" or state == "Run", state
	elseif requestedState == "Run" then
		return state == "Run", state
	elseif requestedState == "Idle" then
		return state == "Idle", state
	elseif requestedState == "Jump" then
		return state == "Jump", state
	elseif requestedState == "Fall" then
		return state == "Fall", state
	elseif requestedState == "Climb" then
		return state == "Climb", state
	end

	return false, state
end

function StateValidator:validate(previousSnapshot, currentSnapshot)
	local config = self.config
	local violations = {}
	local scoreRef = { value = 0 }
	local dt = currentSnapshot.timestamp - previousSnapshot.timestamp

	if dt <= 0 then
		pushViolation(
			violations,
			scoreRef,
			"invalid_dt",
			"Snapshot timestamps must be strictly increasing.",
			5,
			{ previousTimestamp = previousSnapshot.timestamp, currentTimestamp = currentSnapshot.timestamp }
		)

		return {
			ok = false,
			score = scoreRef.value,
			dt = dt,
			violations = violations,
		}
	end

	local displacement = currentSnapshot.position - previousSnapshot.position
	local horizontalDistance = horizontalMagnitude(displacement)
	local horizontalSpeed = horizontalDistance / dt
	local verticalSpeed = math.abs(currentSnapshot.velocity.Y)
	local maxDistance = config.positionSlack + (config.maxPositionDeltaPerSecond * dt)

	if horizontalDistance > maxDistance then
		pushViolation(
			violations,
			scoreRef,
			"position_delta",
			"Horizontal movement exceeded the configured distance envelope.",
			2,
			{ horizontalDistance = horizontalDistance, maxDistance = maxDistance, dt = dt }
		)
	end

	local expectedHorizontalSpeed = math.max(currentSnapshot.walkSpeed, config.maxHorizontalSpeed)
	if horizontalSpeed > expectedHorizontalSpeed then
		pushViolation(
			violations,
			scoreRef,
			"horizontal_speed",
			"Horizontal speed exceeded the configured movement limit.",
			2,
			{ horizontalSpeed = horizontalSpeed, maxAllowed = expectedHorizontalSpeed, dt = dt }
		)
	end

	if verticalSpeed > config.maxVerticalSpeed then
		pushViolation(
			violations,
			scoreRef,
			"vertical_speed",
			"Vertical velocity exceeded the configured limit.",
			2,
			{ verticalSpeed = verticalSpeed, maxAllowed = config.maxVerticalSpeed }
		)
	end

	if currentSnapshot.isGrounded and math.abs(currentSnapshot.velocity.Y) > config.groundedYVelocitySlack then
		pushViolation(
			violations,
			scoreRef,
			"grounded_velocity",
			"Character appears grounded while keeping significant Y velocity.",
			1,
			{ verticalVelocity = currentSnapshot.velocity.Y, slack = config.groundedYVelocitySlack }
		)
	end

	local jumpedThisFrame = currentSnapshot.state == Enum.HumanoidStateType.Jumping
	local wasGrounded = previousSnapshot.isGrounded
	if jumpedThisFrame and wasGrounded and currentSnapshot.velocity.Y < -config.jumpVelocityGrace then
		pushViolation(
			violations,
			scoreRef,
			"jump_direction",
			"Jumping state reported without upward velocity.",
			2,
			{ verticalVelocity = currentSnapshot.velocity.Y }
		)
	end

	local enteredFreefall = currentSnapshot.state == Enum.HumanoidStateType.Freefall
	if enteredFreefall and previousSnapshot.isGrounded and dt <= config.freefallGraceTime then
		pushViolation(
			violations,
			scoreRef,
			"instant_freefall",
			"Character switched from grounded to freefall faster than expected.",
			1,
			{ dt = dt, graceTime = config.freefallGraceTime }
		)
	end

	local unknownState = currentSnapshot.state == Enum.HumanoidStateType.None
	if unknownState and not config.allowUnknownState then
		pushViolation(
			violations,
			scoreRef,
			"unknown_state",
			"Humanoid reported an unknown state while the validator disallows it.",
			1,
			nil
		)
	end

	return {
		ok = #violations == 0,
		score = scoreRef.value,
		dt = dt,
		violations = violations,
	}
end

return StateValidator