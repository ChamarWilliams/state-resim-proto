# Atonement — How the Game Actually Works

Atonement is a melee combat game built around energy blade-style dueling — Force powers, saber forms like Vanguard, dashing and wallrunning through a fight. I build it in Rojo instead of directly in Studio, so the whole project lives as plain files I can version, diff, and roll back when something breaks. That decision shapes almost everything below.

This doc goes deeper than a top-level tour. It names the actual scripts, the actual methods, and the actual data behind character creation and combat forms, because "how it works" only means something if you can go find the function.

## Project layout

The game splits into the usual three buckets Roblox forces on you, but I keep the split strict:

- `ReplicatedStorage/Shared` — code and data both client and server need. This is where combat and movement **action modules** live, plus cooldowns, hitboxes, FX, stats, state management, and metadata (armor, races, weapons, forms).
- `ServerScriptService/Server` — everything that has to be authoritative: the network service, matching **processors** for each action module, NPC AI, the Cmdr admin console, spawn/customization handling, and player data.
- `StarterPlayer/StarterPlayerScripts/Client` — input handling, UI, and the client-side prediction/reconciliation code.

## Character creation: races, armor, origin, saber color

A new player's data gets built in `BuildNewPlayerData()` (`ServerScriptService/Server/services/data/data.luau`), which picks a random race, a random starter armor, a random gender, and defaults the saber form to Vanguard and the color to Blue. That's just the starting point, though — the actual customization screen is a real system, not a one-time roll.

**Race** — `ReplicatedStorage/Shared/metaData/data/races.luau` defines 16 species (Human, Sylvan, Ocularis, Frostkin, Tideborn, Hornkin, Verdant, Elderkin, Scalekin, Shadow, Avian, Ursine, Ironclad, Boneward, Saurian, Sightless), each with a `Rarity` weight, a `SkinColor`/`HairColors`/`PupilColors` palette, and a `Buffs` table (Human gets `ForceRegeneration = 0.2`, for example — race isn't purely cosmetic). The module exposes `RaceInfo.GetByID(id)`, `.GetByName(name)`, `.GetRandomRace()`, `.GetRandomRaceByRarity()` (weighted by that `Rarity` field), and `.GetCosmetics(race)` for whatever hair/head options that species has in `ReplicatedStorage.Assets.Races`.

**Armor** — `ReplicatedStorage/Shared/metaData/data/armors.luau` doesn't hardcode armor in Lua at all. It reads Roblox `Folder` instances under `ReplicatedStorage.Assets` and builds definitions from their children: a `Stats` folder of `NumberValue`/`IntValue` objects becomes the stat block, a `Slots` folder becomes which equipment slots it fills, and `Common`/`Rare`/`Epic`/etc. `BoolValue`s (or a `Rarity` `StringValue`) set the rarity. That means adding a new armor piece is a Studio asset-authoring task, not a code change — `Armors.BuildDefinitionsFromFolder(rootFolder)` just re-scans. `Armors.GetRandomStarterArmor()` and `.GetStarterArmor()` filter to whatever's flagged as a starter-eligible piece.

**Saber color** — `metaData/data/sabercolor.luau` is a flat table of named HSV presets (Crimson, Blue, Cyan, Green, Purple, White, and others) plus `SetSaberColorData(cosmeticsTable, colorName)`, which writes the color name and its HSV breakdown into a character's `Cosmetics.SaberColor`.

**Origin** — this one's pure flavor, not stats: `Client/ui/uiHandlers/menuUi/init.luau` hardcodes six backstory archetypes (Order Purist, Shadow Bruiser, Order Sentinel, Shadow Warrior, Insurgent Conscript, Imperial Trooper), each just a `Name` and a `Description`. No mechanical effect currently, just identity.

**The actual menu**: `Client/ui/uiHandlers/menuUi/Sections/` has `Race.luau`, `Clothing.luau`, and `Origin.luau` — one module per customization category, each following the same shape: `.Build(context)` sets up a card-carousel, `.OnSelected(context, itemId, data, view, selectedIndex, previousIndex, direction)` fires when a player picks a card, `.OnSectionChanged(context)` runs when the tab opens, `.OnSectionLeaving(context)` runs when it closes. Every selection previews live on a `PreviewCharacter` viewport model before it's committed anywhere.

Here's the part that matters for security: picking a card doesn't just update the client's preview and call it done. `OnSelected` fires `PlayerSession:FireServer("SetCustomizationIndex", sectionName, selectedIndex, direction)`, and the server (`ServerScriptService/Server/services/spawn/spawn.luau`, around line 1122) is what actually calls `ApplyCustomizationIndex(player, sectionName, selectedIndex)` and commits it to the player's real data. The client's viewport preview is just a preview — same trust model as everything else in this game. When the player's done, a `"CompleteCustomization"` message flips `charData.CharacterCreated = true`.

## Combat forms: one system, eleven styles, one actually built

`ReplicatedStorage/Shared/metaData/data/forms.luau` defines eleven fighting styles as pure data — seven real energy blade forms (Vanguard, Duelist, Acrobat, Bastion, Equilibrium, Bulwark, Tempest) plus four other weapon categories that reuse the exact same shape (Baton, Knife, Staff, Handgun). Every entry has a `DamageMultiplier`, a `MaxPosture`, and a `Hitboxes` table keyed by swing name (`Swing1`-`Swing4`, `Heavy`, `Aerial`, ...) giving each swing's hitbox offset, size, and the animation frame it activates on. A second table, `FORM_COMBAT_PROFILES`, layers posture-specific multipliers onto each form — `PostureDamageMultiplier`, `HeavyGuardBreak` (can a heavy attack break a block outright), and so on. Vanguard hits the hardest and can guard-break; Bastion has the highest posture pool and the best parry-recovery multiplier, which tracks with it being the defensive form even in the source material.

Only Vanguard actually has gameplay code behind it — `ReplicatedStorage/Shared/actionModules/combat/forms/Vanguard.luau`, about 1,500 lines, and it's the template every other form will eventually follow. It exposes three input-bound methods: `Vanguard:Primary(character)` (the light-attack combo — cycles `Swing1` through `Swing4`, with a separate aerial swing if you're airborne and off cooldown), `Vanguard:Secondary(character)` (heavy attack, with an "Initial" stage and a follow-up "crit" stage if you chain into it fast enough), and `Vanguard:Tertiary(character, state)` (hold to block, tap to parry, with its own cooldown and a timing window).

