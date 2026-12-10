--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RemoteRegistry = {}

local function getFolder(): Folder
    local folder = ReplicatedStorage:FindFirstChild("Remotes")
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = "Remotes"
        folder.Parent = ReplicatedStorage
    end
    return folder
end

local function getOrCreateOfClass(name: string, className: string)
    local folder = getFolder()
    local existing = folder:FindFirstChild(name)
    if existing and existing.ClassName == className then
        return existing
    end
    local inst = Instance.new(className)
    inst.Name = name
    inst.Parent = folder
    return inst
end

function RemoteRegistry:GetEvent(name: string): RemoteEvent
    return getOrCreateOfClass(name, "RemoteEvent") :: RemoteEvent
end

function RemoteRegistry:GetUnreliableEvent(name: string): UnreliableRemoteEvent
    return getOrCreateOfClass(name, "UnreliableRemoteEvent") :: UnreliableRemoteEvent
end

function RemoteRegistry:GetFunction(name: string): RemoteFunction
    return getOrCreateOfClass(name, "RemoteFunction") :: RemoteFunction
end

return RemoteRegistry
