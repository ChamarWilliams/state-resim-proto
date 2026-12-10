--!strict

--|| Services ||--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

--|| Imports ||--
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local Network = require(Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.client)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)

--|| Settings ||--
local JUMP_COOLDOWN = 4
local FORCE_COST = 15

local ForceJump = {}

local function startForceJumpCooldown()
	Cooldowns:StartCooldown("ForceJump", JUMP_COOLDOWN)
end

function ForceJump.Start(_, character, currentTick)
	print(1)
    if Cooldowns:IsOnCooldown("ForceJump") or StateManager:GetClientState("ForceJumping") then return end
	print(2)
    local currentForce = character:GetAttribute("Force")
	print(3)
    if currentForce and currentForce < FORCE_COST then
        return 
    end
	print(4)
    if StateManager:GetClientState("Action") then return end
    if StateManager:GetClientState("Stun") 
       or StateManager:GetClientState("Ragdoll") 
       or StateManager:GetClientState("Blocking") then
        return 
    end

    local hum = character:FindFirstChild("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not hum or not root then return end
    
    local Angle = 180
    local Direction = "Back"
    local Inversed = false

    if UserInputService:IsKeyDown(Enum.KeyCode.A) then
        if Inversed then Angle = -90; Direction = "Right" else Angle = 90; Direction = "Left" end
    elseif UserInputService:IsKeyDown(Enum.KeyCode.D) then
        if Inversed then Angle = 90; Direction = "Left" else Angle = -90; Direction = "Right" end
    elseif UserInputService:IsKeyDown(Enum.KeyCode.W) then
        if Inversed then Angle = 180; Direction = "Back" else Angle = 0; Direction = "Front" end
    elseif UserInputService:IsKeyDown(Enum.KeyCode.S) then
        if Inversed then Angle = 0; Direction = "Front" else Angle = 180; Direction = "Back" end
    end

    StateManager:SetClientState("ForceJumping", true)
    StateManager:SetClientState("Action", true)
    StateManager:SetClientState("NoLean", true)

    Network:SendAction("Movement", "ForceJump", {
        Category = "other",
        Style = "forceJump",
        tick = currentTick,
        direction = Direction,
        angle = Angle,
        cameraLook = workspace.CurrentCamera.CFrame.LookVector,
        isAir = (hum.FloorMaterial == Enum.Material.Air)
    })

    local AnimHandler = AnimationHandler.GetShared()
    AnimHandler:LoadAnimation("ForceJump"..Direction)
    AnimHandler:PlayAnimation("ForceJump"..Direction)
    
    local fxType = (hum.FloorMaterial == Enum.Material.Air) and "Air" or "Ground"
    FXManager.Play("ForceJumpFX", character, { Type = fxType })

    local jumptime = 0.5
    local jumpdistance = 10
    local jumpInterrupted = false
    
    task.spawn(function()
        while task.wait() do
            if jumpInterrupted then return end
            if StateManager:GetClientState("Stun")
                or StateManager:GetClientState("Ragdoll")
                or StateManager:GetClientState("Blocking") then
                jumpInterrupted = true
                AnimHandler:StopAnimation("ForceJump"..Direction)
                return
            end
        end
    end)

    local startTime = os.clock()
    local lastTime = startTime
    
    while os.clock() - startTime < jumptime do
        if jumpInterrupted then break end

        local now = os.clock()
        local step = now - lastTime
        lastTime = now

        local elapsed = now - startTime
        local alpha = math.clamp(elapsed / jumptime, 0, 1)
        
        local makequad = 1.5 - 1 * alpha

        local rotatedCFrame = root.CFrame * CFrame.Angles(0, math.rad(Angle), 0)
        local lookVector = rotatedCFrame.LookVector + root.CFrame.UpVector

        local distance = jumpdistance * makequad * (step / jumptime)

        local offset = lookVector * Vector3.new(1, 2, 1) * distance

        root.Velocity = root.Velocity * Vector3.new(1, 0, 1) 

        local newPos = root.Position + offset
        local NewCFrame = CFrame.new(newPos, newPos + root.CFrame.LookVector * Vector3.new(1, 1, 1))

        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = {character, workspace.Debris}

        local hit = workspace:Raycast(root.Position, offset, params)
        if not hit then
            root.CFrame = NewCFrame
        end

        RunService.Heartbeat:Wait()
    end

    jumpInterrupted = true
    
    StateManager:SetClientState("ForceJumping", nil)
    StateManager:SetClientState("Action", nil)
    StateManager:SetClientState("NoLean", nil)

    startForceJumpCooldown()
end

return ForceJump
