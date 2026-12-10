--!strict

local PresentationTypes = {}

PresentationTypes.SchemaVersion = 1

PresentationTypes.MovementModes = {
	Idle = "Idle",
	Walk = "Walk",
	Run = "Run",
	Jump = "Jump",
	Fall = "Fall",
	Climb = "Climb",
	Crouch = "Crouch",
	Slide = "Slide",
	Dash = "Dash",
	WallRun = "WallRun",
}

PresentationTypes.ActionStates = {
	None = "None",
	Attack = "Attack",
	Block = "Block",
	Parry = "Parry",
	Dash = "Dash",
	WallRun = "WallRun",
	Slide = "Slide",
	Crouch = "Crouch",
	Equip = "Equip",
	Ignite = "Ignite",
	Carry = "Carry",
	Execute = "Execute",
}

export type Snapshot = {
	schemaVersion: number,
	seq: number,
	ownerUserId: string,
	serverTime: number,
	rootCFrame: CFrame,
	rootVelocity: Vector3,
	facingYaw: number,
	movementMode: string,
	locomotionAnimationId: string?,
	locomotionToken: string?,
	locomotionStartedAt: number,
	locomotionSpeed: number,
	locomotionLooped: boolean?,
	locomotionPriority: Enum.AnimationPriority?,
	actionState: string,
	actionToken: string?,
	actionAnimationId: string?,
	actionStartedAt: number?,
	actionStartTick: number?,
	actionSpeed: number?,
	actionLooped: boolean?,
	actionPriority: Enum.AnimationPriority?,
	actionTransitionTime: number?,
	actionTiming: any?,
}

local function normalizeAssetId(value: any): string?
	if value == nil then
		return nil
	end

	if typeof(value) == "Instance" and value:IsA("Animation") then
		value = value.AnimationId
	end

	local raw = tostring(value)
	if raw == "" then
		return nil
	end

	if string.find(raw, "rbxassetid://", 1, true) then
		return raw
	end

	local numericId = string.match(raw, "%d+")
	if numericId then
		return "rbxassetid://" .. numericId
	end

	return nil
end

local function yawFromCFrame(cframe: CFrame): number
	local look = cframe.LookVector
	return math.atan2(-look.X, -look.Z)
end

function PresentationTypes.NormalizeAnimationId(value: any): string?
	return normalizeAssetId(value)
end

function PresentationTypes.GetOwnerUserId(playerOrCharacter: any): string?
	if typeof(playerOrCharacter) == "Instance" then
		if playerOrCharacter:IsA("Player") then
			return tostring(playerOrCharacter.UserId)
		end

		if playerOrCharacter:IsA("Model") then
			for _, attributeName in ipairs({ "UserId", "PlayerUserId", "OwnerUserId", "NPC_ID" }) do
				local value = playerOrCharacter:GetAttribute(attributeName)
				if value ~= nil then
					return tostring(value)
				end
			end

			return playerOrCharacter.Name
		end
	end

	if playerOrCharacter ~= nil then
		return tostring(playerOrCharacter)
	end

	return nil
end

function PresentationTypes.GetFacingYaw(cframe: CFrame): number
	return yawFromCFrame(cframe)
end

function PresentationTypes.MakeLocomotionToken(mode: string, animationId: string?): string
	return tostring(mode) .. ":" .. tostring(animationId or "None")
end

function PresentationTypes.MakeActionToken(stateName: string, trackId: any, animationId: any): string
	return tostring(stateName) .. ":" .. tostring(trackId or animationId or "None")
end

return PresentationTypes
