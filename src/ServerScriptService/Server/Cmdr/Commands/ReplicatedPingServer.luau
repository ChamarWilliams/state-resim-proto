--!strict

--| Services |--
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local NetworkService = require(ServerScriptService.Server.services.NetworkService.server)

--| Command |--
return function(_context, pingMs: number): string
	local cleanPing = math.max(0, math.floor((tonumber(pingMs) or 0) + 0.5))
	if cleanPing <= 0 then
		NetworkService.CombatConfig.DebugRTTOverrideMs = nil
		NetworkService:SendCombatConfig(nil)
		return "Replicated combat ping override cleared."
	end

	NetworkService.CombatConfig.DebugRTTOverrideMs = cleanPing
	NetworkService:SendCombatConfig(nil)
	return string.format("Replicated combat ping override set to %dms.", cleanPing)
end
