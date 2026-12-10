--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

local DashFX = {}

function DashFX.Play(target: Instance, data: any)
	local char = target :: Model
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not root then return end

	local fxType = data.Type or "Normal"
	local angle = data.Angle or 180

	local soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("Dash")
	if soundTemplate and soundTemplate:IsA("Sound") then
		SoundManager:Play(soundTemplate, root, "SFX")
	end

	local fx = ReplicatedStorage.Assets.FX:FindFirstChild("Dash")
	if fx then
		local visual = fx:Clone()
		visual.Parent = workspace.Debris
		visual.CFrame = root.CFrame

		if visual:FindFirstChild("Attachment") then
			visual.Attachment.Dust4:Emit(4)
			visual.Attachment.Dust5:Emit(5)
		end
		Debris:AddItem(visual, 4)
	end
end

return DashFX