The flow for an attack is the same every time: predict locally, request server confirmation, reconcile if the server disagrees.

1. `StateManager:PredictAction("LightAttack", actionData)` stamps the action so the client can recognize its own echo later.
2. `PerformHitboxCheck` runs an immediate local hitbox query (`SharedHitbox:CreateHitbox`) against whatever's in front of you, purely to drive instant hit-spark FX — this is a guess, not a verdict.
3. `Network:SendAction("Combat", "RequestLight", actionData)` sends the real request to the server.
4. If the server's independent hit-check disagrees, `CombatReconciler` routes the mismatch back into methods named `OnReconcile<Type><Key>` — `OnReconcileInterruptParried`, `OnReconcileEffectBlockBreak`, `OnReconcileEffectHit`, and so on — which cancel the local animation state and apply a short predicted-lock so the client can't spam through a hit it shouldn't have landed.

If you're building out the next form (Duelist, say), that's the shape to copy: three methods bound to input, a hitbox check per swing pulled from `FormsData.FormNameIndex[FormName].Hitboxes`, and a matching set of `OnReconcile*` handlers for whatever effects that form can trigger.

## Combat and movement: predict on the client, validate on the server

Every action in the game — dashing, wallrunning, carrying an enemy, swinging a saber — is written twice on purpose. The client copy lives in `Shared/actionModules` and runs the moment you press a key, so the game feels instant instead of waiting on a round trip. The server copy lives in `Server/processors/styles` and re-simulates the same action independently, using its own tracked state, not whatever the client claims happened.

Take dashing. The client's `dash.luau` eases you forward using `(1.5 * alpha) - (0.5 * alpha^2)` so the motion doesn't feel linear and robotic. The server's `basedash.luau` runs the exact same formula against its own clock and its own raycasts, and only accepts the result if it lines up with real geometry — wallrun, slide, and dash all get this treatment in `server.luau`. If an exploiter tries to fake a longer dash, the server's version of events wins, always.

Carry works the same way — cooldown, speed multiplier, and max distance are defined independently on both sides (`CARRY_COOLDOWN`, `CARRY_SPEED_MULTIPLIER`, `MAX_CARRY_DISTANCE`), so the client's guess and the server's ruling can never be swapped for one another even if someone's poking around in a game exploit tool.

## Netcode: how an action actually gets from a keypress to a verdict

**Client side** (`Client/services/NetworkService/client.luau`, ~2,000 lines, singleton table `ClientNetworkService`) is the only door a combat form uses to talk to the server. The one method every action goes through is `ClientNetworkService:SendAction(category: string, actionName: string, data: any)` — it packages `{Category, Action, Tick, Data, Revision, SendTime, ServerTime, ClientRTT}` and fires the `ActionRequest` remote. Alongside that, `:SendCFrameSnapshot()` streams position/velocity every heartbeat, and `:GetEstimatedServerTick()`/`:GetObservedRTT()` are the timing primitives combat prediction math leans on.

