local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local config = GameConfig.Framework.StateReplication

local defaultConfig = {
	maxHorizontalSpeed = config.MaxHorizontalSpeed,
	maxVerticalSpeed = config.MaxVerticalSpeed,
	maxPositionDeltaPerSecond = config.MaxPositionDeltaPerSecond,
	positionSlack = config.PositionSlack,
	groundedYVelocitySlack = config.GroundedYVelocitySlack,
	jumpVelocityGrace = config.JumpVelocityGrace,
	freefallGraceTime = config.FreefallGraceSeconds,
	moveDirectionThreshold = config.MoveDirectionThreshold,
	horizontalMovementThreshold = config.HorizontalMovementThreshold,
	verticalMovementThreshold = config.VerticalMovementThreshold,
	climbSpeedThreshold = config.ClimbSpeedThreshold,
	allowUnknownState = config.AllowUnknownState,

	walkStartSpeed = config.WalkStartSpeed,
	walkStopSpeed = config.WalkStopSpeed,
	runStartSpeed = config.RunStartSpeed,
	runStopSpeed = config.RunStopSpeed,

	stunnedAttribute = config.StunnedAttribute,
	blockedAttribute = config.BlockedAttribute,

	allowJump = config.AllowJump,
	allowFall = config.AllowFall,
	allowClimb = config.AllowClimb,
	allowRun = config.AllowRun,
}

return defaultConfig
