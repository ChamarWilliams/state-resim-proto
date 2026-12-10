--!strict
local Race = {}

Race.Settings = {
	MoveCardsOnDrag = false,
	ScrollEnabled = true,
	RotateCharacterOnDrag = true,
	CardsInFront = false,
	CardYOffset = -80,
}

function Race.Build(context: any)
	local frame = context.Frames.Race
	local characterData = context.RefreshCharacterData and context.RefreshCharacterData() or context.CharacterData
	return {
		Frame = frame,
		Container = frame:WaitForChild("CardContainer"),
		Items = context.Helpers.GetRaceItems(characterData, context.Character),
		PreviewCharacter = context.PreviewCharacter,
		ApplyPreview = context.Helpers.ApplyRaceToCharacter,
		MoveCardsOnDrag = Race.Settings.MoveCardsOnDrag,
		ScrollEnabled = Race.Settings.ScrollEnabled,
		RotateCharacterOnDrag = Race.Settings.RotateCharacterOnDrag,
		CardsInFront = Race.Settings.CardsInFront,
		CardYOffset = Race.Settings.CardYOffset
	}
end

function Race.OnSelected(context: any, _itemId: string, data: any, _view: Instance?, selectedIndex: number?, _previousIndex: number?, direction: number?)
	print("[RaceSection] OnSelected", _itemId, data and data.Name, data and data.Variant)
	local previewCharacter = context.GetPreviewCharacter()
	if previewCharacter then
		print("[RaceSection] Applying to preview", previewCharacter:GetFullName())
		context.Helpers.ApplyRaceToCharacter(previewCharacter, data)
		context.SetPreviewCharacter(previewCharacter)
		context.MarkSectionDirty("Clothing")
	else
		print("[RaceSection] No preview character available")
	end

	context.PlayerSession:FireServer("SetCustomizationIndex", "Race", selectedIndex or data.Variant or 1, direction or 0)
	if context.Helpers and context.Helpers.UpdateRaceLabels then
		context.Helpers.UpdateRaceLabels(context.Frames.Race, context.Menu, data)
	end
end

function Race.OnSectionChanged(context: any)
	if context.SetViewportFocus then
		context.SetViewportFocus("Character")
	end
	context.RebuildSectionIfDirty("Race")
	if context.Helpers and context.Helpers.UpdateRaceLabels then
		context.Helpers.UpdateRaceLabels(context.Frames.Race, context.Menu)
	end
end

function Race.OnSectionLeaving(context: any)
	if context.Helpers and context.Helpers.FadeRaceLabels then
		context.Helpers.FadeRaceLabels(context.Frames.Race, false)
	end
end

return Race
