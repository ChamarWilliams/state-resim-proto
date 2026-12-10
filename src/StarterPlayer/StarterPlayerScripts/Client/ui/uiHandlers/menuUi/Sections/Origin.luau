--!strict
local Origin = {}

Origin.Settings = {
	MoveCardsOnDrag = true,
	ScrollEnabled = true,
	RotateCharacterOnDrag = true,
	CardsInFront = true,
	CardZIndexBase = 95,
	OpaqueCards = true,
	MinCardBackgroundTransparency = 0,
}

function Origin.Build(context: any)
	local frame = context.Frames.Origin
	return {
		Frame = frame,
		Container = frame:WaitForChild("CardContainer"),
		Items = context.Helpers.GetOrigins(),
		MoveCardsOnDrag = Origin.Settings.MoveCardsOnDrag,
		ScrollEnabled = Origin.Settings.ScrollEnabled,
		RotateCharacterOnDrag = Origin.Settings.RotateCharacterOnDrag,
		CardsInFront = Origin.Settings.CardsInFront,
		CardZIndexBase = Origin.Settings.CardZIndexBase,
		OpaqueCards = Origin.Settings.OpaqueCards,
		MinCardBackgroundTransparency = Origin.Settings.MinCardBackgroundTransparency
	}
end

function Origin.OnSelected(context: any, _itemId: string, data: any, _view: Instance?, selectedIndex: number?, _previousIndex: number?, direction: number?)
	context.PlayerSession:FireServer("SetCustomizationIndex", "Origin", selectedIndex or 1, direction or 0)
end

function Origin.OnSectionChanged(context: any)
	if context.SetViewportFocus then
		context.SetViewportFocus("Cards")
	end
end

return Origin
