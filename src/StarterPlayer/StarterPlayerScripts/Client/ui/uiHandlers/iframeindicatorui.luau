--!strict
local TweenService = game:GetService("TweenService")

local IFrameIndicatorUI = {}

local TWEEN_INFO = TweenInfo.new(0.16, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)

local function createIndicator(playerGui: PlayerGui): Frame
	local gui = Instance.new("ScreenGui")
	gui.Name = "IFrameIndicatorUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 40
	gui.Parent = playerGui

	local overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.Position = UDim2.fromScale(0, 0)
	overlay.BackgroundColor3 = Color3.fromRGB(155, 165, 178)
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel = 0
	overlay.Parent = gui

	local stroke = Instance.new("UIStroke")
	stroke.Name = "Outline"
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.fromRGB(80, 175, 255)
	stroke.Thickness = 3
	stroke.Transparency = 1
	stroke.Parent = overlay

	return overlay
end

function IFrameIndicatorUI.init(baseCtx: any)
	local playerGui = baseCtx.playerGui :: PlayerGui
	local overlay = createIndicator(playerGui)
	local stroke = overlay:FindFirstChild("Outline") :: UIStroke

	local function refresh()
		local active = playerGui:GetAttribute("HasIFrame") == true
			and playerGui:GetAttribute("ShowIFrameIndicator") == true

		TweenService:Create(overlay, TWEEN_INFO, {
			BackgroundTransparency = active and 0.82 or 1,
		}):Play()

		TweenService:Create(stroke, TWEEN_INFO, {
			Transparency = active and 0.12 or 1,
		}):Play()
	end

	playerGui:GetAttributeChangedSignal("HasIFrame"):Connect(refresh)
	playerGui:GetAttributeChangedSignal("ShowIFrameIndicator"):Connect(refresh)
	refresh()
end

return IFrameIndicatorUI
