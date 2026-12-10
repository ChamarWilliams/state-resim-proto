--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local SpeedService = {}

--|| Types ||--
export type Modifier = {
    amount: number,
    priority: number?,
    modType: "Base" | "Mult" | "Add",
    StartTick: number,
    EndTick: number?
}

--|| Variables ||--
local entityModifiers: { [Model]: { [string]: Modifier } } = {}
local DEFAULT_WALK_SPEED = GameConfig.Movement.BaseWalkSpeed
local ServerNetworkService = nil

local function updateEntitySpeed(character: Model)
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return end
    
    local modifiers = entityModifiers[character]
    
    local baseSpeed = DEFAULT_WALK_SPEED
    local highestBasePriority = -1
    local totalMultiplier = 1
    local totalAddition = 0

    if modifiers then
        for id, mod in pairs(modifiers) do
            if mod.modType == "Base" then
                local priority = mod.priority or 0
                if priority > highestBasePriority then
                    highestBasePriority = priority
                    baseSpeed = mod.amount
                end
            elseif mod.modType == "Mult" then
                totalMultiplier *= mod.amount
            elseif mod.modType == "Add" then
                totalAddition += mod.amount
            end
        end
    end

    local finalSpeed = (baseSpeed * totalMultiplier) + totalAddition
    finalSpeed = math.max(0, finalSpeed)

    character:SetAttribute("CurrentSpeed", finalSpeed)

    humanoid.WalkSpeed = finalSpeed
end

--[[
    @param character: The Character Model to modify
    @param id: Unique string for this modifier (e.g. "Sprinting", "Crouch", "SlowZone")
    @param modType: "Base" (Fixed value), "Mult" (Percentage), "Add" (Flat bonus)
    @param amount: The value of the modifier
    @param priority: (Optional) Higher numbers override lower "Base" modifiers
]]

function SpeedService:GetModifiersForEntity(character: Model)
    return entityModifiers[character] -- Returns the internal [id] = {mod} table
end

function SpeedService:Recalculate(character: Model)
    if not character then return end
    
    updateEntitySpeed(character)
    
    local finalValue = character:GetAttribute("CurrentSpeed") or DEFAULT_WALK_SPEED
end

function SpeedService:GetLiveMath(character: Model): number
    updateEntitySpeed(character)
    return character:GetAttribute("CurrentSpeed") or DEFAULT_WALK_SPEED
end

function SpeedService:AddModifier(character: Model, id: string, modType: "Base" | "Mult" | "Add", amount: number, priority: number?)
    if not character then return end
    
    local currentTick = 0

    if RunService:IsServer() then
        if not ServerNetworkService then
            ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)
        end
        currentTick = (ServerNetworkService and ServerNetworkService.CurrentTick) or 0
    else
        currentTick = _G.CurrentClientTick or 0 
    end

    if not entityModifiers[character] then 
        entityModifiers[character] = {} 
        character.Destroying:Connect(function()
            entityModifiers[character] = nil
        end)
    end

    entityModifiers[character][id] = {
        amount = amount,
        modType = modType,
        priority = priority,
        StartTick = currentTick
    }
    
    updateEntitySpeed(character)
end

function SpeedService:RemoveModifier(character: Model, id: string)
    if character and entityModifiers[character] then
        entityModifiers[character][id] = nil
        updateEntitySpeed(character)
    end
end

function SpeedService:ClearAllModifiers(character: Model)
    if entityModifiers[character] then
        entityModifiers[character] = {}
        updateEntitySpeed(character)
    end
end

function SpeedService:GetCalculatedSpeed(character: Model): number
    return character:GetAttribute("CurrentSpeed") or DEFAULT_WALK_SPEED
end

return SpeedService