**Server side** (`Server/services/NetworkService/server.luau`, ~4,400 lines) receives that `ActionRequest` in `RouteRequest(player, payload)`, logs it, checks spawn protection, then dispatches by category: `self._processors[payload.Category]:Handle(player, payload.Action, payload.Data, payload.Tick, self, actionId)`, wrapped in a `pcall` so one bad action can't take the server down. Right now there are two processors, `Server/processors/movement.luau` and `Server/processors/combat.luau`, registered in `_loadProcessors()`. Adding a new action category (say, Force powers) means writing a new processor module with a `:Handle(player, action, data, tick, networkService, actionId)` method and registering it there — the client side just calls `SendAction("Force", "Push", data)` and it routes itself.

**Reconciliation** is split across two modules with genuinely different jobs. `ActionEffectReconciler` reacts to raw server *state* changes — stun, ragdoll, knockdown, block-break — and forces the local combat form to cancel whatever it's doing. `CombatReconciler` reacts to explicit reconcile events the server sends via `StateManager:Reconcile(agent, reconcileType, data)`, and routes each one to a method on the form named by convention: `OnReconcile<Type><Key>`. That's how Vanguard's `OnReconcileEffectBlockBreak` and friends get called without any central dispatch table — it's pure naming convention, which is worth knowing before you go looking for where they're "registered," because they aren't, not explicitly.

Two other files that used to live in that folder, `predictor.luau` and `reconciler.luau`, were dead — `reconciler.luau`'s entire body was commented out, and `predictor.luau` was only kept alive by a single unused `require` in `HeavyBlasterFX.luau` that never touched the variable it assigned. Same category of risk as the `validators.luau` stub: harmless while nothing calls them, a landmine if someone wires them back in without checking why they were abandoned. I've since removed both, along with the dead import.

`StateManager` (`ReplicatedStorage/Shared/state/StateManager.luau`) is the shared vocabulary underneath all of this. `SetClientState`/`GetClientState` are locally-asserted, optimistic flags — "I'm blocking right now" — applied instantly on the client and mirrored to a server-side shadow copy for comparison. `PredictAction(actionName, actionData)` is lighter-weight: it just stamps a sequence ID on outgoing data so that when the server's authoritative echo comes back with the same ID, the client knows it already applied this locally and doesn't double-react to its own action.

I did have a stub sitting in `services/NetworkService/network/validators.luau` that trusted a client-reported `attackSuccess` flag and handed back a flat 25 damage — leftover from an early pass and never actually wired into anything live. I deleted it along with a 2,000-line dead parallel implementation of the whole netcode (`LegacyNetworkService.luau`) that nothing referenced anymore.

## Economy: the server owns the number, not the client

Currency is never something the client hands the server and the server just believes. `currency.luau` sanitizes and clamps every amount before it ever touches a DataStore write, and a player's balance is always derived from `DataService`, not from some client-side cache that could be spoofed. If you're adding a new purchasable or drop, follow this pattern: define the price/amount server-side, validate it server-side, and only tell the client what actually happened after the fact.

## Data and persistence: one server owns a player at a time

This is the part I just rebuilt, so let me actually walk through what changed. `data.luau` saves player profiles to a DataStore with retries and jittered backoff, which was already solid. What wasn't solid: the save function was calling `UpdateAsync` but ignoring the current stored value and just overwriting it — functionally a `SetAsync` wearing an `UpdateAsync` costume. That meant if a player somehow ended up loaded on two servers at once — a teleport race, a rejoin during a shutdown save — whichever server saved last would silently win, and the other server's changes would just vanish. No error, no warning, just gone.

I fixed it with session locking. Each server generates a `SessionId` from its own `JobId`. When a player joins, `RawClaimSession` does an atomic compare-and-claim against the DataStore — if no other server holds a live lock, it claims the profile; if another server claimed it recently, the join gets rejected with "wait a moment and rejoin" instead of silently double-loading. Saves use the same compare-and-swap logic in `RawSave`, so a server that's lost its lock can never blindly stomp on data that belongs to whoever holds it now. A lock counts as stale after 240 seconds, comfortably above the 90-second autosave interval — and autosave now always writes, not just when something's marked dirty, so it doubles as a heartbeat that keeps an idle-but-connected player's lock alive.

Existing saves from before this change load in fine. The claim function checks for the old flat data shape and wraps it into the new format automatically the first time it loads.

## NPC AI

NPC behavior lives in `Server/npc`. `BaseNPC.new(model, config)` builds an NPC around a config table (`Form`, `DashType`, `ForceAbilities`, `ReactionTime`, `MaxHealth`, damage/defense multipliers, `PhaseThresholds`), and drives it through `:LoadData()`, `:Start()`, `:AcquireTarget()`, `:FaceTarget(dt)`, and a `:StartDecisionLoop()` that calls `:DecisionStep(dt)` every tick.

