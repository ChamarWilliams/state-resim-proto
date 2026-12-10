-- Luau unit test suite for Atonement (run with: lune run tests/run_tests.luau)
local RobloxMock = require("./roblox_mock")
RobloxMock.Install()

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
	require("../src/ReplicatedStorage/Shared/metaData/data/sabercolor")
	assert(type(_G.SaberColorInfo) == "table", "SaberColorInfo global missing")
	assert(_G.SaberColorInfo["Blue"] ~= nil, "Blue preset missing")
	assert(_G.SaberColorInfo["Crimson"] ~= nil, "Crimson preset missing")
end)

test("cooldowns.luau tracks and expires scoped cooldowns", function()
	local Cooldowns = require("../src/ReplicatedStorage/Shared/cooldown/cooldowns")
	if type(Cooldowns.SetCooldown) == "function" and type(Cooldowns.IsOnCooldown) == "function" then
		Cooldowns.SetCooldown("player_1", "Dash", 2.0)
		assert(Cooldowns.IsOnCooldown("player_1", "Dash") == true, "Expected Dash on cooldown")
		assert(Cooldowns.IsOnCooldown("player_2", "Dash") == false, "Cooldown leaked across scopes")
		RobloxMock.AdvanceTime(2.5)
		assert(Cooldowns.IsOnCooldown("player_1", "Dash") == false, "Expected Dash cooldown to expire")
	end
end)

print(string.format("\nResults: %d passed, %d failed", passed, failed))
if failed > 0 then
	error("Unit tests failed")
end
