--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local ServerMetricsUI = {}

type MetricRefs = {
	Connection: Frame,
	Bars: {Frame},
	Status: TextLabel,
	CharacterName: TextLabel,
	UserID: TextLabel,
	Age: TextLabel,
	ServerName: TextLabel,
	Region: TextLabel,
}

local CONFIG = GameConfig.UI.MRCStats
local directorySnapshot = {
	Name = nil :: string?,
	Region = nil :: string?,
	AgeSeconds = nil :: number?,
}

local function findChildOfClass(parent: Instance?, name: string, className: string): Instance?
	if not parent then
		return nil
	end

	local child = parent:FindFirstChild(name)
	if child and child.ClassName == className then
		return child
	end

	return nil
end

local function getRefs(playerGui: PlayerGui): MetricRefs?
	local primaryUI = playerGui:FindFirstChild("PrimaryUI")
	if not primaryUI then
		return nil
	end

	local misc = primaryUI and findChildOfClass(primaryUI, "Misc", "Frame")
	local frame = misc and findChildOfClass(misc, "Frame", "Frame")
	local connection = frame and findChildOfClass(frame, "Connection", "Frame") :: Frame?
	local playerInfo = frame and findChildOfClass(frame, "PlayerInfo", "Frame")
	local serverAge = frame and findChildOfClass(frame, "ServerAge", "Frame")
	local serverNameFrame = frame and findChildOfClass(frame, "ServerName", "Frame")

	local bar1 = connection and findChildOfClass(connection, "Bar1", "Frame") :: Frame?
	local bar2 = connection and findChildOfClass(connection, "Bar2", "Frame") :: Frame?
	local bar3 = connection and findChildOfClass(connection, "Bar3", "Frame") :: Frame?
	local status = connection and findChildOfClass(connection, "Status", "TextLabel") :: TextLabel?
	local characterName = playerInfo and findChildOfClass(playerInfo, "CharacterName", "TextLabel") :: TextLabel?
	local userID = playerInfo and findChildOfClass(playerInfo, "UserID", "TextLabel") :: TextLabel?
	local age = serverAge and findChildOfClass(serverAge, "Age", "TextLabel") :: TextLabel?
	local serverName = serverNameFrame and findChildOfClass(serverNameFrame, "ServerName", "TextLabel") :: TextLabel?
	local region = serverNameFrame and findChildOfClass(serverNameFrame, "Region", "TextLabel") :: TextLabel?

	if not connection or not bar1 or not bar2 or not bar3 or not status or not characterName or not userID or not age or not serverName or not region then
		return nil
	end

	return {
		Connection = connection,
		Bars = { bar1, bar2, bar3 },
		Status = status,
		CharacterName = characterName,
		UserID = userID,
		Age = age,
		ServerName = serverName,
		Region = region,
	}
end

