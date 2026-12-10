--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")

local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

local WallRunFX = {}
local currentLoopSound = nil
local currentParticles = nil

local DefaultFOV = 70

function WallRunFX.Play(target: Instance, data: any)
	local char = target :: Model
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not root then return end

	local fxType = data.Type or "Start"

	if fxType == "Start" then
		if Players.LocalPlayer.Character == char then
			local cam = workspace.CurrentCamera
			TweenService:Create(cam, TweenInfo.new(0.35, Enum.EasingStyle.Sine), {FieldOfView = DefaultFOV + 15}):Play()

			local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
			local vignette = gui:FindFirstChild("ScreenFX") and gui.ScreenFX.Motion.Vignette
			if vignette then
				TweenService:Create(vignette, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, 0, true), {ImageTransparency = 0.85}):Play()
			end
		end

		local fxTemplate = ReplicatedStorage.Assets.FX:FindFirstChild("WallRun")
		if fxTemplate then
			currentParticles = fxTemplate:Clone()
			currentParticles.CFrame = root.CFrame
			currentParticles.Parent = workspace.Debris

			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = currentParticles
			weld.Parent = currentParticles

			for _, v in pairs(currentParticles.Attachment:GetChildren()) do
				if v:IsA("ParticleEmitter") then v.Enabled = true end
			end
		end

		local soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("WallRunLoop")
		if soundTemplate and soundTemplate:IsA("Sound") then
			currentLoopSound = SoundManager:Play(soundTemplate, root, "SFX", {
				Looped = true,
			})
		end

	elseif fxType == "Loop" then

	elseif fxType == "End" then
		if Players.LocalPlayer.Character == char then
			local cam = workspace.CurrentCamera
			TweenService:Create(cam, TweenInfo.new(0.35, Enum.EasingStyle.Sine), {FieldOfView = DefaultFOV}):Play()
		end

		if currentParticles then
			for _, v in pairs(currentParticles.Attachment:GetChildren()) do
				if v:IsA("ParticleEmitter") then v.Enabled = false end
			end
			Debris:AddItem(currentParticles, 1)
			currentParticles = nil
		end

		if currentLoopSound then
			SoundManager:Stop(currentLoopSound, 0.12)
			currentLoopSound = nil
		end

	elseif fxType == "Jump" then
		local soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("Jump")
		if soundTemplate and soundTemplate:IsA("Sound") then
			SoundManager:Play(soundTemplate, root, "SFX", {
				PlaybackSpeed = 1.1,
			})
		end
	end
end

return WallRunFX
