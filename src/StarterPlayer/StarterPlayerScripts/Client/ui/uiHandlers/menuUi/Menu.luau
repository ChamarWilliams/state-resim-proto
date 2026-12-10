--!strict
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

type ConnectionLike = {
	Disconnect: () -> ()
}

type SignalObject = {
	Connections: {(...any) -> ()},
	Connect: (SignalObject, (...any) -> ()) -> ConnectionLike,
	Fire: (SignalObject, ...any) -> ()
}

local Signal = {}
Signal.__index = Signal

function Signal.new(): SignalObject
	return setmetatable({Connections = {}}, Signal) :: any
end

function Signal:Connect(callback: (...any) -> ()): ConnectionLike
	table.insert(self.Connections, callback)
	return {
		Disconnect = function()
			local index = table.find(self.Connections, callback)
			if index then
				table.remove(self.Connections, index)
			end
		end
	}
end

function Signal:Fire(...: any)
	for _, callback in ipairs(self.Connections) do
		task.spawn(callback, ...)
	end
end

export type MenuItem = {
	Id: string?,
	Name: string,
	Icon: string?,
	Description: string?,
	Desc: string?,
	Callback: ((any, any) -> ())?,
	[string]: any
}

export type MenuSection = {
	Frame: Instance?,
	Container: Instance,
	Template: Instance?,
	Items: {MenuItem},
	PreviewCharacter: Model?,
	ApplyPreview: ((Model, MenuItem) -> ())?,
	DragEnabled: boolean?,
	MoveCardsOnDrag: boolean?,
	ScrollEnabled: boolean?,
	RotateCharacterOnDrag: boolean?,
	CardsInFront: boolean?,
	CardZIndexBase: number?,
	OpaqueCards: boolean?,
	MinCardBackgroundTransparency: number?,
	EdgeFadeStart: number?,
	EdgeFadeEnd: number?,
	MaxEdgeTransparency: number?,
	CardYOffset: number?,
	CardWidth: number?,
	CardHeight: number?,
	CardStep: number?
}

export type MenuConfig = {
	Root: Instance?,
	Navigation: {[string]: Instance}?,
	Sections: {[string]: MenuSection},
	DefaultSection: string?,
	Theme: {[string]: any}?
}

local Menu = {}
Menu.__index = Menu

local DEFAULT_THEME = {
	DefaultColor = Color3.fromRGB(255, 255, 255),
	HoverColor = Color3.fromRGB(230, 246, 255),
	SelectedColor = Color3.fromRGB(255, 248, 205),
	TweenInfo = TweenInfo.new(0.24, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
}

local DEFAULT_CARD_WIDTH = 130
local DEFAULT_CARD_HEIGHT = 195
local DEFAULT_CARD_STEP = 155
local ORIGIN_CARD_WIDTH = 260
local ORIGIN_CARD_HEIGHT = 380
local ORIGIN_CARD_STEP = 280
local SHRINK_RATE = 0.15

local function setVisible(instance: Instance?, visible: boolean)
	if not instance then
		return
	end

	if instance:IsA("ScreenGui") then
		instance.Enabled = visible
	elseif instance:IsA("GuiObject") then
		instance.Visible = visible
	end
end

local function setVisualColor(instance: Instance, color: Color3)
	if instance:IsA("ImageButton") or instance:IsA("ImageLabel") then
		instance.ImageColor3 = color
	elseif instance:IsA("TextButton") or instance:IsA("TextLabel") then
		instance.TextColor3 = color
	elseif instance:IsA("Frame") then
		instance.BackgroundColor3 = color
	end
end

local function tweenVisualColor(instance: Instance, color: Color3, tweenInfo: TweenInfo)
	if instance:IsA("ImageButton") or instance:IsA("ImageLabel") then
		TweenService:Create(instance, tweenInfo, {ImageColor3 = color}):Play()
	elseif instance:IsA("TextButton") or instance:IsA("TextLabel") then
		TweenService:Create(instance, tweenInfo, {TextColor3 = color}):Play()
	elseif instance:IsA("Frame") then
		TweenService:Create(instance, tweenInfo, {BackgroundColor3 = color}):Play()
	end
end

local function getOrCreateScale(instance: Instance)
	if not instance:IsA("GuiObject") then
		return nil
	end

	local scale = instance:FindFirstChild("MenuInteractionScale")
	if scale and scale:IsA("UIScale") then
		return scale
	end

	scale = Instance.new("UIScale")
	scale.Name = "MenuInteractionScale"
	scale.Scale = 1
	scale.Parent = instance

	return scale
end

local function tweenScale(instance: Instance, scaleValue: number, tweenInfo: TweenInfo)
	local scale = getOrCreateScale(instance)
	if not scale then
		return
	end

	TweenService:Create(scale, tweenInfo, {Scale = scaleValue}):Play()
end

local function getCardLayout(sectionId: string, section: MenuSection)
	local isOrigin = sectionId == "Origin"
	local width = section.CardWidth or (isOrigin and ORIGIN_CARD_WIDTH or DEFAULT_CARD_WIDTH)
	local height = section.CardHeight or (isOrigin and ORIGIN_CARD_HEIGHT or DEFAULT_CARD_HEIGHT)
	local step = section.CardStep or (isOrigin and ORIGIN_CARD_STEP or DEFAULT_CARD_STEP)

	return width, height, step
end

local function positionCard(card: Instance, sectionId: string, section: MenuSection, index: number)
	if not card:IsA("GuiObject") then
		return
	end

	local width, height, step = getCardLayout(sectionId, section)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, (index - 1) * step, 0.5, 0)
	card.Size = UDim2.fromOffset(width, height)
	card.ZIndex = math.max(1, 20 - ((index - 1) * 2))
