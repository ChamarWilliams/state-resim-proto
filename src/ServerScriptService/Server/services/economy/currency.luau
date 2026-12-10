--!strict

--| Services |--
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

--| Modules |--
local DataService = require(ServerScriptService.Server.services.data.data)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)
local RemoteRegistry = require(ServerScriptService.Server.services.NetworkService.network.remotes)

--| Module |--
local CurrencyService = {}

--| Constants |--
local ECONOMY_CONFIG = GameConfig.Economy
local CREDIT_CONFIG = ECONOMY_CONFIG.Currencies.Credits
local CURRENCY_CREDITS = "Credits"

--| Variables |--
local initialized = false
local currencyUpdateRemote: RemoteEvent
local currencyRequestRemote: RemoteEvent
local droppedFolder: Folder
local lastInteractionAt: {[Player]: number} = {}
local liveDropsById: {[string]: Instance} = {}

--| Local Functions |--
local function formatDropName(currency: string, amount: number): string
	return currency .. "_" .. tostring(amount)
end

local function getCharacterInfo(player: Player): any?
	local characterData = DataService:GetActiveCharacterData(player)
	return characterData and characterData.Info or nil
end

local function sanitizeAmount(amount: any): number?
	if typeof(amount) ~= "number" then
		return nil
	end

	if amount ~= amount or amount == math.huge or amount == -math.huge then
		return nil
	end

	local rounded = math.floor(amount)
	if rounded <= 0 then
		return nil
	end

	return rounded
end

local function getCredits(player: Player): number
	local info = getCharacterInfo(player)
	if not info then
		return 0
	end

	local credits = tonumber(info.Credits) or 0
	return math.max(0, math.floor(credits))
end

local function setCredits(player: Player, value: number)
	local info = getCharacterInfo(player)
	if not info then
		return
	end

	local total = math.max(0, math.floor(value))
	info.Credits = total
	player:SetAttribute("Credits", total)
	DataService:MarkDirty(player)
end

local function fireCurrencyUpdate(player: Player, currency: string, delta: number, total: number, reason: string?, itemId: string?)
	if not currencyUpdateRemote then
		return
	end

	currencyUpdateRemote:FireClient(player, {
		Currency = currency,
		Delta = delta,
		Total = total,
		Reason = reason or "CurrencyChanged",
		ItemId = itemId,
	})
end

local function canInteract(player: Player, cooldown: number): boolean
	local now = os.clock()
	local last = lastInteractionAt[player] or 0
	if (now - last) < cooldown then
		return false
	end

	lastInteractionAt[player] = now
	return true
end

local function getDropFolder(): Folder
	local existing = Workspace:FindFirstChild(ECONOMY_CONFIG.DroppedItemFolderName)
	if existing and existing:IsA("Folder") then
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = ECONOMY_CONFIG.DroppedItemFolderName
	folder.Parent = Workspace
	return folder
end

local function makeUniqueItemId(): string
	local id = HttpService:GenerateGUID(false)
	while liveDropsById[id] ~= nil do
		id = HttpService:GenerateGUID(false)
	end
	return id
end

local function registerDrop(itemId: string, instance: Instance)
	local existing = liveDropsById[itemId]
	if existing and existing.Parent then
		existing:Destroy()
	end

	liveDropsById[itemId] = instance
	instance.Destroying:Connect(function()
		if liveDropsById[itemId] == instance then
			liveDropsById[itemId] = nil
		end
	end)
end

