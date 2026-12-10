--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

local ForceJumpFX = {}

function ForceJumpFX.Play(target: Instance, data: any)
	local char = target :: Model
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	local hum = char:FindFirstChild("Humanoid") :: Humanoid
	if not root or not hum then return end

	local fxType = data.Type or "Ground"

	local assetName = (fxType == "Air") and "ForceJumpAir" or "ForceJump"
	local fxTemplate = ReplicatedStorage.Assets.FX:FindFirstChild(assetName)

	if fxTemplate then
		local fx = fxTemplate:Clone()
		fx.CFrame = root.CFrame
		fx.Parent = workspace.Debris

		for _, v in pairs(fx:GetChildren()) do
			if v:IsA("ParticleEmitter") then
				v:Emit(v:GetAttribute("EmitCount") or 10)
			elseif v:IsA("Attachment") then
				for _, j in pairs(v:GetChildren()) do
					if j:IsA("ParticleEmitter") then
						j:Emit(j:GetAttribute("EmitCount") or 10)
					end
				end
			end
		end

		Debris:AddItem(fx, 4)
	end

	local sound = ReplicatedStorage.Sounds:FindFirstChild("ForceJump")
	if sound and sound:IsA("Sound") then
		SoundManager:Play(sound, root, "SFX")
	end
end

return ForceJumpFX
