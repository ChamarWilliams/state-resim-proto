--!strict
local Clothing = {}

Clothing.Settings = {
	MoveCardsOnDrag = false,
	ScrollEnabled = true,
	RotateCharacterOnDrag = true,
	CardsInFront = false,
	CardYOffset = -80,
}

function Clothing.Build(context: any)
	local frame = context.Frames.Clothing
	return {
		Frame = frame,
		Container = frame:WaitForChild("CardContainer"),
		Items = context.Helpers.GetStarterArmorItems(),
		PreviewCharacter = context.PreviewCharacter,
		ApplyPreview = context.Helpers.ApplyArmorToCharacter,
		MoveCardsOnDrag = Clothing.Settings.MoveCardsOnDrag,
		ScrollEnabled = Clothing.Settings.ScrollEnabled,
		RotateCharacterOnDrag = Clothing.Settings.RotateCharacterOnDrag,
		CardsInFront = Clothing.Settings.CardsInFront,
		CardYOffset = Clothing.Settings.CardYOffset
	}
end

function Clothing.OnSelected(context: any, _itemId: string, data: any, _view: Instance?, selectedIndex: number?, _previousIndex: number?, direction: number?)
	local previewCharacter = context.GetPreviewCharacter()
	if previewCharacter then
		context.Helpers.ApplyArmorToCharacter(previewCharacter, data)
		context.SetPreviewCharacter(previewCharacter)
		context.MarkSectionDirty("Race")
	end

	if context.Menu then
		context.Helpers.UpdateClothingLabels(context.Frames.Clothing, context.Menu)
	end

	context.PlayerSession:FireServer("SetCustomizationIndex", "Clothing", selectedIndex or 1, direction or 0)
end

function Clothing.OnSectionChanged(context: any)
	if context.SetViewportFocus then
		context.SetViewportFocus("Character")
	end
	context.RebuildSectionIfDirty("Clothing")
	if context.Menu then
		context.Helpers.UpdateClothingLabels(context.Frames.Clothing, context.Menu)
	end
end

function Clothing.OnSectionLeaving(context: any)
	if context.Helpers and context.Helpers.FadeClothingLabels then
		context.Helpers.FadeClothingLabels(context.Frames.Clothing, false)
	end
end

return Clothing
