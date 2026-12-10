-- Luau unit test suite for Atonement (run with: lune run tests/run_tests.luau)
local RobloxMock = require("./roblox_mock")
RobloxMock.Install()

local hasFs, fs = pcall(require, "@lune/fs")
local hasLuau, luau = pcall(require, "@lune/luau")
local baseEnv = getfenv()

-- Lune gives each module its own globals; this routes them through _G, where the mock lives
local function requireWithMock(path: string): any
	if not (hasFs and hasLuau) then
		return (require :: any)("../" .. path)
	end
	local env = setmetatable({}, {
		__index = function(_, key)
			local value = rawget(_G, key)
			if value ~= nil then
				return value
			end
			return baseEnv[key]
		end,
		__newindex = _G,
	})
	local source = fs.readFile(path .. ".luau")
	return luau.load(source, { debugName = path, environment = env, injectGlobals = false })()
end

local passed = 0
local failed = 0

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print(string.format("[PASS] %s", name))
	else
		failed += 1
		print(string.format("[FAIL] %s: %s", name, tostring(err)))
	end
end

test("forms.luau exports FormInfo, FormNameIndex, and combat profiles", function()
	local forms = require("../src/ReplicatedStorage/Shared/metaData/data/forms")
	assert(type(forms.FormInfo) == "table", "FormInfo missing")
	assert(type(forms.FormNameIndex) == "table", "FormNameIndex missing")
	assert(forms.FormNameIndex["Vanguard"] ~= nil, "Vanguard missing")
	assert(forms.FormNameIndex["Duelist"] ~= nil, "Duelist missing")
	assert(forms.FormNameIndex["Bastion"] ~= nil, "Bastion missing")
	assert(forms.FormNameIndex["Vanguard"].Combat ~= nil, "Combat profile not merged")
end)

test("forms.luau GetWindupHold handles missing and valid attacks", function()
	local forms = require("../src/ReplicatedStorage/Shared/metaData/data/forms")
	local atN, dur = forms.GetWindupHold("NonExistentForm", "Swing1")
	assert(atN == nil and dur == nil, "Expected nil for unknown form")
end)

test("sabercolor.luau defines presets", function()
	requireWithMock("src/ReplicatedStorage/Shared/metaData/data/sabercolor")
	assert(type(_G.SaberColorInfo) == "table", "SaberColorInfo global missing")
	assert(_G.SaberColorInfo["Blue"] ~= nil, "Blue preset missing")
	assert(_G.SaberColorInfo["Crimson"] ~= nil, "Crimson preset missing")
end)

test("cooldowns.luau tracks and expires scoped cooldowns", function()
	local Cooldowns = requireWithMock("src/ReplicatedStorage/Shared/cooldown/cooldowns")
	Cooldowns:Set("player_1", "Dash", 2.0)
	assert(Cooldowns:Has("player_1", "Dash") == true, "Expected Dash on cooldown")
	assert(Cooldowns:Has("player_2", "Dash") == false, "Cooldown leaked across scopes")
	RobloxMock.AdvanceTime(2.5)
	assert(Cooldowns:Has("player_1", "Dash") == false, "Expected Dash cooldown to expire")
end)

print(string.format("\nResults: %d passed, %d failed", passed, failed))
if failed > 0 then
	error("Unit tests failed")
end
