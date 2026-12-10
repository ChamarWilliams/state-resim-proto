--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local CrouchFX = {}

function CrouchFX.Play(target: Instance, data: any)
    local char = target :: Model
    local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
    if not root then return end
    
    local fxType = data.Type or "Slide"

    if fxType == "Slide" then

    elseif fxType == "SlideJump" then
    
    elseif fxType == "Crouch" then
        
    end
end

return CrouchFX
