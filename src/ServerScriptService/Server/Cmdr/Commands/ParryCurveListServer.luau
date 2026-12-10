--!strict

--| Services |--
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local NetworkService = require(ServerScriptService.Server.services.NetworkService.server)
local ParryTuning = require(ServerScriptService.Server.services.combat.ParryTuning)

--| Command |--
return function(_context): string
	return ParryTuning.Describe(NetworkService)
end
