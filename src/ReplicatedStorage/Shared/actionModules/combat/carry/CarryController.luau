--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local Carry = require(ReplicatedStorage.Shared.actionModules.combat.interactions.Carry)

--| Tables |--
local CarryController = {}

--| Module Functions |--
function CarryController:Execute(character: Model)
	Carry:Start(character)
end

function CarryController:Start(character: Model)
	Carry:Start(character)
end

return CarryController