local function getPingTier(ms: number): any
	local fallback = CONFIG.PingTiers[#CONFIG.PingTiers]
	for _, tier in ipairs(CONFIG.PingTiers) do
		local minMs = tier.MinMs or 0
		local maxMs = tier.MaxMs or math.huge
		if ms >= minMs and ms <= maxMs then
			return tier
		end
	end
	return fallback
end

local function setConnection(refs: MetricRefs, ms: number)
	local tier = getPingTier(ms)
	local filledBars = math.clamp(tonumber(tier.FilledBars) or 1, 0, #refs.Bars)
	local fillColor = tier.Color or Color3.new(1, 1, 1)

	refs.Status.Text = string.format("%dms", ms)

	for index, bar in ipairs(refs.Bars) do
		local filled = index <= filledBars
		bar.Visible = filled
		bar.BackgroundColor3 = if filled then fillColor else CONFIG.EmptyBarColor
	end
end

local function getStudioIncomingReplicationLag(): number
	if not RunService:IsStudio() then
		return 0
	end

	local ok, networkSettings = pcall(function()
		return settings().Network
	end)
	if not ok or not networkSettings then
		return 0
	end

	local lagOk, lag = pcall(function()
		return networkSettings.IncomingReplicationLag
	end)
	if lagOk and typeof(lag) == "number" and lag > 0 then
		return lag
	end

	return 0
end

local function getDisplayPingMs(player: Player): number
	local pingSeconds = player:GetNetworkPing()
	local multiplier = if CONFIG.UseRoundTripPing == false then 1000 else 2000
	local pingMs = pingSeconds * multiplier

	local simulatedLag = getStudioIncomingReplicationLag()
	if simulatedLag > 0 then
		local simulatedScale = tonumber(CONFIG.StudioSimulatedPingScale) or 2
		pingMs += simulatedLag * 1000 * simulatedScale
	end

	return math.max(0, math.floor(pingMs + 0.5))
end

local function formatAge(seconds: number): string
	local totalMinutes = math.max(0, math.floor(seconds / 60))
	local days = math.floor(totalMinutes / 1440)
	local hours = math.floor((totalMinutes % 1440) / 60)
	local minutes = totalMinutes % 60
	return string.format("%02dd %02dh %02dm", days, hours, minutes)
end

local function getCharacterName(player: Player): string
	local character = player.Character
	local firstName = character and character:GetAttribute("Name")
	local surname = character and character:GetAttribute("Surname")

	if typeof(firstName) == "string" and firstName ~= "" then
		if typeof(surname) == "string" and surname ~= "" then
			return firstName .. " " .. surname
		end
		return firstName
	end

	if player.DisplayName ~= "" then
		return player.DisplayName
	end

	return player.Name
end

local function getServerAgeSeconds(): number
	local startedAt = game:GetAttribute("ServerStartedAtUnix")
	if typeof(startedAt) == "number" then
		return os.time() - startedAt
	end
	return directorySnapshot.AgeSeconds or 0
end

local function getServerName(): string
	local name = game:GetAttribute("ServerName")
	if typeof(name) == "string" and name ~= "" then
		return name
	end
	if directorySnapshot.Name and directorySnapshot.Name ~= "" then
		return directorySnapshot.Name
	end
	return CONFIG.UnknownServerName
end

local function getRegion(): string
	local region = game:GetAttribute("ServerRegion")
	if typeof(region) == "string" and region ~= "" then
		return region
	end
	if directorySnapshot.Region and directorySnapshot.Region ~= "" then
		return directorySnapshot.Region
	end
	return CONFIG.UnknownRegion
end

local function setStaticInfo(refs: MetricRefs, player: Player)
	refs.CharacterName.Text = getCharacterName(player)
	refs.UserID.Text = tostring(player.UserId)
	refs.ServerName.Text = getServerName()
	refs.Region.Text = getRegion()
end

local function refreshDirectorySnapshot()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("ServerDirectory")
	if not remote or not remote:IsA("RemoteFunction") then
		return
	end

	local ok, response = pcall(function()
		return remote:InvokeServer("List")
	end)
	if not ok or typeof(response) ~= "table" or response.Ok ~= true then
		return
	end

	local currentJobId = response.CurrentJobId
	for _, server in ipairs(response.Servers or {}) do
		if server.JobId == currentJobId then
			if typeof(server.Name) == "string" and server.Name ~= "" then
				directorySnapshot.Name = server.Name
			end
			if typeof(server.Region) == "string" and server.Region ~= "" then
				directorySnapshot.Region = server.Region
			end
			if typeof(server.AgeSeconds) == "number" then
				directorySnapshot.AgeSeconds = server.AgeSeconds
			end
			return
		end
	end
end

function ServerMetricsUI.init(baseCtx)
	local player = baseCtx.player or Players.LocalPlayer
	local playerGui = baseCtx.playerGui or player:FindFirstChild("PlayerGui")
	if not playerGui or not playerGui:IsA("PlayerGui") then
		return
	end

	local started = false
	local childConnection: RBXScriptConnection? = nil
	local descendantConnection: RBXScriptConnection? = nil
	local activeConnections: {RBXScriptConnection} = {}

	local function stop()
		started = false
		for _, connection in ipairs(activeConnections) do
			connection:Disconnect()
		end
		table.clear(activeConnections)
	end

	local function start(refs: MetricRefs)
		if started then
			return
		end
		started = true

		if childConnection then
			childConnection:Disconnect()
			childConnection = nil
		end

		refreshDirectorySnapshot()
		setStaticInfo(refs, player)

		table.insert(activeConnections, game:GetAttributeChangedSignal("ServerName"):Connect(function()
				refs.ServerName.Text = getServerName()
			end))
		table.insert(activeConnections, game:GetAttributeChangedSignal("ServerRegion"):Connect(function()
				refs.Region.Text = getRegion()
			end))

		table.insert(activeConnections, player.CharacterAdded:Connect(function()
			task.defer(function()
				if refs.CharacterName.Parent then
					refs.CharacterName.Text = getCharacterName(player)
				end
			end)
		end))

		task.spawn(function()
			local directoryRefreshElapsed = 0
			while refs.Connection.Parent do
				setConnection(refs, getDisplayPingMs(player))
				directoryRefreshElapsed += CONFIG.UpdateRateSeconds
				if directoryRefreshElapsed >= 5 or refs.ServerName.Text == CONFIG.UnknownServerName or refs.Region.Text == CONFIG.UnknownRegion then
					directoryRefreshElapsed = 0
					refreshDirectorySnapshot()
					refs.ServerName.Text = getServerName()
					refs.Region.Text = getRegion()
				end
				refs.CharacterName.Text = getCharacterName(player)
				refs.Age.Text = formatAge(getServerAgeSeconds())
				task.wait(CONFIG.UpdateRateSeconds)
			end

			stop()
		end)
	end

	local function tryStart()
		if started then
			return
		end

		local refs = getRefs(playerGui)
		if refs then
			start(refs)
		end
	end

	tryStart()

	childConnection = playerGui.ChildAdded:Connect(function(child)
		if child.Name ~= "PrimaryUI" then
			return
		end

		tryStart()
	end)

	descendantConnection = playerGui.DescendantAdded:Connect(function(child)
		if child.Name ~= "Frame" and child.Name ~= "Connection" and child.Name ~= "PlayerInfo" and child.Name ~= "ServerAge" and child.Name ~= "ServerName" then
			return
		end

		tryStart()
	end)
end

return ServerMetricsUI
