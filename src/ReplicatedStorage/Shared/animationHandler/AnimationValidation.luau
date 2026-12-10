local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnimationsFolder = ReplicatedStorage:WaitForChild("Animations")
local Assets = AnimationsFolder:WaitForChild("Assets")

local stateReplicationModule = ReplicatedStorage:FindFirstChild("StateReplication")
assert(stateReplicationModule, "AnimationValidation could not find StateReplication in ReplicatedStorage")

local StateReplication
if stateReplicationModule:IsA("ModuleScript") then
	StateReplication = require(stateReplicationModule)
else
	local entryModule = stateReplicationModule:FindFirstChild("StateReplication")
	assert(entryModule and entryModule:IsA("ModuleScript"), "AnimationValidation could not find the StateReplication entry module")
	StateReplication = require(entryModule)
end

local AnimationValidation = {}

local DEFAULT_CONFIG = {
	maxIdleVelocity = 3,
	minWalkVelocity = 1,
	maxWalkVelocity = 24,
	minRunVelocity = 10,
	maxRunVelocity = 32,
}

local validator = StateReplication.new()
local animationEnum = {}
local animationIdLookup = {}

local function normalizeName(value)
	return string.lower(string.gsub(tostring(value), "%s+", ""))
end

local function normalizeAnimationId(animationId)
	local raw = tostring(animationId or "")
	local numericId = string.match(raw, "%d+")
	return numericId or raw
end

local function parseListAttribute(value)
	if typeof(value) == "table" then
		return value
	end

	if typeof(value) ~= "string" then
		return {}
	end

	local results = {}
	for entry in string.gmatch(value, "[^,|]+") do
		local trimmed = string.match(entry, "^%s*(.-)%s*$")
		if trimmed ~= "" then
			table.insert(results, trimmed)
		end
	end

	return results
end

local function getStringValueChild(instance, childName)
	local child = instance:FindFirstChild(childName)
	if child and child:IsA("StringValue") then
		return child.Value
	end

	return nil
end

local function getAnimationCategory(animation)
	local category = animation:GetAttribute("Category")
	if typeof(category) == "string" and category ~= "" then
		return category
	end

	local parent = animation.Parent
	if parent and parent ~= Assets then
		return parent.Name
	end

	return "Uncategorized"
end

local function buildMetadata(animation)
	local statesAttribute = animation:GetAttribute("States") or getStringValueChild(animation, "States")
	local states = parseListAttribute(statesAttribute)
	local defaultType = animation:GetAttribute("Default") or getStringValueChild(animation, "Default")

	local metadata = {
		name = animation.Name,
		id = normalizeAnimationId(animation.AnimationId),
		category = getAnimationCategory(animation),
		states = states,
		isDefault = typeof(defaultType) == "string" and defaultType ~= "",
		defaultType = typeof(defaultType) == "string" and defaultType or nil,
		instance = animation,
	}

	return metadata
end

local function registerAnimation(animation)
	local metadata = buildMetadata(animation)
	animationEnum[animation.Name] = metadata
	animationIdLookup[metadata.id] = metadata
end

local function clearRegistry()
	table.clear(animationEnum)
	table.clear(animationIdLookup)
end

local function stateMatchesExplicitList(stateInfo, states)
	if #states == 0 then
		return nil
	end

	local normalizedStates = {}
	for _, stateName in states do
		normalizedStates[normalizeName(stateName)] = true
	end

	if normalizedStates[normalizeName(stateInfo.state.Name)] then
		return true
	end

	if normalizedStates["moving"] and stateInfo.isMoving then
		return true
	end

	if normalizedStates["idle"] and stateInfo.isIdle then
		return true
	end

	if normalizedStates["grounded"] and stateInfo.isGrounded then
		return true
	end

	if normalizedStates["jumping"] and stateInfo.isJumping then
		return true
	end

	if normalizedStates["falling"] and stateInfo.isFalling then
		return true
	end

	if normalizedStates["rising"] and stateInfo.isRising then
		return true
	end

	if normalizedStates["climbing"] and stateInfo.isClimbing then
		return true
	end

	if normalizedStates["climb"] and stateInfo.isClimbing then
		return true
	end

	if normalizedStates["running"] and stateInfo.isRunning then
		return true
	end

	return false
