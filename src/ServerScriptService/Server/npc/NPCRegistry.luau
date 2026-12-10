--!strict

local NPCRegistry = {}

local ByModel = {}
local ById = {}

function NPCRegistry.Register(npc)
	ByModel[npc.Model] = npc
	ById[npc.Id] = npc
end

function NPCRegistry.Unregister(npc)
	ByModel[npc.Model] = nil
	ById[npc.Id] = nil
end

function NPCRegistry.GetByModel(model: Model)
	return ByModel[model]
end

function NPCRegistry.GetById(id: string)
	return ById[id]
end

function NPCRegistry.IsNPC(model: Model): boolean
	return ByModel[model] ~= nil
end

function NPCRegistry.GetIdFromModel(model: Model): string?
	local npc = ByModel[model]
	return npc and npc.Id or nil
end

function NPCRegistry.GetAll()
	return ById
end

return NPCRegistry