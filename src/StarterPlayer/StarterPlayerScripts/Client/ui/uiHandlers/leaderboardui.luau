--!strict
local LeaderboardManager = {}

local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local HOVER_COLOR = Color3.fromRGB(192, 192, 192)
local NORMAL_COLOR = Color3.fromRGB(255, 255, 255)
local TWEEN_INFO = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

local leaderboard: ScrollingFrame?
local rowTemplate: ImageLabel?
local hideTween: Tween?
local showTween: Tween?
local leaderboardVisible = true
local rebuildToken = 0
local initialized = false
local connections: {RBXScriptConnection} = {}

local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes")
local GetLeaderboardSnapshot = RemotesFolder:WaitForChild("GetLeaderboardSnapshot") :: RemoteFunction
local GetSettings = RemotesFolder:WaitForChild("GetSettings") :: RemoteFunction

local function setupRowInteractions(row: ImageLabel)
	local nameLabel = row:FindFirstChild("PlayerName") :: TextLabel?
	local rankLabel = row:FindFirstChild("Rank") :: TextLabel?
	if not nameLabel or not rankLabel then
		return
	end

	row.MouseEnter:Connect(function()
		nameLabel.TextColor3 = HOVER_COLOR
		nameLabel.Text = row:GetAttribute("UserName") or ""
		rankLabel.Text = ""
	end)

	row.MouseLeave:Connect(function()
		local rankValue = row:GetAttribute("RankValue") or 0
		nameLabel.TextColor3 = NORMAL_COLOR
		nameLabel.Text = row:GetAttribute("FullName") or ""
		rankLabel.Text = (rankValue ~= 0) and tostring(rankValue) or ""
	end)
end

function LeaderboardManager.rebuild(passedSettings: any?)
	if not leaderboard or not rowTemplate then return end
	rebuildToken += 1
	local token = rebuildToken

	for _, child in ipairs(leaderboard:GetChildren()) do
		if child:IsA("GuiObject") and child ~= rowTemplate and not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end

	local okEntries, entries = pcall(function() return GetLeaderboardSnapshot:InvokeServer() end)
	if not okEntries or type(entries) ~= "table" then
		warn("[LB] Failed to fetch leaderboard entries")
		return
	end
	if token ~= rebuildToken then
		return
	end

	local settings = {}
	if passedSettings then
		settings = passedSettings
	else
		local okSettings, settingsBundle = pcall(function() return GetSettings:InvokeServer() end)
		if okSettings and type(settingsBundle) == "table" then
			settings = settingsBundle.Settings or settingsBundle
		end
	end
	if token ~= rebuildToken then
		return
	end

	local dedupedEntries = {}
	local seenUserIds = {}
	for _, entry in ipairs(entries) do
		local userId = tostring(entry.userId or entry.username or entry.name or "")
		if userId ~= "" and not seenUserIds[userId] then
			seenUserIds[userId] = true
			table.insert(dedupedEntries, entry)
		end
	end
	entries = dedupedEntries

	local lb = settings.Leaderboard or {}
	local nameSort = lb.NameSort or {}
	local mode = nameSort.Mode or "Character Name"
	local direction = nameSort.Direction or "Ascending"

	for _, entry in ipairs(entries) do
		local charName = entry.name or ""
		local userName = entry.username or ""

		if mode == "Username" then
			entry._displayName = (userName ~= "" and userName) or charName
		else 
			entry._displayName = (charName ~= "" and charName) or userName
		end

		if entry._displayName == "" then entry._displayName = "???" end
	end

	table.sort(entries, function(a, b)
		local nameA = tostring(a._displayName):lower()
		local nameB = tostring(b._displayName):lower()

		if direction == "Ascending" then
			return nameA < nameB
		else
			return nameA > nameB
		end
	end)
	if token ~= rebuildToken then
		return
	end

	for _, child in ipairs(leaderboard:GetChildren()) do
		if child:IsA("GuiObject") and child ~= rowTemplate and not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end

	for index, entry in ipairs(entries) do
		if token ~= rebuildToken then
			return
		end
		if not leaderboard or not rowTemplate then break end

		local row = rowTemplate:Clone()
		local fullName = (entry.surname and entry.surname ~= "") 
			and (entry.name .. " " .. entry.surname) 
			or (entry.name or "Unknown")

		row.Name = tostring(entry.userId)
		row.LayoutOrder = index

		row:SetAttribute("FullName", fullName)
		row:SetAttribute("UserName", entry.username or "")
		row:SetAttribute("RankValue", entry.rank or 0)

		local nameLabel = row:FindFirstChild("PlayerName") :: TextLabel?
		local rankLabel = row:FindFirstChild("Rank") :: TextLabel?
		if not nameLabel or not rankLabel then
			row:Destroy()
			continue
		end

		nameLabel.Text = fullName
		rankLabel.Text = (entry.rank and entry.rank ~= 0) and tostring(entry.rank) or ""

		setupRowInteractions(row)
		row.Visible = true
		row.Parent = leaderboard
	end
end

function LeaderboardManager.toggle()
	if not leaderboard or not hideTween or not showTween then return end

	leaderboardVisible = not leaderboardVisible
	if leaderboardVisible then
		showTween:Play()
	else
		hideTween:Play()
	end
end

local function bindUI()
	local primaryUI = PlayerGui:FindFirstChild("PrimaryUI")
	if not primaryUI then return end
	
	local hud = primaryUI:FindFirstChild("HUD")
	if not hud then return end
	
	local foundLb = hud:FindFirstChild("Leaderboard") :: ScrollingFrame?
	if not foundLb then return end
	if leaderboard == foundLb and rowTemplate and rowTemplate.Parent == foundLb then
		LeaderboardManager.rebuild()
		return
	end
	
	leaderboard = foundLb
	rowTemplate = leaderboard:FindFirstChild("Template") :: ImageLabel?
	if not rowTemplate then return end
	rowTemplate.Visible = false

	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)

	local screenWidth = workspace.CurrentCamera.ViewportSize.X
	
	local currentPos = leaderboard.Position 
	local hiddenPos = UDim2.new(1, screenWidth, 0, 0)

	hideTween = TweenService:Create(leaderboard, TWEEN_INFO, { Position = hiddenPos })
	showTween = TweenService:Create(leaderboard, TWEEN_INFO, { Position = currentPos })

	if leaderboardVisible then
		leaderboard.Position = currentPos
	else
		leaderboard.Position = hiddenPos
	end

	LeaderboardManager.rebuild()
end

function LeaderboardManager.init(baseCtx)
	if initialized then
		return
	end
	initialized = true

	if baseCtx then
		Player = baseCtx.player
		PlayerGui = baseCtx.playerGui
	end

	bindUI()

	table.insert(connections, Player.CharacterAdded:Connect(function()
		task.wait(0.1)
		bindUI()
	end))

	table.insert(connections, PlayerGui.DescendantAdded:Connect(function(child)
		if child.Name == "Leaderboard" or child.Name == "Template" then
			bindUI()
		end
	end))

	table.insert(connections, UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.Backquote then
			LeaderboardManager.toggle()
		end
	end))

	table.insert(connections, Players.PlayerAdded:Connect(function()
		task.wait(1) 
		LeaderboardManager.rebuild()
	end))
	table.insert(connections, Players.PlayerRemoving:Connect(function()
		LeaderboardManager.rebuild()
	end))
end

return LeaderboardManager
