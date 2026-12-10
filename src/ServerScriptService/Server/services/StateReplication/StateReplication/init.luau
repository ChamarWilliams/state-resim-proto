local stateValidatorModule = script:FindFirstChild("StateValidator") or script.Parent:FindFirstChild("StateValidator")
local defaultConfigModule = script:FindFirstChild("DefaultConfig") or script.Parent:FindFirstChild("DefaultConfig")

assert(stateValidatorModule, "StateReplication could not find StateValidator")
assert(defaultConfigModule, "StateReplication could not find DefaultConfig")

local StateValidator = require(stateValidatorModule)
local DefaultConfig = require(defaultConfigModule)

return {
	new = function(config)
		return StateValidator.new(config or DefaultConfig)
	end,
	DefaultConfig = DefaultConfig,
}