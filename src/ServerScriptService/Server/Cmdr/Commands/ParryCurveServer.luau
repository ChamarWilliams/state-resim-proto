--!strict

--| Services |--
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local NetworkService = require(ServerScriptService.Server.services.NetworkService.server)
local ParryTuning = require(ServerScriptService.Server.services.combat.ParryTuning)

--| Command |--
return function(_context, pingMs: number, settleMs: number): string
	return ParryTuning.SetPoint(NetworkService, pingMs, settleMs)
end
