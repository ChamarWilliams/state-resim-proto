--!strict

--| Services |--
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

--| Modules |--
local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

--| Module |--
local CreditsUI = {}

--| Constants |--
local CURRENCY_CREDITS = "Credits"
local FADE_IN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FADE_OUT = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local HOLD_SECONDS = 4

--| Variables |--
local connections: {RBXScriptConnection} = {}
local pendingTotal: number? = nil
local activeGainItems = 0
local gainLayoutOrder = 0
local attributeSyncToken = 0
local lastCurrencyUpdateAt = 0

--| Local Functions |--
local function formatNumber(value: number): string
	local rounded = math.floor(math.abs(value) + 0.5)
	local text = tostring(rounded)
	local result = text

	while true do
		local nextResult, replacements = string.gsub(result, "^(-?%d+)(%d%d%d)", "%1,%2")
		result = nextResult
		if replacements == 0 then
			break
		end
	end

	return result
end

local function setTextTransparency(label: TextLabel, transparency: number)
	label.TextTransparency = transparency
	local stroke = label:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Transparency = transparency
	end
end

local function findCreditsRoot(playerGui: PlayerGui): GuiObject?
	local primaryUI = playerGui:FindFirstChild("PrimaryUI")
	local outerHUD = primaryUI and primaryUI:FindFirstChild("OuterHUD")
	local credits = outerHUD and outerHUD:FindFirstChild("Credits")
	return if credits and credits:IsA("GuiObject") then credits else nil
end

local function getRefs(playerGui: PlayerGui): (GuiObject?, TextLabel?, GuiObject?, TextLabel?)
	local root = findCreditsRoot(playerGui)
	if not root then
		return nil, nil, nil, nil
	end

	local value = root:FindFirstChild("Value")
	local list = root:FindFirstChild("CreditGainList")
	local template = list and list:FindFirstChild("Template")

	return root,
		if value and value:IsA("TextLabel") then value else nil,
		if list and list:IsA("GuiObject") then list else nil,
		if template and template:IsA("TextLabel") then template else nil
end

local function setTotal(playerGui: PlayerGui, total: number)
	local _, value = getRefs(playerGui)
	if value then
		value.Text = formatNumber(total)
	end
end

local function playCreditGainSound(root: GuiObject)
	local sound = root:FindFirstChild("CreditGain")
	if sound and sound:IsA("Sound") then
		SoundManager:Play(sound, root, SoundManager.Groups.UI)
	end
end

local function flushPendingTotal(playerGui: PlayerGui)
	if activeGainItems > 0 or not pendingTotal then
		return
	end

	setTotal(playerGui, pendingTotal)
	pendingTotal = nil
end

local function animateDelta(playerGui: PlayerGui, delta: number, total: number)
	local root, _, list, template = getRefs(playerGui)
	if not root or not list or not template then
		setTotal(playerGui, total)
		return
	end

	pendingTotal = total
	activeGainItems += 1
	playCreditGainSound(root)

	template.Visible = false
	local item = template:Clone()
	item.Name = "CreditGain"
	item.Visible = true
	item.Text = (delta >= 0 and "+ " or "- ") .. formatNumber(delta)
	gainLayoutOrder += 1
	item.LayoutOrder = gainLayoutOrder
	setTextTransparency(item, 1)
	item.Parent = list

	TweenService:Create(item, FADE_IN, {TextTransparency = 0}):Play()
	local stroke = item:FindFirstChildOfClass("UIStroke")
	if stroke then
		TweenService:Create(stroke, FADE_IN, {Transparency = 0}):Play()
	end

	task.delay(FADE_IN.Time + HOLD_SECONDS, function()
		if not item.Parent then
			activeGainItems = math.max(0, activeGainItems - 1)
			flushPendingTotal(playerGui)
			return
		end

		local outTween = TweenService:Create(item, FADE_OUT, {
			TextTransparency = 1,
		})
		if stroke then
			TweenService:Create(stroke, FADE_OUT, {Transparency = 1}):Play()
		end
		outTween:Play()
		outTween.Completed:Once(function()
			if item.Parent then
				item:Destroy()
			end
			activeGainItems = math.max(0, activeGainItems - 1)
			flushPendingTotal(playerGui)
		end)
	end)
end

local function getInitialCredits(player: Player, playerGui: PlayerGui): number
	local attributeCredits = player:GetAttribute("Credits")
	if typeof(attributeCredits) == "number" then
		return attributeCredits
	end

	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local getData = remotes and remotes:FindFirstChild("getData")
	if getData and getData:IsA("RemoteFunction") then
		local ok, data = pcall(function()
			return getData:InvokeServer()
		end)
		if ok and typeof(data) == "table" then
			local activeSlot = data.ActiveSlot or 1
			local slot = data.CharacterSlots and data.CharacterSlots[activeSlot]
			local credits = slot and slot.CharacterData and slot.CharacterData.Info and slot.CharacterData.Info.Credits
			if typeof(credits) == "number" then
				return credits
			end
		end
	end

	return 0
end

local function clearConnections()
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)
end

--| Module Functions |--
function CreditsUI.init(baseCtx)
	local player = baseCtx.player or Players.LocalPlayer
	local playerGui = baseCtx.playerGui or player:WaitForChild("PlayerGui")
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	local currencyUpdate = remotes and remotes:WaitForChild("CurrencyUpdate", 10)

	clearConnections()
	setTotal(playerGui, getInitialCredits(player, playerGui))

	table.insert(connections, player:GetAttributeChangedSignal("Credits"):Connect(function()
		local credits = player:GetAttribute("Credits")
		if typeof(credits) ~= "number" then
			return
		end

		attributeSyncToken += 1
		local token = attributeSyncToken

		task.delay(0.35, function()
			if token ~= attributeSyncToken then
				return
			end

			if activeGainItems > 0 then
				pendingTotal = credits
				return
			end

			if os.clock() - lastCurrencyUpdateAt >= 0.3 then
				setTotal(playerGui, credits)
			end
		end)
	end))

	table.insert(connections, playerGui.DescendantAdded:Connect(function(child)
		if child.Name == "Credits" or child.Name == "CreditGainList" or child.Name == "Value" then
			task.defer(function()
				setTotal(playerGui, pendingTotal or getInitialCredits(player, playerGui))
			end)
		end
	end))

	if currencyUpdate and currencyUpdate:IsA("RemoteEvent") then
		table.insert(connections, currencyUpdate.OnClientEvent:Connect(function(payload)
			if typeof(payload) ~= "table" or payload.Currency ~= CURRENCY_CREDITS then
				return
			end

			lastCurrencyUpdateAt = os.clock()

			local total = tonumber(payload.Total)
			if not total then
				return
			end

			local delta = tonumber(payload.Delta) or 0
			if delta == 0 then
				setTotal(playerGui, total)
			else
				animateDelta(playerGui, delta, total)
			end
		end))
	end
end

return CreditsUI
