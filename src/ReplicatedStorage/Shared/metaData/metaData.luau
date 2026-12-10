--!strict
local DataFolder = script.Parent:WaitForChild("data")

local Names = require(DataFolder:WaitForChild("names"))
local Armors = require(DataFolder:WaitForChild("armors"))
local Races = require(DataFolder:WaitForChild("races"))
local Weapons = require(DataFolder:WaitForChild("weapons"))
local Sabercolor = require(DataFolder:WaitForChild("sabercolor"))

local Metadata = {}
Metadata.Names = Names
Metadata.Armors = Armors
Metadata.Races = Races
Metadata.Weapons = Weapons
Metadata.Sabercolor = Sabercolor

local CachedModules: {[string]: any} = {}

for _, Module in pairs(DataFolder:GetDescendants()) do
    if Module:IsA("ModuleScript") and Module ~= script then
        local required = require(Module)
        CachedModules[Module.Name] = required
    end
end

local MetadataManager = {}

function MetadataManager.Init(player: Player)
    for _, Module in pairs(CachedModules) do
        if typeof(Module.CreateProfile) == "function" then
            Module.CreateProfile(player)
        end
    end
end

return {
    Metadata = Metadata,
    Manager = MetadataManager,
}
