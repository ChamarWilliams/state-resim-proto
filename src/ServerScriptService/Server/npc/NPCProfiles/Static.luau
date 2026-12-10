--!strict
local BaseNPC = require(script.Parent.Parent.BaseNPC)

local Static = {}
Static.__index = Static
setmetatable(Static, BaseNPC)

function Static.new(model, config)
	local self = BaseNPC.new(model, config)
	return setmetatable(self, Static)
end

function Static:CanFaceTarget(): boolean
	return false
end

function Static:OnDecision()
end

return Static