The actual "personality" is pluggable — `NPCProfiles/init.luau` maps names like `Passive`, `Static`, `Attack`, `Parry`, `Dodge`, `Trainer`, and `Adaptive`/`AdaptiveDuelist` to profile modules, each exposing `.new(model, config)` and an `:OnDecision()` method that `BaseNPC` calls each decision tick to let that personality choose what to do.

`npcActions/` reuses the same building blocks player combat uses — `StateManager:AddState`, `FXManager.Play` — just called directly instead of over a remote, since NPCs have no client to round-trip with:
- `equip/NPCSingleEquip.luau` — `.RequestEquip`, `.RequestIgnite`, `.RequestDeIgnite`, `.RequestUnequip`.
- `movement/NPCMovement.luau` — `.MoveToward`, `.Stop`, `.Dodge`, `.DashToward`, `.RollBackward`, `.Cancel`.
- `interactions/NPCExecute.luau` — `.CanExecute`, `.TryExecute`, `.Cancel`.
- `form/NPCVanguard.luau` — the NPC mirror of the player Vanguard form: `.StartBlock`, `.EndBlock`, `.Parry`, `.LightAttack`, `.HeavyAttack`, `.Interrupt`, `.CleanUp`.

Same validation applies to NPCs as players — no separate, less-trusted code path for bots.

## The shared building blocks combat leans on

A few small `Shared` modules do a lot of quiet work and are worth knowing by name:

- **Cooldowns** (`Shared/cooldown/cooldowns.luau`) — server-authoritative and keyed by `(owner, actionName)`: `Cooldowns:Start(owner, actionName, duration, atTime?)`, `:Has(owner, actionName)`, `:GetRemaining`/`:GetProgress`/`:GetFill`, `:Clear`. There's a parallel local-only surface for client-side UI prediction — `:IsOnCooldown(actionName)`, `:StartCooldown(actionName, duration)`, `:ClearLocal` — which is what Vanguard checks before ever bothering the server.
- **Hitboxes** (`Shared/hitbox/SharedHitbox.luau`) — `SharedHitbox.new():CreateHitbox(attacker, params)`. On the client it's an immediate `workspace:GetPartBoundsInBox` query for instant feedback. On the server, if a `Tick` is given, it instead resolves the attacker's rewound position for that tick before checking — lag compensation, not a live-position guess.
- **FX** (`Shared/fx/fxManager.luau`) — one entry point, `FXManager.Play(fxName, target, data)`, used by both player combat and NPC actions identically.
- **Stats** (`Shared/stats/statResolver.luau`) — not a live HP getter, an aggregation pipeline: `.GetArmorStats`, `.GetRaceStats`, `.GetAbilityStats`, `.BuildCategories(characterData)`, `.CalculateFinal(baseStats, categories)` combine race + armor + abilities + passives into one final stat table.

## Cmdr: the admin console

Cmdr lives in `Server/Cmdr` and it's properly gated — a `BeforeRun` hook checks the executor's role against an allowlist before any command runs, and if that hook is ever missing or misconfigured, the dispatcher fails closed and blocks the command instead of quietly letting it through. I'd rather an admin command fail loudly than have a permissions bug turn into any player getting console access.

The actual command set: gameplay/debug commands under `Cmdr/Commands` (Armor, CombatMode, CombatPing, Currency, Force, Give, Health, Hunger, NPC, ParryCurve, Posture, Race, SaberColor, Thirst, UnifiedRollback, Weapon, plus directory/server-management commands), true admin actions under `BuiltInCommands/Admin` (announce, kick, kill, respawn, teleport, gotoPlace), and general debug/utility commands under `BuiltInCommands/Debug` and `BuiltInCommands/Utility` (position, uptime, version, math, var, and the usual Cmdr scripting utilities).

## UI, at a glance

`Client/ui/uiHandlers/` — one file or folder per HUD piece: `healthbarui` and `forcebarui` drive the two main resource bars, `posturebarui` and `survivalbarsui` (hunger/thirst) round out the rest, `cdarrayui` renders cooldown swatches (dash charges and the like), `combattagui` shows the "in combat" tag and low-health warnings, `leaderboardui` is a custom scrolling leaderboard, `killindicatorui` and `iframeindicatorui` handle combat feedback, and `deathui`/`menuUi` are full folders — `deathui` for the death screen and message rotation, `menuUi` for the character-creation flow described above.

## What I'd tell someone new to this codebase

Find the action module for whatever you're touching in `Shared/actionModules`, then find its matching processor in `Server/processors/styles`. They should always agree on constants and logic — if you change one, change the other, or better yet, ask whether it should move into a shared module instead. Never let the server trust a number the client sent it. That's the whole architecture in one sentence.