end

local function getPointerPosition(input: InputObject)
	return Vector2.new(input.Position.X, input.Position.Y)
end

local function pointInGuiObject(point: Vector2, guiObject: GuiObject)
	local position = guiObject.AbsolutePosition
	local size = guiObject.AbsoluteSize

	return point.X >= position.X and point.X <= position.X + size.X and point.Y >= position.Y and point.Y <= position.Y + size.Y
end

local function getPreviewModel(model: Instance)
	if model:IsA("Model") then
		return model:Clone()
	end

	if model:IsA("BasePart") then
		local wrapper = Instance.new("Model")
		local clone = model:Clone()
		clone.Parent = wrapper
		wrapper.PrimaryPart = clone
		return wrapper
	end

	local wrapper = Instance.new("Model")
	for _, child in ipairs(model:GetChildren()) do
		child:Clone().Parent = wrapper
	end

	if #wrapper:GetChildren() == 0 then
		wrapper:Destroy()
		return nil
	end

	return wrapper
end

local function setupViewportModel(card: Instance, model: any)
	if typeof(model) ~= "Instance" then
		return
	end

	local viewport = card:FindFirstChildWhichIsA("ViewportFrame", true)
	if not viewport then
		return
	end

	local worldModel = viewport:FindFirstChildWhichIsA("WorldModel")
	if not worldModel then
		worldModel = Instance.new("WorldModel")
		worldModel.Parent = viewport
	else
		worldModel:ClearAllChildren()
	end

	local clone = getPreviewModel(model)
	if not clone then
		return
	end

	clone.Parent = worldModel

	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
		end
	end

	local modelCFrame, modelSize = clone:GetBoundingBox()
	clone:PivotTo(CFrame.new(0, modelSize.Y * 0.5, 0) * (modelCFrame - modelCFrame.Position))

	local camera = viewport.CurrentCamera
	if not camera then
		camera = Instance.new("Camera")
		camera.Parent = viewport
		viewport.CurrentCamera = camera
	end

	local _, centeredSize = clone:GetBoundingBox()
	local maxSize = math.max(centeredSize.X, centeredSize.Y, centeredSize.Z, 1)
	local focus = Vector3.new(0, centeredSize.Y * 0.5, 0)
	local distance = maxSize * 1.8

	viewport.Ambient = Color3.fromRGB(180, 180, 180)
	viewport.LightColor = Color3.fromRGB(255, 255, 255)
	viewport.LightDirection = Vector3.new(-1, -1, -1)
	camera.FieldOfView = 35
	camera.CFrame = CFrame.new(focus + Vector3.new(0, maxSize * 0.15, distance), focus)
end

local function setupViewportCharacter(card: Instance, previewCharacter: Model?, item: MenuItem, applyPreview: ((Model, MenuItem) -> ())?)
	if not previewCharacter then
		return false
	end

	local viewport = card:FindFirstChildWhichIsA("ViewportFrame", true)
	if not viewport then
		return false
	end

	local worldModel = viewport:FindFirstChildWhichIsA("WorldModel")
	if not worldModel then
		worldModel = Instance.new("WorldModel")
		worldModel.Parent = viewport
	else
		worldModel:ClearAllChildren()
	end

	local clone = previewCharacter:Clone()
	clone.Parent = worldModel

	if applyPreview then
		applyPreview(clone, item)
	end

	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.LocalTransparencyModifier = 0
			descendant.Transparency = descendant.Name == "HumanoidRootPart" and 1 or descendant.Transparency
		elseif descendant:IsA("Decal") then
			descendant.Transparency = 0
		end
	end

	clone:PivotTo(CFrame.new(0, 1.45, 0))

	local camera = viewport.CurrentCamera
	if not camera then
		camera = Instance.new("Camera")
		camera.Parent = viewport
		viewport.CurrentCamera = camera
	end

	viewport.Ambient = Color3.fromRGB(180, 180, 180)
	viewport.LightColor = Color3.fromRGB(255, 255, 255)
	viewport.LightDirection = Vector3.new(-1, -1, -1)
	camera.FieldOfView = 38
	camera.CFrame = CFrame.new(Vector3.new(0, 0, -10), Vector3.new(0, 0, 0))

	return true
