--!strict

--| Services |--
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local CombatFairness = require(ServerScriptService.Server.services.combat.CombatFairness)
local ParryTuning = require(ServerScriptService.Server.services.combat.ParryTuning)
local NetworkService = require(ServerScriptService.Server.services.NetworkService.server)

return function(_context, mode: string?): string
	if not mode or mode == "" then
		return CombatFairness.Describe()
	end

	local ok, result = CombatFairness.SetMode(mode)
	if not ok then
		return result
	end

	CombatFairness.ApplyToNetworkService(NetworkService)
	ParryTuning.Apply(NetworkService)
	return "Combat fairness set. " .. CombatFairness.Describe()
end
