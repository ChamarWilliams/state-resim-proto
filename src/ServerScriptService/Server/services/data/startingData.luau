local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function loadSettingsCatalog()
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local metaData = shared and shared:FindFirstChild("metaData")
	local dataFolder = metaData and metaData:FindFirstChild("data")
	local catalogModule = dataFolder and dataFolder:FindFirstChild("settings")
	if not catalogModule then
		error("Settings module is missing.")
	end

	local catalog = require(catalogModule :: ModuleScript)
	if typeof(catalog) ~= "table" or typeof(catalog.GetDefaultSettings) ~= "function" then
		error("Settings must return a table with GetDefaultSettings().")
	end

	return catalog
end

local SettingsCatalog = loadSettingsCatalog()

local StartingData = {
	-- Account-Wide Profile
	Account = {
		Playtime = 0,
		Banned = false,
		Valor = 0,
		RaceRerolls = 0,
		MaxCharacterSlots = 3,

		ValorUpgrades = {
			StartingTools = 0,
			Credits = 0,
			Origins = 0,
			Surnames = 0,
			StartingAbilities = 0,
			CompendiumProgression = 0,
			CompendiumChoices = 0
		},

		Flags = {},
		GlobalCooldowns = {}
	},

	CharacterSlots = {
		-- Each entry is indexed by SlotID (1, 2, 3, ..., n)
		-- Slot structure:
		-- [SlotID] = {
		--     Active = false,
		--     CharacterData = { ... }
		-- }
	},

	-- Current Active Slot
	ActiveSlot = 1, -- Slot index (1-based)

	-- Template for creating new character slots
	CharacterTemplate = {
		Active = false,
		CharacterData = {
			-- Identity
			Info = {
				Alias = "",
				Name = "",
				Surname = "",
				Age = 16,
				Gender = "",
				SpawnLocation = "Test",
				ForceSensitive = "N/A",
				Faction = "",
				Compendium = "None",
				Origin = "None",
				Level = 1,
				Rank = 0,
				Playtime = 0,
				LastPosition = {X = nil, Y = nil, Z = nil, Yaw = nil},
				LastArea = "",
				Credits = 0,
				Kills = 0,
				SkillPoints = 0,
				MasteryPoints = 0,
			},

			Race = {
				ID = 0,
				Name = "Human",
				Variant = 0,
				SelectedSkinColor = 0,
				SelectedHairColor = 0,
				Face = {
					Eyebrow = 0,
					Mouth = 0,
					Eyes = 0,
					Hair = 0,
					Pupil = 0,
					Socket = 0,
					SkinColor = 0
				}
			},

			Class = {
				ID = "",
				Name = "",
				Progression = 0
			},

			PlayerStats = {},

			PlayerStatsBase = {
				MaxHealth = 100,
				ForceCapacity = 100,
				ForceRegeneration = 5,
				ColdResistance = 0,
				HeatResistance = 0,
				Regeneration = 0,
				Speed = 16,
				MaxPosture  = 100,
				MaxHunger = 100,
				MaxThirst = 100,
				MaxDashCount = 1,
				DashRegenRate = 3.0
			},

			Resources = {
				Health  = 100,
				Force   = 100,
				Hunger  = 100,
				Thirst  = 100,
				Posture = 100,
				DashCount = 1,
			},

			Weapons = {
				ActiveStance = "Single",
				Primary = {
					Name = "nil",
					ID = "nil",
					Equipped = false,
					Position = "nil"
				},

				Secondary = {
					Name = "nil",
					ID = "nil",
					Equipped = false,
					Position = "Snilide"
				}
			},

			Equipment = {
				Armor = {
					ID = nil,
					Name = "None",
					Stats = {}
				},
				Slots = {
					Helmet = {
						ID = nil,
						Name = "None",
						Visual = nil
					},
					Chest = {
						ID = nil,
						Name = "None",
						Visual = nil
					},
					LeftArm = {
						ID = nil,
						Name = "None",
						Visual = nil
					},
					RightArm = {
						ID = nil,
						Name = "None",
						Visual = nil
					},
					LeftLeg = {
						ID = nil,
						Name = "None",
						Visual = nil
					},
					RightLeg = {
						ID = nil,
						Name = "None",
						Visual = nil
					},
				},
				Accessories = {},
				Gadgets = {}
			},

			Inventory = {
				MaxSlots = 50,
				Items = {}
			},

			Hotbar = {},
			Abilities = {},
			UnlockedSkills = {},
			SkillSet = {},

			Quests = {
				Active = "",
				ActiveQuestData = {},
				Completed = {}
			},

			Atonement = {
				Morality = 0,
				State = "Neutral",
				Insanity = {},
				Injuries = {}
			},

			Reputation = {
				BountyHunters = 0,
				Empire = 0,
				Cartel = 0,
				Rebels = 0,
				Order = 0,
				Shadow = 0
			},

			Cosmetics = {
				SaberColor = {
					Color = "Blue",
					HSV = {
						Hue = 220/359,
						Saturation = 98/255,
						Saturation2 = 170/255
					}
				},
				SaberForm = "Vanguard",
				Emotes = {},
				Titles = {}
			},

			SettingsVersion = SettingsCatalog.Version,

			Settings = SettingsCatalog.GetDefaultSettings(),
			SettingsOrder = SettingsCatalog.SettingsOrder,
			SettingsSchema = SettingsCatalog.GetClientSchema(),

			Flags = {},
			Wiped = false,
			CharacterCreated = false,
			DeathCount = 0
		}
	}
}

return StartingData
