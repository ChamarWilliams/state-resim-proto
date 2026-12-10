--!strict

--| Tables |--
local UIStateService = {}

--| Constants |--
local VISIBILITY_EXCLUDED = {
	MenuUI = true,
	LoadingUI = true,
	CharacterCustomization = true,
	CharacterCustomizationOld = true,
	CustomizationTransition = true,
}
local FORCE_SHOW_ALLOWED = {
	PrimaryUI = true,
}

--| Variables |--
local playerGui: PlayerGui? = nil
local visibilityToken = 0

--| Local Functions |--
local function shouldRestoreGui(gui: ScreenGui, forceShow: boolean?): boolean
	local wasEnabled = gui:GetAttribute("HudWasEnabled")
	if wasEnabled == nil then
		wasEnabled = gui:GetAttribute("WasEnabled")
	end

	return wasEnabled == true or (forceShow == true and FORCE_SHOW_ALLOWED[gui.Name] == true)
end

--| Module Functions |--
function UIStateService.Init(gui: PlayerGui)
	playerGui = gui
end

function UIStateService.TweenElementByOrder(root: Instance, visible: boolean, fadeTime: number?)
	return
end

function UIStateService.SetGameplayUIVisible(visible: boolean, fadeTime: number?, forceShow: boolean?)
	if not playerGui then
		return
	end

	visibilityToken += 1

	for _, gui in ipairs(playerGui:GetChildren()) do
		if not gui:IsA("ScreenGui") or VISIBILITY_EXCLUDED[gui.Name] then
			continue
		end

		if not visible then
			if gui:GetAttribute("HudWasEnabled") == nil then
				gui:SetAttribute("HudWasEnabled", gui.Enabled)
			end
			gui.Enabled = false
		else
			if shouldRestoreGui(gui, forceShow) then
				gui.Enabled = true
			end
			gui:SetAttribute("HudWasEnabled", nil)
			gui:SetAttribute("WasEnabled", nil)
		end
	end
end

return UIStateService
