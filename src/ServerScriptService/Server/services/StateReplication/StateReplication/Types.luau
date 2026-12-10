export type ValidatorConfig = {
	maxHorizontalSpeed: number,
	maxVerticalSpeed: number,
	maxPositionDeltaPerSecond: number,
	positionSlack: number,
	groundedYVelocitySlack: number,
	jumpVelocityGrace: number,
	freefallGraceTime: number,
	moveDirectionThreshold: number,
	horizontalMovementThreshold: number,
	verticalMovementThreshold: number,
	climbSpeedThreshold: number,
	allowUnknownState: boolean,

	walkStartSpeed: number,
	walkStopSpeed: number,
	runStartSpeed: number,
	runStopSpeed: number,

	requireGroundForWalk: boolean,
	requireGroundForRun: boolean,

	stunnedAttribute: string,
	blockedAttribute: string,

	allowJump: boolean,
	allowFall: boolean,
	allowClimb: boolean,
	allowRun: boolean,
}

export type Snapshot = {
	timestamp: number,
	position: Vector3,
	velocity: Vector3,
	moveDirection: Vector3,
	floorMaterial: Enum.Material,
	state: Enum.HumanoidStateType,
	health: number,
	walkSpeed: number,
	jumpPower: number,
	isGrounded: boolean,
}

export type Violation = {
	code: string,
	message: string,
	severity: number,
	details: { [string]: any }?,
}

export type ValidationResult = {
	ok: boolean,
	score: number,
	dt: number,
	violations: { Violation },
}

export type LocomotionState = "Idle" | "Walk" | "Run" | "Jump" | "Fall" | "Climb" | "Unknown"

export type StateInfo = {
	state: Enum.HumanoidStateType,
	position: Vector3,
	velocity: Vector3,
	moveDirection: Vector3,
	horizontalSpeed: number,
	verticalSpeed: number,
	isGrounded: boolean,
	isMoving: boolean,
	isIdle: boolean,
	isJumping: boolean,
	isFalling: boolean,
	isRising: boolean,
	isClimbing: boolean,
	isRunning: boolean,
	isWalking: boolean,
	locomotionState: LocomotionState,
}