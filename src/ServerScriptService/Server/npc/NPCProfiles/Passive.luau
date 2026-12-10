--!strict
local BaseNPC = require(script.Parent.Parent.BaseNPC)

local Passive = {}
Passive.__index = Passive
setmetatable(Passive, BaseNPC)

function Passive.new(model, config)
	local self = BaseNPC.new(model, config)
	return setmetatable(self, Passive)
end

function Passive:CanFaceTarget(): boolean
	return true
end

function Passive:OnDecision()
end

return Passive