end

local function captureVisualProps(instance: Instance)
	local props: {[Instance]: {[string]: any}} = {}
	local targets = {instance}

	for _, obj in ipairs(instance:GetDescendants()) do
		table.insert(targets, obj)
	end

	for _, obj in ipairs(targets) do
		local itemProps: {[string]: any} = {}

		if obj:IsA("GuiObject") then
			itemProps.Visible = obj.Visible
			itemProps.BackgroundTransparency = obj.BackgroundTransparency
		end

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			itemProps.TextTransparency = obj.TextTransparency
			itemProps.TextStrokeTransparency = obj.TextStrokeTransparency
		end

		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") or obj:IsA("ViewportFrame") then
			itemProps.ImageTransparency = obj.ImageTransparency
		end

		if obj:IsA("UIStroke") then
			itemProps.Transparency = obj.Transparency
		end

		if next(itemProps) then
			props[obj] = itemProps
		end
	end

	return props
end

local function setHiddenVisualProps(props: {[Instance]: {[string]: any}})
	for obj, itemProps in pairs(props) do
		if obj:IsA("GuiObject") then
			obj.Visible = itemProps.Visible
			obj.BackgroundTransparency = 1
		end

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			obj.TextTransparency = 1
			obj.TextStrokeTransparency = 1
		end

		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") or obj:IsA("ViewportFrame") then
			obj.ImageTransparency = 1
		end

		if obj:IsA("UIStroke") then
			obj.Transparency = 1
		end
	end
end

local function setRenderTransparency(instance: Instance, transparency: number, minFrameTransparency: number?)
	if instance:IsA("Frame") then
		instance.BackgroundTransparency = math.max(minFrameTransparency or 0.33, transparency)
	elseif instance:IsA("ImageLabel") or instance:IsA("ImageButton") or instance:IsA("ViewportFrame") then
		instance.ImageTransparency = transparency
	elseif instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
		instance.TextTransparency = transparency
		instance.TextStrokeTransparency = transparency
	elseif instance:IsA("UIStroke") then
		instance.Transparency = transparency
	end
end

local function setCardRenderTransparency(card: Instance, transparency: number, minFrameTransparency: number?)
	setRenderTransparency(card, transparency, minFrameTransparency)

	for _, child in ipairs(card:GetDescendants()) do
		setRenderTransparency(child, transparency, minFrameTransparency)
	end
end

local function tweenToVisualProps(props: {[Instance]: {[string]: any}}, tweenInfo: TweenInfo)
	for obj, itemProps in pairs(props) do
		local tweenProps: {[string]: any} = {}

		if obj:IsA("GuiObject") then
			obj.Visible = itemProps.Visible
			tweenProps.BackgroundTransparency = itemProps.BackgroundTransparency
		end

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			tweenProps.TextTransparency = itemProps.TextTransparency
			tweenProps.TextStrokeTransparency = itemProps.TextStrokeTransparency
		end

		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") or obj:IsA("ViewportFrame") then
			tweenProps.ImageTransparency = itemProps.ImageTransparency
		end

		if obj:IsA("UIStroke") then
			tweenProps.Transparency = itemProps.Transparency
		end

		if next(tweenProps) then
			TweenService:Create(obj, tweenInfo, tweenProps):Play()
		end
	end
end

local function tweenToHiddenVisualProps(props: {[Instance]: {[string]: any}}, tweenInfo: TweenInfo)
	for obj in pairs(props) do
		local tweenProps: {[string]: any} = {}

		if obj:IsA("GuiObject") then
			tweenProps.BackgroundTransparency = 1
		end

		if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
			tweenProps.TextTransparency = 1
			tweenProps.TextStrokeTransparency = 1
		end

		if obj:IsA("ImageLabel") or obj:IsA("ImageButton") or obj:IsA("ViewportFrame") then
			tweenProps.ImageTransparency = 1
		end

		if obj:IsA("UIStroke") then
			tweenProps.Transparency = 1
		end

		if next(tweenProps) then
			TweenService:Create(obj, tweenInfo, tweenProps):Play()
		end
	end
end