local function makeCreditDrop(player: Player, amount: number): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end

	local itemId = makeUniqueItemId()
	local drop = Instance.new("Part")
	drop.Name = formatDropName(CURRENCY_CREDITS, amount)
	drop.Shape = Enum.PartType.Cylinder
	drop.Size = Vector3.new(0.25, 1.6, 1.6)
	drop.Color = Color3.fromRGB(226, 190, 92)
	drop.Material = Enum.Material.Metal
	drop.CanCollide = true
	drop.CanTouch = false
	drop.CanQuery = true
	drop.CFrame = root.CFrame * CFrame.new(0, -1.5, -4) * CFrame.Angles(0, 0, math.rad(90))
	drop:SetAttribute("ItemId", itemId)
	drop:SetAttribute("ItemType", "Currency")
	drop:SetAttribute("Currency", CURRENCY_CREDITS)
	drop:SetAttribute("Amount", amount)
	drop:SetAttribute("OwnerUserId", player.UserId)
	drop.Parent = droppedFolder

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ActionText = CREDIT_CONFIG.DropPromptText
	prompt.ObjectText = CREDIT_CONFIG.DropPromptObjectText
	prompt.MaxActivationDistance = CREDIT_CONFIG.DropPromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = drop

	local claimed = false
	prompt.Triggered:Connect(function(collector: Player)
		if claimed or not collector or not collector.Parent then
			return
		end
		if not canInteract(collector, ECONOMY_CONFIG.CreditPickupCooldownSeconds) then
			return
		end
		if liveDropsById[itemId] ~= drop then
			drop:Destroy()
			return
		end

		claimed = true
		prompt.Enabled = false
		CurrencyService:AddCredits(collector, amount, "PickupCredits", itemId)
		drop:Destroy()
	end)

	registerDrop(itemId, drop)
	Debris:AddItem(drop, ECONOMY_CONFIG.DroppedItemLifetimeSeconds)
	return drop
end

local function canCreateCreditDrop(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart") and root.Parent ~= nil
end

local function handleRequest(player: Player, action: any, payload: any)
	if action ~= "DropCredits" then
		return
	end

	if not canInteract(player, ECONOMY_CONFIG.CreditDropCooldownSeconds) then
		return
	end

	local amount = sanitizeAmount(payload and payload.Amount)
	if not amount then
		return
	end

	amount = math.clamp(amount, CREDIT_CONFIG.MinimumDropAmount, CREDIT_CONFIG.MaximumDropAmount)
	if not canCreateCreditDrop(player) then
		return
	end

	if CurrencyService:RemoveCredits(player, amount, "DropCredits") then
		makeCreditDrop(player, amount)
	end
end

--| Module Functions |--
function CurrencyService:GetCredits(player: Player): number
	return getCredits(player)
end

function CurrencyService:SetCredits(player: Player, amount: number, reason: string?)
	local resolved = sanitizeAmount(amount) or 0
	setCredits(player, resolved)
	fireCurrencyUpdate(player, CURRENCY_CREDITS, 0, resolved, reason or "SetCredits", nil)
end

function CurrencyService:AddCredits(player: Player, amount: number, reason: string?, itemId: string?): boolean
	local resolved = sanitizeAmount(amount)
	if not resolved then
		return false
	end

	local total = getCredits(player) + resolved
	setCredits(player, total)
	fireCurrencyUpdate(player, CURRENCY_CREDITS, resolved, total, reason or "AddCredits", itemId)
	return true
end

function CurrencyService:RemoveCredits(player: Player, amount: number, reason: string?, itemId: string?): boolean
	local resolved = sanitizeAmount(amount)
	if not resolved then
		return false
	end

	local current = getCredits(player)
	if current < resolved then
		return false
	end

	local total = current - resolved
	setCredits(player, total)
	fireCurrencyUpdate(player, CURRENCY_CREDITS, -resolved, total, reason or "RemoveCredits", itemId)
	return true
end

function CurrencyService:Init()
	if initialized then
		return
	end
	initialized = true

	droppedFolder = getDropFolder()
	currencyUpdateRemote = RemoteRegistry:GetEvent("CurrencyUpdate")
	currencyRequestRemote = RemoteRegistry:GetEvent("CurrencyRequest")
	currencyRequestRemote.OnServerEvent:Connect(handleRequest)

	Players.PlayerAdded:Connect(function(player)
		task.spawn(function()
			while player.Parent and not DataService:IsDataLoaded(player) do
				task.wait(0.2)
			end
			if player.Parent then
				player:SetAttribute("Credits", getCredits(player))
				fireCurrencyUpdate(player, CURRENCY_CREDITS, 0, getCredits(player), "InitialSync", nil)
			end
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastInteractionAt[player] = nil
	end)

	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			if DataService:IsDataLoaded(player) then
				player:SetAttribute("Credits", getCredits(player))
				fireCurrencyUpdate(player, CURRENCY_CREDITS, 0, getCredits(player), "InitialSync", nil)
			end
		end)
	end
end

return CurrencyService