end

local function validateDefaultType(stateInfo, metadata, config)
	if not metadata.defaultType then
		return true
	end

	local defaultType = normalizeName(metadata.defaultType)
	local horizontalSpeed = stateInfo.horizontalSpeed

	if defaultType == "idle" then
		return stateInfo.isIdle and horizontalSpeed <= config.maxIdleVelocity
	end

	if defaultType == "walk" then
		return stateInfo.isGrounded
			and stateInfo.isMoving
			and horizontalSpeed >= config.minWalkVelocity
			and horizontalSpeed <= config.maxWalkVelocity
	end

	if defaultType == "run" then
		return stateInfo.isRunning
			and horizontalSpeed >= config.minRunVelocity
			and horizontalSpeed <= config.maxRunVelocity
	end

	if defaultType == "jump" then
		return stateInfo.isJumping
	end

	if defaultType == "fall" or defaultType == "freefall" then
		return stateInfo.isFalling
	end

	if defaultType == "climb" or defaultType == "climbing" then
		return stateInfo.isClimbing
	end

	if defaultType == "land" then
		return stateInfo.isGrounded and not stateInfo.isJumping and not stateInfo.isFalling
	end

	return true
end

local function validateCategory(stateInfo, metadata)
	local category = normalizeName(metadata.category)

	if category == "groundmovement" or category == "movement" then
		return stateInfo.isGrounded
	end

	if category == "airbornemovement" or category == "airborne" then
		return not stateInfo.isGrounded or stateInfo.isJumping or stateInfo.isFalling or stateInfo.isRising
	end

	return true
end

function AnimationValidation.RefreshEnum()
	clearRegistry()

	for _, descendant in ipairs(Assets:GetDescendants()) do
		if descendant:IsA("Animation") then
			registerAnimation(descendant)
		end
	end

	return animationEnum
end

function AnimationValidation.GetAnimationEnum()
	if next(animationEnum) == nil then
		AnimationValidation.RefreshEnum()
	end

	return animationEnum
end

function AnimationValidation.GetAnimationMetadata(animationId)
	if next(animationIdLookup) == nil then
		AnimationValidation.RefreshEnum()
	end

	return animationIdLookup[normalizeAnimationId(animationId)]
end

function AnimationValidation.GetStateInfo(senderPlayer)
	local character = senderPlayer.Character
	if not character then
		return nil
	end

	return AnimationValidation.GetStateInfoFromCharacter(character)
end

function AnimationValidation.GetStateInfoFromCharacter(character)
	local ok, stateInfo = pcall(function()
		return validator:getStateInfo(character, workspace:GetServerTimeNow())
	end)

	if not ok then
		return nil
	end

	return stateInfo
end

function AnimationValidation.ValidateCharacter(character, animationId, configOverrides)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")

	if not humanoid or not rootPart then
		return false
	end
	
	AnimationValidation.RefreshEnum()
	local metadata = AnimationValidation.GetAnimationMetadata(animationId)

	if not metadata then
		warn("[AnimationValidation] No metadata found for animation:", tostring(animationId))
		return true
	end

	local stateInfo = AnimationValidation.GetStateInfoFromCharacter(character)
	if not stateInfo then
		return false
	end

	local config = table.clone(DEFAULT_CONFIG)
	if configOverrides then
		for key, value in configOverrides do
			config[key] = value
		end
	end

	local explicitStateMatch = stateMatchesExplicitList(stateInfo, metadata.states)
	if explicitStateMatch == false then
		return false
	end

	if not validateCategory(stateInfo, metadata) then
		return false
	end

	if not validateDefaultType(stateInfo, metadata, config) then
		return false
	end

	return true
end

function AnimationValidation.Validate(senderPlayer, animationId, configOverrides)
	local character = senderPlayer.Character
	if not character then
		return false
	end

	return AnimationValidation.ValidateCharacter(character, animationId, configOverrides)
end

AnimationValidation.RefreshEnum()

return AnimationValidation