function Menu.new(config: MenuConfig)
	local self = setmetatable({}, Menu)

	self.Root = config.Root
	self.Navigation = config.Navigation or {}
	self.Sections = config.Sections
	self.Theme = table.clone(DEFAULT_THEME)
	self.State = {
		Visible = false,
		ActiveSection = nil,
		SelectedItems = {},
		HoveredItem = nil
	}

	self.Cards = {}
	self.CardOrder = {}
	self.LastIndexes = {}
	self.Connections = {}
	self.SectionTweenInfo = TweenInfo.new(0.72, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	self.SectionExitTweenInfo = TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	self.SnapTweenInfo = TweenInfo.new(0.62, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	self.EntryOffset = Instance.new("NumberValue")
	self.EntryOffset.Value = 0
	self.VisualOffset = 1
	self.TargetOffset = 1
	self.ScrollVelocity = 0
	self.IsDraggingCards = false
	self.DragStartPos = nil
	self.DragStartOffset = 1
	self.DragThresholdMet = false
	self.CurrentSnapTween = nil
	self.CurrentSnapValue = nil
	self.SnapConnection = nil
	self.SnapToken = 0
	self.EntryTween = nil
	self.EntryOffsetSectionId = nil
	self.IsTransitioning = false

	self.OnOpen = Signal.new()
	self.OnClose = Signal.new()
	self.OnItemHover = Signal.new()
	self.OnItemSelected = Signal.new()
	self.OnSectionLeaving = Signal.new()
	self.OnSectionChanged = Signal.new()

	self.EntryOffset.Parent = self.Root or script

	if config.Theme then
		self:SetTheme(config.Theme)
	end

	self:Build()

	if config.DefaultSection then
		self:SelectSection(config.DefaultSection)
	else
		self:ClearSection()
	end

	return self
end

function Menu:Build()
	for sectionId, section in pairs(self.Sections) do
		self.Cards[sectionId] = {}
		self.CardOrder[sectionId] = {}
		self.LastIndexes[sectionId] = 1
		self:BuildSection(sectionId, section)
	end

	for sectionId, button in pairs(self.Navigation) do
		if button:IsA("GuiButton") then
			table.insert(self.Connections, button.MouseButton1Click:Connect(function()
				self:SelectSection(sectionId)
			end))

			table.insert(self.Connections, button.MouseEnter:Connect(function()
				if self.State.ActiveSection ~= sectionId then
					tweenVisualColor(button, self.Theme.HoverColor, self.Theme.TweenInfo)
					tweenScale(button, 1.06, self.Theme.TweenInfo)
				end
			end))

			table.insert(self.Connections, button.MouseLeave:Connect(function()
				if self.State.ActiveSection ~= sectionId then
					tweenVisualColor(button, self.Theme.DefaultColor, self.Theme.TweenInfo)
					tweenScale(button, 1, self.Theme.TweenInfo)
				end
			end))
		end
	end

	table.insert(self.Connections, RunService.RenderStepped:Connect(function(dt)
		self:UpdateGallery(dt)
	end))

	self:BindGalleryInput()
end

function Menu:BuildSection(sectionId: string, section: MenuSection)
	local container = section.Container
	local template = section.Template or container:FindFirstChild("CardTemplate")

	if not container:IsA("GuiObject") or not template then
		return
	end

	setVisible(template, false)

	local items = section.Items or {}
	if #items > 0 then
		for index, item in ipairs(items) do
			self:CreateItem(sectionId, item, template, container, index)
		end
	else
		local index = 0
		for _, item in pairs(items) do
			index += 1
			self:CreateItem(sectionId, item, template, container, index)
		end
	end

	if self.State.ActiveSection == sectionId and not self.IsTransitioning then
		self:UpdateGallery(0)
	end
end

function Menu:CreateItem(sectionId: string, item: MenuItem, template: Instance, container: Instance, index: number)
	local section = self.Sections[sectionId]
	local baseId = item.Id or item.Name
	local id = baseId
	local card = template:Clone()

	if self.Cards[sectionId][id] then
		id = tostring(baseId) .. "_" .. tostring(index)
	end

	card.Name = "Card_" .. tostring(id)
	card.Parent = container
	setVisible(card, true)
	positionCard(card, sectionId, section, index)

	local title = card:FindFirstChild("Title", true) or card:FindFirstChildWhichIsA("TextLabel", true)
	if title and title:IsA("TextLabel") then
		title.Text = item.Name
	end

	local icon = card:FindFirstChild("Icon", true)
	if icon and (icon:IsA("ImageLabel") or icon:IsA("ImageButton")) and item.Icon then
		icon.Image = item.Icon
	end

	local description = card:FindFirstChild("Description", true)
	if description and description:IsA("TextLabel") then
		description.Text = item.Description or item.Desc or ""
	end

	if not setupViewportCharacter(card, section.PreviewCharacter, item, section.ApplyPreview) then
		setupViewportModel(card, item.Model)
	end

	local button = card:FindFirstChildWhichIsA("GuiButton", true)

	local cardData = {
		Id = id,
		Data = item,
		View = card,
		Index = index,
		OriginalPosition = card:IsA("GuiObject") and card.Position or nil,
		OriginalProps = captureVisualProps(card)
	}

	self.Cards[sectionId][id] = cardData
	table.insert(self.CardOrder[sectionId], cardData)

	if card:IsA("GuiObject") then
		card.Visible = false
	end

	if button then
		table.insert(self.Connections, button.MouseEnter:Connect(function()
			self.State.HoveredItem = id
			self.OnItemHover:Fire(sectionId, id, item, card)
		end))

		table.insert(self.Connections, button.MouseButton1Click:Connect(function()
			if self.DragThresholdMet then
				return
			end
			self:SnapToIndex(sectionId, index)
		end))
	elseif card:IsA("GuiButton") then
		table.insert(self.Connections, card.MouseEnter:Connect(function()
			self.State.HoveredItem = id
			self.OnItemHover:Fire(sectionId, id, item, card)
		end))

		table.insert(self.Connections, card.MouseButton1Click:Connect(function()
			if self.DragThresholdMet then
				return
			end
			self:SnapToIndex(sectionId, index)
		end))
	end

	return card
end

function Menu:SelectSection(sectionId: string)
	if not self.Sections[sectionId] then
		return self
	end

	if self.State.ActiveSection == sectionId or self.IsTransitioning then
		return self
	end

	local previousSection = self.State.ActiveSection
	self.IsTransitioning = true

	for id, button in pairs(self.Navigation) do
		local color = id == sectionId and self.Theme.SelectedColor or self.Theme.DefaultColor
		tweenVisualColor(button, color, self.Theme.TweenInfo)
		if id == sectionId then
			tweenScale(button, 1.09, self.Theme.TweenInfo)
		else
			tweenScale(button, 1, self.Theme.TweenInfo)
		end
	end

	task.spawn(function()
		if previousSection then
			self.OnSectionLeaving:Fire(previousSection, sectionId)
			self:AnimateSectionOut(previousSection)
			task.wait(self.SectionExitTweenInfo.Time)
			local previousConfig = self.Sections[previousSection]
			if previousConfig then
				setVisible(previousConfig.Frame or previousConfig.Container, false)
			end
		end

		self.State.ActiveSection = sectionId

		for id, section in pairs(self.Sections) do
			setVisible(section.Frame or section.Container, id == sectionId)
		end

		self.OnSectionChanged:Fire(sectionId)
		self:AnimateSectionIn(sectionId)
		task.wait(self.SectionTweenInfo.Time)
		self.IsTransitioning = false
	end)

	return self
end

function Menu:ClearSection()
	self.State.ActiveSection = nil
	self.IsTransitioning = false
	self:StopActiveSnap()
	self:StopEntryTween()
	self.EntryOffset.Value = 0

	for _, section in pairs(self.Sections) do
		setVisible(section.Frame or section.Container, false)
	end

	for _, button in pairs(self.Navigation) do
		tweenVisualColor(button, self.Theme.DefaultColor, self.Theme.TweenInfo)
		tweenScale(button, 1, self.Theme.TweenInfo)
	end

	for _, cards in pairs(self.CardOrder) do
		for _, cardData in ipairs(cards) do
			local view = cardData.View
			if view:IsA("GuiObject") then
				view.Visible = false
			end
		end
	end

	return self
end

function Menu:StopActiveSnap()
	self.SnapToken = (self.SnapToken or 0) + 1

	local snapTween = self.CurrentSnapTween
	self.CurrentSnapTween = nil

	if snapTween then
		snapTween:Cancel()
	end

	if self.SnapConnection then
		self.SnapConnection:Disconnect()
		self.SnapConnection = nil
	end

	if self.CurrentSnapValue then
		self.CurrentSnapValue:Destroy()
		self.CurrentSnapValue = nil
	end
end

function Menu:StopEntryTween()
	if self.EntryTween then
		self.EntryTween:Cancel()
		self.EntryTween = nil
	end

	self.EntryOffsetSectionId = nil
end

function Menu:GetActiveCardCount()
	local activeSection = self.State.ActiveSection
	local cards = activeSection and self.CardOrder[activeSection]

	return cards and #cards or 0
end

function Menu:GetActiveContainer()
	local activeSection = self.State.ActiveSection
	local section = activeSection and self.Sections[activeSection]
	local container = section and section.Container

	if container and container:IsA("GuiObject") then
		return container
	end

	return nil
end

function Menu:UpdateSelectedFromIndex(sectionId: string, index: number)
	local cards = self.CardOrder[sectionId]
	local cardData = cards and cards[index]

	if not cardData then
		return self
	end

	local previousIndex = self.LastIndexes[sectionId] or index
	local direction = math.clamp(index - previousIndex, -1, 1)
	self.LastIndexes[sectionId] = index
	self.State.SelectedItems[sectionId] = cardData.Id
	self.OnItemSelected:Fire(sectionId, cardData.Id, cardData.Data, cardData.View, index, previousIndex, direction)

	return self
end

function Menu:SnapToIndex(sectionId: string, index: number)
	local cards = self.CardOrder[sectionId]
	if not cards or #cards == 0 then
		return self
	end

	local startOffset = self.VisualOffset
	self:StopActiveSnap()
	self.ScrollVelocity = 0
	self.TargetOffset = startOffset
	self.VisualOffset = startOffset

	local targetIndex = math.clamp(index, 1, #cards)
	local snapValue = Instance.new("NumberValue")
	snapValue.Value = startOffset

	self.SnapToken = (self.SnapToken or 0) + 1
	local snapToken = self.SnapToken
	local snapTween = TweenService:Create(snapValue, self.SnapTweenInfo, {Value = targetIndex})

	self.CurrentSnapTween = snapTween
	self.CurrentSnapValue = snapValue
	self.SnapConnection = RunService.RenderStepped:Connect(function()
		if self.SnapToken ~= snapToken then
			return
		end

		self.TargetOffset = snapValue.Value
		self.VisualOffset = snapValue.Value
	end)

	snapTween.Completed:Connect(function(playbackState)
		if self.SnapToken ~= snapToken or self.CurrentSnapTween ~= snapTween then
			snapValue:Destroy()
			return
		end

		self.CurrentSnapTween = nil
		self.CurrentSnapValue = nil
		if self.SnapConnection then
			self.SnapConnection:Disconnect()
			self.SnapConnection = nil
		end

		if playbackState ~= Enum.PlaybackState.Completed then
			snapValue:Destroy()
			return
		end

		self.TargetOffset = targetIndex
		self.VisualOffset = targetIndex
		self:UpdateSelectedFromIndex(sectionId, targetIndex)
		snapValue:Destroy()
	end)

	snapTween:Play()

	return self
end

function Menu:SnapToNearest()
	local activeSection = self.State.ActiveSection
	local cards = activeSection and self.CardOrder[activeSection]

	if not activeSection or not cards or #cards == 0 then
		return self
	end

	return self:SnapToIndex(activeSection, math.clamp(math.round(self.TargetOffset), 1, #cards))
end

function Menu:BindGalleryInput()
	table.insert(self.Connections, UserInputService.InputBegan:Connect(function(input)
		if self.IsTransitioning or not self.State.ActiveSection then
			return
		end

		local activeSection = self.State.ActiveSection
		local section = self.Sections[activeSection]
		if section and (section.DragEnabled == false or section.MoveCardsOnDrag == false) then
			return
		end

		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end

		local container = self:GetActiveContainer()
		if not container then
			return
		end

		local position = getPointerPosition(input)
		if not pointInGuiObject(position, container) then
			return
		end

		self.IsDraggingCards = true
		self.DragStartPos = position
		self.DragStartOffset = self.TargetOffset
		self.DragThresholdMet = false
		self:StopEntryTween()
		self.EntryOffset.Value = 0
	end))

	table.insert(self.Connections, UserInputService.InputChanged:Connect(function(input)
		local activeSection = self.State.ActiveSection
		local cards = activeSection and self.CardOrder[activeSection]

		if not activeSection or not cards or #cards == 0 or self.IsTransitioning then
			return
		end

		local section = self.Sections[activeSection]
		if section and input.UserInputType == Enum.UserInputType.MouseWheel and section.ScrollEnabled == false then
			return
		end

		if section and input.UserInputType ~= Enum.UserInputType.MouseWheel and (section.DragEnabled == false or section.MoveCardsOnDrag == false) then
			return
		end

		if input.UserInputType == Enum.UserInputType.MouseWheel then
			self:StopActiveSnap()
			self:StopEntryTween()
			self.EntryOffset.Value = 0
			local wheelDirection = input.Position.Z > 0 and -0.5 or 0.5
			self.ScrollVelocity = math.clamp(self.ScrollVelocity + wheelDirection, -2, 2)
			return
		end

		if not self.IsDraggingCards or not self.DragStartPos then
			return
		end

		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end

		local position = getPointerPosition(input)
		local deltaX = position.X - self.DragStartPos.X

		if not self.DragThresholdMet and math.abs(deltaX) > 10 then
			self.DragThresholdMet = true
		end

		if self.DragThresholdMet then
			local _, _, step = getCardLayout(activeSection, section)
			self:StopActiveSnap()
			self.TargetOffset = self.DragStartOffset - (deltaX / step)
		end
	end))

	table.insert(self.Connections, UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end

		if self.IsDraggingCards and self.DragThresholdMet then
			self:SnapToNearest()
		end

		self.IsDraggingCards = false
		self.DragStartPos = nil
		self.DragThresholdMet = false
	end))
end

function Menu:AnimateSectionOut(sectionId: string)
	local cards = self.CardOrder[sectionId]
	if not cards then
		return self
	end

	self:StopEntryTween()
	self.EntryOffsetSectionId = sectionId
	self.EntryTween = TweenService:Create(self.EntryOffset, self.SectionExitTweenInfo, {Value = 360})
	self.EntryTween:Play()

	for _, cardData in ipairs(cards) do
		local originalProps = cardData.OriginalProps
		if originalProps then
			tweenToHiddenVisualProps(originalProps, self.SectionExitTweenInfo)
		end
	end

	return self
end

function Menu:AnimateSectionIn(sectionId: string)
	local cards = self.CardOrder[sectionId]
	if not cards then
		return self
	end

	local section = self.Sections[sectionId]
	local zIndexBase = section and (section.CardZIndexBase or (section.CardsInFront and 80 or 20)) or 20

	if section and section.CardsInFront then
		for _, layer in ipairs({section.Frame, section.Container}) do
			if layer and layer:IsA("GuiObject") then
				layer.ZIndex = zIndexBase
			end
		end
	end

	local startIndex = self.LastIndexes[sectionId] or 1
	self.VisualOffset = startIndex + 2.75
	self.TargetOffset = startIndex
	self.ScrollVelocity = 0
	self:StopEntryTween()
	self.EntryOffsetSectionId = sectionId
	self.EntryOffset.Value = 360

	for _, cardData in ipairs(cards) do
		local view = cardData.View
		local originalProps = cardData.OriginalProps

		if view:IsA("GuiObject") and originalProps then
			if section and section.CardsInFront then
				view.ZIndex = zIndexBase
				for _, descendant in ipairs(view:GetDescendants()) do
					if descendant:IsA("GuiObject") then
						descendant.ZIndex = math.max(descendant.ZIndex, zIndexBase)
					end
				end
			end
			view.Visible = true
			setHiddenVisualProps(originalProps)
		end
	end

	self:UpdateGallery(0)
	local entryTween = TweenService:Create(self.EntryOffset, self.SectionTweenInfo, {Value = 0})
	self.EntryTween = entryTween
	entryTween.Completed:Connect(function()
		if self.EntryTween ~= entryTween then
			return
		end
		self.EntryOffset.Value = 0
		self.EntryTween = nil
		if self.EntryOffsetSectionId == sectionId then
			self.EntryOffsetSectionId = nil
		end
	end)
	entryTween:Play()

	return self
end

function Menu:UpdateGallery(dt: number)
	local activeSection = self.State.ActiveSection
	local cards = activeSection and self.CardOrder[activeSection]
	local section = activeSection and self.Sections[activeSection]

	if not activeSection or not cards or not section or #cards == 0 then
		return self
	end

	if not self.IsDraggingCards and not self.CurrentSnapTween and not self.IsTransitioning then
		if math.abs(self.ScrollVelocity) > 0.001 then
			self.TargetOffset += self.ScrollVelocity
			self.ScrollVelocity *= 0.6

			if self.TargetOffset < 1 or self.TargetOffset > #cards then
				self.ScrollVelocity *= 0.5
				self.TargetOffset = math.clamp(self.TargetOffset, 0.5, #cards + 0.5)
			end
		elseif math.abs(self.ScrollVelocity) > 0 then
			self.ScrollVelocity = 0
			self:SnapToNearest()
		end
	end

	self.VisualOffset += (self.TargetOffset - self.VisualOffset) * math.clamp(dt * 9, 0, 1)

	local width, height, step = getCardLayout(activeSection, section)
	local sideCardCount = section.VisibleSideCount or 2
	local visibleRange = sideCardCount + 1
	local entryOffset = self.EntryOffsetSectionId == activeSection and self.EntryOffset.Value or 0
	local fadeStart = section.EdgeFadeStart or 0.85
	local fadeEnd = math.max(section.EdgeFadeEnd or (visibleRange - 0.15), fadeStart + 0.01)
	local maxEdgeTransparency = section.MaxEdgeTransparency or 1
	local minFrameTransparency = section.MinCardBackgroundTransparency
	if minFrameTransparency == nil and section.OpaqueCards then
		minFrameTransparency = 0
	end

	for index, cardData in ipairs(cards) do
		local view = cardData.View
		if view:IsA("GuiObject") then
			local relativePosition = index - self.VisualOffset
			local absOffset = math.abs(relativePosition)
			local visible = absOffset <= visibleRange

			view.Visible = visible

			if visible then
				local focus = 1 - math.clamp(absOffset, 0, 1)
				local scale = 0.68 + (0.32 * math.clamp(1 - (absOffset * 0.32), 0, 1))
				local lift = 0
				local transitionAlpha = math.clamp(entryOffset / 100, 0, 1)
				local edgeAlpha = math.clamp((absOffset - fadeStart) / (fadeEnd - fadeStart), 0, 1) * maxEdgeTransparency
				local renderAlpha = math.max(transitionAlpha, edgeAlpha)
				local zIndexBase = section.CardZIndexBase or (section.CardsInFront and 80 or 20)

				view.ZIndex = zIndexBase + math.floor(focus * 12) - math.floor(absOffset * 2)
				view.Position = UDim2.new(0.5, relativePosition * step, 0.5, entryOffset + (section.CardYOffset or 0) + lift)
				view.Size = UDim2.fromOffset(width * scale, height * scale)
				view.Rotation = math.clamp(relativePosition * -2.5, -7, 7)

				setCardRenderTransparency(view, renderAlpha, minFrameTransparency)
			end
		end
	end

	return self
end

function Menu:SelectItem(sectionId: string, itemId: string)
	local section = self.Sections[sectionId]
	local cardData = self.Cards[sectionId] and self.Cards[sectionId][itemId]

	if not section or not cardData then
		return self
	end

	self.State.SelectedItems[sectionId] = itemId
	local previousIndex = self.LastIndexes[sectionId] or (cardData.Index or 1)
	local selectedIndex = cardData.Index or previousIndex
	local direction = math.clamp(selectedIndex - previousIndex, -1, 1)
	if cardData.Index then
		self.LastIndexes[sectionId] = cardData.Index
	end

	for id, card in pairs(self.Cards[sectionId]) do
		local selected = id == itemId
		setVisualColor(card.View, selected and self.Theme.SelectedColor or self.Theme.DefaultColor)
	end

	if cardData.Data.Callback then
		cardData.Data.Callback(cardData.Data, self)
	end

	self.OnItemSelected:Fire(sectionId, itemId, cardData.Data, cardData.View, selectedIndex, previousIndex, direction)

	return self
end

function Menu:SetTheme(theme: {[string]: any})
	for key, value in pairs(theme) do
		self.Theme[key] = value
	end

	for sectionId, cards in pairs(self.Cards or {}) do
		for itemId, card in pairs(cards) do
			local selected = self.State.SelectedItems[sectionId] == itemId
			setVisualColor(card.View, selected and self.Theme.SelectedColor or self.Theme.DefaultColor)
		end
	end

	return self
end

function Menu:UpdateItem(sectionId: string, itemId: string, data: {[string]: any})
	local cardData = self.Cards[sectionId] and self.Cards[sectionId][itemId]

	if not cardData then
		return self
	end

	for key, value in pairs(data) do
		cardData.Data[key] = value
	end

	local view = cardData.View
	local title = view:FindFirstChild("Title", true) or view:FindFirstChildWhichIsA("TextLabel", true)
	local icon = view:FindFirstChild("Icon", true)
	local description = view:FindFirstChild("Description", true)

	if title and title:IsA("TextLabel") and data.Name then
		title.Text = data.Name
	end

	if icon and (icon:IsA("ImageLabel") or icon:IsA("ImageButton")) and data.Icon then
		icon.Image = data.Icon
	end

	if description and description:IsA("TextLabel") and (data.Description or data.Desc) then
		description.Text = data.Description or data.Desc
	end

	return self
end

function Menu:ToggleVisibility(visible: boolean)
	self.State.Visible = visible
	setVisible(self.Root, visible)

	if visible then
		self.OnOpen:Fire()
	else
		self.OnClose:Fire()
	end

	return self
end

function Menu:Open()
	return self:ToggleVisibility(true)
end

function Menu:Close()
	return self:ToggleVisibility(false)
end

function Menu:GetSelected(sectionId: string)
	return self.State.SelectedItems[sectionId]
end

function Menu:GetHovered()
	return self.State.HoveredItem
end

function Menu:Destroy()
	for _, connection in ipairs(self.Connections) do
		connection:Disconnect()
	end

	for _, cards in pairs(self.Cards) do
		for _, card in pairs(cards) do
			card.View:Destroy()
		end
	end

	table.clear(self.Connections)
	table.clear(self.Cards)
	table.clear(self.CardOrder)
end

return Menu
