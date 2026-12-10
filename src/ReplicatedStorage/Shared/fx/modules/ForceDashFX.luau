--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

local DashFX = {}

local function getForceDashDirections(angle: number)
	if angle == -90 then
		return {
			Side = Enum.NormalId.Left,
			Front = Enum.NormalId.Right
		}
	elseif angle == 90 then
		return {
			Side = Enum.NormalId.Right,
			Front = Enum.NormalId.Left
		}
	elseif angle == 0 then
		return {
			Side = Enum.NormalId.Back,
			Front = Enum.NormalId.Front
		}
	elseif angle == 180 then
		return {
			Side = Enum.NormalId.Front,
			Front = Enum.NormalId.Back
		}
	end
	return { Side = Enum.NormalId.Front, Front = Enum.NormalId.Back }
end

function DashFX.Play(target: Instance, data: any)
	local char = target :: Model
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart
	if not root then return end

	local angle = data.Angle or 180

	local soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("Dash")
	if soundTemplate and soundTemplate:IsA("Sound") then
		SoundManager:Play(soundTemplate, root, "SFX")
	end


	local fx = ReplicatedStorage.Assets.FX:FindFirstChild("ForceDash")
	if fx then
		local visual = fx:Clone()
		visual.Parent = workspace.Debris
		visual.CFrame = root.CFrame

		local dirs = getForceDashDirections(angle)

		local att = visual:FindFirstChild("Attachment")
		if att then
			if att:FindFirstChild("2") then att["2"].EmissionDirection = dirs.Side end
			if att:FindFirstChild("3") then att["3"].EmissionDirection = dirs.Side end
			if att:FindFirstChild("4") then att["4"].EmissionDirection = dirs.Side end
		end

		if visual:FindFirstChild("7") then visual["7"].EmissionDirection = dirs.Front end
		if visual:FindFirstChild("6") then visual["6"].EmissionDirection = dirs.Front end

		if att then
			if att:FindFirstChild("2") then att["2"]:Emit(2) end
			if att:FindFirstChild("3") then att["3"]:Emit(3) end
			if att:FindFirstChild("4") then att["4"]:Emit(2) end
		end
		if visual:FindFirstChild("7") then visual["7"]:Emit(7) end
		if visual:FindFirstChild("6") then visual["6"]:Emit(6) end

		Debris:AddItem(visual, 4)
	end
end

return DashFX
