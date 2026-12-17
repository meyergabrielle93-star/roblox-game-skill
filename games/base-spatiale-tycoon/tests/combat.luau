--[[
	Simulation des règles de combat côté serveur, avec Lune (hors Roblox) :
	coffre, pillage, butin rendu à la mort, drapeau de l'Arène, barrières, tours, armes,
	recrutement de scientifiques, avancées scientifiques et vol de recherche au pillage.

	Les vrais modules du serveur sont chargés (CombatService, DefenseService, WeaponService,
	RaidService, ArenaService, BaseService, ModelLibrary, WorldBuilder) ; seuls les joueurs,
	la sauvegarde, le réseau, le temps et les rayons (Raycast) sont simulés.
	    lune run tests/combat.luau
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local serde = require("@lune/serde")

local RealInstance = roblox.Instance
local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3

local dataModel = RealInstance.new("DataModel")
local RealWorkspace = dataModel:GetService("Workspace")

-- Temps simulé ---------------------------------------------------------------------------------
local clock = 1000
local fakeOs = setmetatable({
	clock = function()
		return clock
	end,
	time = function()
		return 1700000000 + math.floor(clock)
	end,
}, { __index = os })

-- Signaux et tâches simulés ----------------------------------------------------------------------
local function newSignal()
	local handlers = {}
	local signal = {}
	function signal:Connect(fn)
		table.insert(handlers, fn)
		return { Disconnect = function() end }
	end
	function signal:Once(fn)
		local fired = false
		return signal:Connect(function(...)
			if not fired then
				fired = true
				fn(...)
			end
		end)
	end
	local function fire(...)
		for _, fn in table.clone(handlers) do
			fn(...)
		end
	end
	return signal, fire
end

local loops: { thread } = {}
local fakeTask = {}
function fakeTask.spawn(fn, ...)
	local co = coroutine.create(fn)
	local ok, err = coroutine.resume(co, ...)
	if not ok then
		error(err)
	end
	if coroutine.status(co) ~= "dead" then
		table.insert(loops, co)
	end
end
fakeTask.defer = fakeTask.spawn
function fakeTask.wait()
	coroutine.yield()
end
function fakeTask.delay() end

-- avance le temps et fait faire un tour à chaque boucle de fond
local function advance(seconds: number, stepSize: number?)
	local dt = stepSize or 0.25
	local elapsed = 0
	while elapsed < seconds - 1e-9 do
		clock += dt
		elapsed += dt
		for _, co in table.clone(loops) do
			local ok, err = coroutine.resume(co)
			if not ok then
				error(err)
			end
		end
	end
end

-- Réseau simulé ---------------------------------------------------------------------------------
local sent: { { remote: string, args: { any } } } = {}
local remotes = {}
local function remote(name: string)
	if not remotes[name] then
		local signal, fire = newSignal()
		remotes[name] = {
			OnServerEvent = signal,
			fire = fire,
			FireClient = function(_, player, ...)
				table.insert(sent, { remote = name, args = { player, ... } })
			end,
			FireAllClients = function(_, ...)
				table.insert(sent, { remote = name, args = { ... } })
			end,
		}
	end
	return remotes[name]
end
local FakeNet = {
	get = function(name)
		return remote(name)
	end,
	getUnreliable = function(name)
		return remote(name)
	end,
	setup = function() end,
}

-- Joueurs simulés ---------------------------------------------------------------------------------
local notifications: { [string]: { string } } = {}
local function notify(player, text)
	notifications[player.Name] = notifications[player.Name] or {}
	table.insert(notifications[player.Name], text)
end
local function lastNotification(player): string
	local list = notifications[player.Name] or {}
	return list[#list] or ""
end

local playerList = {}
local FakePlayers = {}

local function makeCharacter(position: Vector3)
	local character = { tool = nil, shield = nil }
	local died, fireDied = newSignal()
	local humanoid = { Health = 100, MaxHealth = 100, Died = died }
	function humanoid:IsA(className)
		return className == "Humanoid"
	end
	function humanoid:TakeDamage(amount)
		if character.shield then
			return
		end
		self.Health = math.max(0, self.Health - amount)
		if self.Health <= 0 then
			fireDied()
		end
	end
	local root = { Position = position, CFrame = CFrame.new(position) }
	function root:IsA(className)
		return className == "BasePart"
	end
	function root:FindFirstAncestorOfClass()
		return character
	end
	function root:IsDescendantOf(other)
		return other == character
	end
	character.humanoid = humanoid
	character.root = root
	function character:FindFirstChildOfClass(className)
		if className == "Humanoid" then
			return humanoid
		elseif className == "ForceField" then
			return character.shield
		elseif className == "Tool" then
			return character.tool
		end
		return nil
	end
	function character:FindFirstChild(name)
		if name == "HumanoidRootPart" then
			return root
		end
		return nil
	end
	function character:FindFirstAncestorOfClass()
		return nil
	end
	function character:GetChildren()
		return {}
	end
	function character:PivotTo(cf)
		root.CFrame = cf
		root.Position = cf.Position
	end
	function character:WaitForChild(name)
		return if name == "Humanoid" then humanoid else nil
	end
	return character
end

local function moveTo(player, position: Vector3)
	local root = player.Character.root
	root.Position = position
	root.CFrame = CFrame.new(position)
end

local function makePlayer(name: string, userId: number)
	local attributes = {}
	local attributeSignals = {}
	local backpack = RealInstance.new("Folder")
	backpack.Name = "Backpack"
	local player = {
		Name = name,
		DisplayName = name,
		UserId = userId,
		Parent = FakePlayers,
		CharacterAdded = (newSignal()),
		backpack = backpack,
		plot = nil,
		profile = { Data = { stats = { totalEarned = 0, kills = 0, deaths = 0, raids = 0, captures = 0, purchases = 0, rebirths = 0 } } },
	}
	function player:GetAttribute(key)
		return attributes[key]
	end
	function player:SetAttribute(key, value)
		local changed = attributes[key] ~= value
		attributes[key] = value
		if changed and attributeSignals[key] then
			attributeSignals[key].fire()
		end
	end
	function player:GetAttributeChangedSignal(key)
		if not attributeSignals[key] then
			local signal, fire = newSignal()
			attributeSignals[key] = { signal = signal, fire = fire }
		end
		return attributeSignals[key].signal
	end
	function player:FindFirstChild()
		return nil
	end
	function player:FindFirstChildOfClass(className)
		return if className == "Backpack" then backpack else nil
	end
	player.Character = makeCharacter(Vector3.new(0, 3, 0))
	table.insert(playerList, player)
	return player
end

FakePlayers.PlayerAdded = (newSignal())
FakePlayers.PlayerRemoving = (newSignal())
function FakePlayers:GetPlayers()
	return playerList
end
function FakePlayers:GetPlayerByUserId(id)
	for _, player in playerList do
		if player.UserId == id then
			return player
		end
	end
	return nil
end
function FakePlayers:GetPlayerFromCharacter(character)
	for _, player in playerList do
		if player.Character == character then
			return player
		end
	end
	return nil
end

-- Raycast simulé : le test choisit ce que touche le prochain rayon
local nextRaycast: any = nil
local workspaceAttributes: { [string]: any } = {}
local FakeWorkspace = setmetatable({
	Raycast = function()
		return nextRaycast
	end,
	GetServerTimeNow = function()
		return clock
	end,
	GetAttribute = function(_, key)
		return workspaceAttributes[key]
	end,
	SetAttribute = function(_, key, value)
		workspaceAttributes[key] = value
	end,
	FindFirstChild = function(_, name)
		return RealWorkspace:FindFirstChild(name)
	end,
}, {
	__index = function(_, key)
		return (RealWorkspace :: any)[key]
	end,
})

-- Chargeur de modules -------------------------------------------------------------------------------
local function moduleProxy(path: string): any
	return setmetatable({ __path = path }, {
		__index = function(_, key)
			if key == "WaitForChild" or key == "FindFirstChild" then
				return function(_, child)
					return moduleProxy(path .. "/" .. child)
				end
			elseif key == "Parent" then
				return moduleProxy(string.match(path, "^(.*)/[^/]+$") or "")
			end
			return moduleProxy(path .. "/" .. key)
		end,
	})
end

local statListeners: { (any, string, number) -> () } = {}
local overrides: { [string]: any } = {
	["shared/Net"] = FakeNet,
	["server/Services/DataService"] = {
		getProfile = function(player)
			return player.profile
		end,
		-- même comportement que le vrai DataService : statistique + abonnés (défis de saison)
		listeners = {},
		onStat = function(callback)
			table.insert(statListeners, callback)
		end,
		bumpStat = function(player, stat, amount)
			local delta = amount or 1
			local stats = player.profile and player.profile.Data.stats
			local value = nil
			if stats then
				stats[stat] = (stats[stat] or 0) + delta
				value = stats[stat]
			end
			for _, callback in statListeners do
				callback(player, stat, delta)
			end
			return value
		end,
		sanitizeBase = function() end,
		isLoaded = function()
			return true
		end,
	},
}

local guidCount = 0
local services = {
	Players = FakePlayers,
	Workspace = FakeWorkspace,
	Lighting = dataModel:GetService("Lighting"),
	ServerStorage = dataModel:GetService("ServerStorage"),
	ReplicatedStorage = { WaitForChild = function() return moduleProxy("shared") end },
	Debris = { AddItem = function() end },
	TweenService = { Create = function() return { Play = function() end } end },
	PhysicsService = {},
	HttpService = {
		JSONEncode = function(_, value)
			return serde.encode("json", value)
		end,
		GenerateGUID = function()
			guidCount += 1
			return "guid-" .. guidCount
		end,
	},
	RunService = { IsServer = function() return true end, IsStudio = function() return false end, Heartbeat = { Wait = function() return 0.1 end } },
	ProximityPromptService = { PromptTriggered = (newSignal()) },
	TextService = {
		FilterStringAsync = function(_, text)
			return {
				GetNonChatStringForBroadcastAsync = function()
					return (string.gsub(text, "grossier", "########"))
				end,
			}
		end,
	},
	GroupService = {},
	DataStoreService = { GetDataStore = function() error("DataStore réelle non utilisée dans la simulation") end },
	MarketplaceService = {
		PromptGamePassPurchaseFinished = (newSignal()),
		UserOwnsGamePassAsync = function()
			return false
		end,
	},
}

local cache = {}
local function load(path: string): any
	if overrides[path] then
		return overrides[path]
	end
	if cache[path] then
		return cache[path]
	end
	local folder = string.match(path, "^(.*)/[^/]+$") or ""
	local env = {
		game = {
			CreatorType = roblox.Enum.CreatorType.User,
			CreatorId = 1, -- Alice a créé le jeu
			PlaceVersion = 42,
			JobId = "0123456789abcdef",
			GetService = function(_, name)
				-- le décor est construit dans le vrai Workspace ; les rayons passent par le faux
				if name == "Workspace" and (path == "server/Services/WorldBuilder" or path == "server/Services/ModelLibrary" or path == "server/Services/TutorialService") then
					return RealWorkspace
				end
				return services[name] or error("service non simulé : " .. name)
			end,
		},
		script = { Parent = moduleProxy(folder) },
		require = function(target)
			return load(target.__path)
		end,
		Instance = {
			new = function(className)
				if className == "ForceField" then
					-- bouclier de réapparition : posé sur le personnage simulé
					return setmetatable({}, {
						__newindex = function(self, key, value)
							rawset(self, key, value)
							if key == "Parent" and type(value) == "table" then
								value.shield = self
							end
						end,
					})
				end
				return RealInstance.new(className)
			end,
		},
		CFrame = CFrame,
		Vector3 = Vector3,
		Vector2 = roblox.Vector2,
		Color3 = roblox.Color3,
		UDim = roblox.UDim,
		UDim2 = roblox.UDim2,
		Enum = roblox.Enum,
		PhysicalProperties = roblox.PhysicalProperties,
		NumberRange = roblox.NumberRange,
		NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		ColorSequence = roblox.ColorSequence,
		ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		RaycastParams = { new = function() return {} end },
		Random = {
			new = function(seed)
				math.randomseed(seed or 7)
				return {
					NextNumber = function(_, a, b)
						return (a or 0) + math.random() * ((b or 1) - (a or 0))
					end,
					NextInteger = function(_, a, b)
						return math.random(a, b)
					end,
				}
			end,
		},
		task = fakeTask,
		os = fakeOs,
		warn = function(...)
			print("warn:", ...)
		end,
	}
	local chunk = luau.load(fs.readFile("src/" .. path .. ".luau"), { debugName = path, environment = env })
	cache[path] = chunk()
	return cache[path]
end

-- Vérifications ----------------------------------------------------------------------------------------
local passed, failed = 0, 0
local function check(condition: boolean, message: string)
	if condition then
		passed += 1
	else
		failed += 1
		print("  ÉCHEC : " .. message)
	end
end
local function eq(actual, expected, message)
	check(actual == expected, message .. " (obtenu " .. tostring(actual) .. ", attendu " .. tostring(expected) .. ")")
end
local function section(name: string)
	print(name)
end

-- Monde et équipes --------------------------------------------------------------------------------------
local Config = load("shared/Config")
local Economy = load("shared/Economy")
local Items = load("shared/Items")
local WorldBuilder = load("server/Services/WorldBuilder")
local ModelLibrary = load("server/Services/ModelLibrary")
local CombatService = load("server/Services/CombatService")
local DefenseService = load("server/Services/DefenseService")
local WeaponService = load("server/Services/WeaponService")
local BaseService = load("server/Services/BaseService")
local RaidService = load("server/Services/RaidService")
local ArenaService = load("server/Services/ArenaService")
local ResearchService = load("server/Services/ResearchService")
local TravelService = load("server/Services/TravelService")
local ElevatorService = load("server/Services/ElevatorService")
local ThemeService = load("server/Services/ThemeService")
local MonetizationService = load("server/Services/MonetizationService")
local Monetization = load("shared/Monetization")
local Themes = load("shared/Themes")
local Research = load("shared/Research")

local slots = WorldBuilder.build()

-- Lune n'implémente pas Model:GetPivot / PivotTo : petite enveloppe qui les ajoute.
local function withPivot(real: any): any
	if typeof(real) ~= "Instance" or not (real:IsA("Model") or real:IsA("Folder")) then
		return real
	end
	return setmetatable({}, {
		__index = function(_, key)
			-- sans PrimaryPart, Roblox pivote autour du modèle : ici, autour de sa première pièce
			local function anchor(): BasePart
				return real.PrimaryPart or real:FindFirstChildWhichIsA("BasePart", true)
			end
			if key == "GetPivot" then
				return function()
					return anchor().CFrame
				end
			elseif key == "PivotTo" then
				return function(_, target)
					local delta = target * anchor().CFrame:Inverse()
					for _, descendant in real:GetDescendants() do
						if descendant:IsA("BasePart") then
							descendant.CFrame = delta * descendant.CFrame
						end
					end
				end
			elseif key == "FindFirstChild" then
				return function(_, name)
					return withPivot(real:FindFirstChild(name))
				end
			end
			local value = real[key]
			if type(value) == "function" then
				return function(_, ...)
					return value(real, ...)
				end
			end
			return value
		end,
		__newindex = function(_, key, value)
			real[key] = value
		end,
	})
end

local function fakePrompt()
	local triggered, fireTriggered = newSignal()
	local holdBegan, fireHold = newSignal()
	return { Triggered = triggered, PromptButtonHoldBegan = holdBegan, fire = fireTriggered, fireHold = fireHold }
end

local plots = {}
local realBuildings = {}
for _, slot in slots do
	realBuildings[slot.id] = slot.buildings
	slot.buildings = withPivot(slot.buildings)
	slot.vault.model = withPivot(slot.vault.model)
	slot.vault.collectPrompt = fakePrompt() :: any
	slot.vault.raidPrompt = fakePrompt() :: any
	table.insert(plots, {
		id = slot.id,
		slot = slot,
		members = {},
		status = "free",
		token = 1,
		multiplier = 1,
		incomePerSec = 0,
		busy = false,
	})
end

local plotChanged = {}
local FakePlotService = {
	getPlot = function(player)
		return player.plot
	end,
	onPlayerPlotChanged = function(callback)
		table.insert(plotChanged, callback)
	end,
	teleportToPlot = function(player, plot)
		player.Character:PivotTo(plot.slot.spawnCFrame)
	end,
	getPlots = function()
		return plots
	end,
}
local movement = 0
local cosmeticsApplied = 0
local FakePlayerService = {
	applyMovement = function()
		movement += 1
	end,
	applyCosmetics = function()
		cosmeticsApplied += 1
	end,
}

CombatService.init({ PlotService = FakePlotService, notify = notify })
DefenseService.init({ notify = notify })
WeaponService.init()
BaseService.init({}, { notify = notify })
RaidService.init(plots, { BaseService = BaseService, PlotService = FakePlotService, PlayerService = FakePlayerService, notify = notify })
ArenaService.init(plots, { BaseService = BaseService, notify = notify, arena = WorldBuilder.arena })
ResearchService.init(plots, { BaseService = BaseService, WeaponService = WeaponService, PlotService = FakePlotService, notify = notify })
TravelService.init({ PlotService = FakePlotService, notify = notify })
ElevatorService.init(plots)
ThemeService.init({ PlotService = FakePlotService, notify = notify })
MonetizationService.init({
	PlotService = FakePlotService,
	BaseService = BaseService,
	PlayerService = FakePlayerService,
	ResearchService = ResearchService,
	notify = notify,
})

local function newBase(owned: { string })
	local set = {}
	for _, id in owned do
		set[id] = true
	end
	return { credits = 0, totalEarned = 0, owned = set, rebirths = 0, boostUntil = 0, vault = 0, research = Research.newState() }
end

local function join(player, plot, owned: { string })
	table.insert(plot.members, player)
	player.plot = plot
	player:SetAttribute("PlotId", plot.id)
	plot.status = "active"
	plot.base = plot.base or newBase(owned)
	plot.slot.model:SetAttribute("TeamName", player.Name)
	BaseService.refreshStats(plot)
end

local function local2world(plot, x: number, z: number): Vector3
	return (plot.slot.origin * CFrame.new(x, 3, z)).Position
end

local alice = makePlayer("Alice", 1) -- base 1
local bob = makePlayer("Bob", 2) -- base 2
local carl = makePlayer("Carl", 3) -- sans base
local plotA, plotB = plots[1], plots[2]
local starter = { "drill_1", "drill_2", "solar", "drill_3", "scan_1" } -- 5 constructions : coffre pillable
join(alice, plotA, starter)
join(bob, plotB, starter)

-- 1. Règles de combat ------------------------------------------------------------------------------------
section("Règles de combat")
moveTo(alice, local2world(plotA, 0, 0))
moveTo(bob, local2world(plotA, 0, -40))
check(CombatService.teamOf(carl) == nil, "un joueur sans base n'a pas d'équipe")
check(CombatService.isTarget(bob, plotA), "Bob (autre équipe) est une cible pour la base 1")
check(not CombatService.isTarget(alice, plotA), "pas de tir ami")
check(not CombatService.isTarget(carl, plotA), "un joueur sans base n'est jamais une cible")
check(not CombatService.damage(carl, 10, { player = bob, label = "test" }), "on ne blesse pas un joueur sans base")
check(not CombatService.damage(bob, 10, { player = carl, label = "test" }), "un joueur sans base ne blesse personne")
local hx, hz = Config.hubCenter()
moveTo(bob, Vector3.new(hx + 5, 3, hz))
check(CombatService.isInSafeZone(bob.Character.root.Position), "la station est une zone sûre")
check(not CombatService.damage(bob, 10, { player = alice, label = "test" }), "personne n'est blessé dans la station")
moveTo(bob, local2world(plotA, 0, -40))
check(CombatService.damage(bob, 10, { player = alice, label = "test" }), "Alice peut blesser Bob")
check(bob.Character.humanoid.Health == 90, "Bob a perdu 10 PV")
bob.Character.shield = {}
check(not CombatService.damage(bob, 10, { player = alice, label = "test" }), "le bouclier de réapparition protège")
bob.Character.shield = nil
bob.Character.humanoid.Health = 100

-- 2. Coffre --------------------------------------------------------------------------------------------------
section("Coffre-fort")
plotA.incomePerSec = 10
local capacity = Economy.vaultCapacity(10)
BaseService.addToVault(plotA, capacity + 500)
check(plotA.base.vault == capacity, "le coffre est plafonné")
check(plotA.slot.model:GetAttribute("Vault") == capacity, "attribut Vault répliqué")
BaseService.collectVault(plotA, bob)
check(plotA.base.vault == capacity, "un ennemi ne peut pas vider le coffre avec Récupérer")
plotA.slot.vault.collectPrompt.fire(bob)
check(plotA.base.vault == capacity, "le bouton Récupérer ignore les autres équipes")
plotA.slot.vault.collectPrompt.fire(alice)
check(plotA.base.vault == 0 and plotA.base.credits == capacity, "Alice vide le coffre dans le portefeuille")

-- 3. Pillage --------------------------------------------------------------------------------------------------
section("Pillage")
local vaultPosition = plotA.slot.vault.model:GetPivot().Position
plotA.base.vault = 10000
plotA.base.owned = { drill_1 = true }
moveTo(bob, vaultPosition + Vector3.new(0, 0, -6))
plotA.slot.vault.raidPrompt.fire(bob)
check(plotA.base.vault == 10000, "une base débutante est protégée")
plotA.base.owned = newBase(starter).owned

moveTo(bob, local2world(plotA, 0, -70))
plotA.slot.vault.raidPrompt.fire(bob)
check(plotA.base.vault == 10000, "il faut être près du coffre pour piller")

moveTo(bob, vaultPosition + Vector3.new(0, 0, -6))
plotA.slot.vault.raidPrompt.fireHold(bob)
check(string.find(lastNotification(alice), "pille", 1, true) ~= nil, "Alice est prévenue du pillage en cours")
plotA.slot.vault.raidPrompt.fire(bob)
local stolen = math.floor(10000 * Config.Vault.raidPercent)
check(plotA.base.vault == 10000 - stolen, "Bob emporte " .. stolen)
check(bob:GetAttribute("Loot") == stolen, "Bob porte le butin")
check(movement > 0, "le pilleur est ralenti")
check(RaidService.carrying(bob) == stolen, "butin suivi par le serveur")
check(plotA.slot.model:GetAttribute("Alarm") == true, "l'alarme de la base d'Alice sonne")
check(typeof(plotA.slot.model:GetAttribute("AlarmAt")) == "Vector3", "l'alarme sait où est le coffre")
check(plotB.slot.model:GetAttribute("Alarm") ~= true, "pas d'alarme chez le pilleur")
local blast = false
for _, entry in sent do
	if entry.remote == "Effect" and entry.args[1] == "vaultBlast" and typeof(entry.args[2]) == "Vector3" then
		blast = true
	end
end
check(blast, "explosion du coffre envoyée à tout le monde")
plotA.slot.vault.raidPrompt.fire(bob)
check(plotA.base.vault == 10000 - stolen, "pas de second pillage avec un butin sur le dos")

-- Bob est éliminé par Alice : le butin retourne au coffre
local aliceKills = alice.profile.Data.stats.kills
CombatService.hookCharacter(bob)
bob.Character.shield = nil
CombatService.damage(bob, 200, { player = alice, label = "Pistolet laser" })
check(bob.Character.humanoid.Health == 0, "Bob est éliminé")
check(plotA.base.vault == 10000, "le butin est revenu dans le coffre d'Alice")
check(bob:GetAttribute("Loot") == 0, "Bob n'a plus de butin")
check(plotA.slot.model:GetAttribute("Alarm") == false, "l'alarme s'arrête quand le pilleur meurt")
check(alice.profile.Data.stats.kills == aliceKills + 1, "élimination comptée pour Alice")
check(bob.profile.Data.stats.deaths == 1, "mort comptée pour Bob")

-- Bob réapparaît et retente : coffre verrouillé
bob.Character = makeCharacter(vaultPosition + Vector3.new(0, 0, -6))
plotA.slot.vault.raidPrompt.fire(bob)
check(plotA.base.vault == 10000, "coffre verrouillé juste après un pillage")
check(string.find(lastNotification(bob), "verrouillé", 1, true) ~= nil, "Bob sait que le coffre est verrouillé")

-- après le verrou, Bob pille puis rentre chez lui
advance(Config.Vault.raidCooldown + 1, 1)
plotA.slot.vault.raidPrompt.fire(bob)
check(bob:GetAttribute("Loot") == stolen, "nouveau pillage après le verrou")
check(plotA.slot.model:GetAttribute("Alarm") == true, "l'alarme repart au nouveau pillage")
local bobCredits = plotB.base.credits
moveTo(bob, local2world(plotB, 0, 0))
advance(0.5)
check(plotB.base.credits == bobCredits + stolen, "butin déposé dans la base de Bob")
check(bob:GetAttribute("Loot") == 0, "butin déposé")
check(plotA.slot.model:GetAttribute("Alarm") == false, "l'alarme s'arrête quand le pilleur est rentré")
check(bob.profile.Data.stats.raids == 1, "pillage réussi compté")

-- un pilleur qui quitte son équipe perd son butin (rendu au coffre)
advance(Config.Vault.raidCooldown + 1, 1)
moveTo(bob, vaultPosition + Vector3.new(0, 0, -6))
local before = plotA.base.vault
plotA.slot.vault.raidPrompt.fire(bob)
check(plotA.base.vault < before, "troisième pillage")
for _, callback in plotChanged do
	callback(bob)
end
check(plotA.base.vault == before, "butin rendu quand le pilleur change d'équipe")

-- vol de recherche : Alice recherche les Champs de force, Bob l'Optique laser
advance(Config.Vault.raidCooldown + 1, 1)
plotA.base.research.current = "forcefields"
plotA.base.research.progress.forcefields = 400
plotB.base.research.current = "optics"
plotB.base.research.progress.optics = 0
bob.Character = makeCharacter(vaultPosition + Vector3.new(0, 0, -6))
plotA.slot.vault.raidPrompt.fire(bob)
local stolenScience = math.floor(400 * Research.raidPercent)
check(bob:GetAttribute("LootResearch") == stolenScience, "Bob emporte " .. stolenScience .. " PR de recherche")
check(plotA.base.research.progress.forcefields == 400 - stolenScience, "la recherche d'Alice a reculé")
plotB.base.research.current = "automation" -- Bob change de recherche après le braquage
moveTo(bob, local2world(plotB, 0, 0))
advance(0.25)
check(plotB.base.research.progress.optics == stolenScience, "la science volée va à la recherche menée au moment du braquage")
check((plotB.base.research.progress.automation or 0) == 0, "pas à la nouvelle recherche")
check(bob:GetAttribute("LootResearch") == 0, "science déposée")

-- et si le voleur est éliminé, la science retourne à la base pillée
advance(Config.Vault.raidCooldown + 1, 1)
plotA.base.research.current = "forcefields"
plotA.base.research.progress.forcefields = 400
bob.Character = makeCharacter(vaultPosition + Vector3.new(0, 0, -6))
CombatService.hookCharacter(bob)
bob.Character.shield = nil
plotA.slot.vault.raidPrompt.fire(bob)
check(plotA.base.research.progress.forcefields == 400 - stolenScience, "deuxième vol de science")
CombatService.damage(bob, 200, { player = alice, label = "test" })
check(plotA.base.research.progress.forcefields == 400, "science rendue à Alice quand Bob est éliminé")
bob.Character = makeCharacter(local2world(plotB, 0, 0))

-- 4. Drapeau --------------------------------------------------------------------------------------------------
section("Drapeau de l'Arène")
local arena = WorldBuilder.arena.model
moveTo(bob, local2world(plotB, 0, 0))
moveTo(alice, Vector3.new(2, 3, 0))
local multiplierBefore = plotA.multiplier
advance(Config.Arena.captureTime / 2)
check(arena:GetAttribute("CapturePlotId") == plotA.id, "Alice est en train de capturer")
check(arena:GetAttribute("OwnerPlotId") == 0, "pas encore capturé à mi-chemin")
advance(Config.Arena.captureTime / 2 + 0.5)
check(arena:GetAttribute("OwnerPlotId") == plotA.id, "Alice a capturé le drapeau")
check(plotA.hasFlag == true, "la base 1 tient le drapeau")
check(math.abs(plotA.multiplier - multiplierBefore * Config.Arena.bonus) < 1e-6, "bonus de revenus du drapeau appliqué")
check(plotA.slot.model:GetAttribute("HasFlag") == true, "attribut HasFlag répliqué")
check(alice.profile.Data.stats.captures == 1, "capture comptée")

-- Bob arrive : contesté, rien ne bouge
moveTo(bob, Vector3.new(-2, 3, 0))
advance(Config.Arena.captureTime + 1)
check(arena:GetAttribute("Contested") == true, "drapeau contesté à deux équipes")
check(arena:GetAttribute("OwnerPlotId") == plotA.id, "pas de capture quand c'est contesté")

-- Alice part : Bob capture
moveTo(alice, local2world(plotA, 0, 0))
advance(Config.Arena.captureTime + 1)
check(arena:GetAttribute("OwnerPlotId") == plotB.id, "Bob a pris le drapeau")
check(plotA.hasFlag == false and plotB.hasFlag == true, "le bonus change de camp")
check(math.abs(plotA.multiplier - multiplierBefore) < 1e-6, "Alice perd le bonus")

-- un joueur sans base ne peut rien capturer
moveTo(bob, local2world(plotB, 0, 0))
moveTo(carl, Vector3.new(0, 3, 0))
advance(Config.Arena.captureTime + 1)
check(arena:GetAttribute("OwnerPlotId") == plotB.id, "un joueur sans base ne capture pas")

-- l'équipe qui tient le drapeau quitte le serveur : drapeau libre
plotB.status = "free"
plotB.members = {}
advance(0.25)
check(arena:GetAttribute("OwnerPlotId") == 0, "drapeau libéré quand l'équipe part")

-- Noël : le drapeau devient un sapin, qui se prend pareil
local arenaInfo = WorldBuilder.arena
eq(arena:GetAttribute("Prize"), "flag", "drapeau hors saison")
workspaceAttributes.Season = "noel"
advance(0.25)
eq(arena:GetAttribute("Prize"), "tree", "sapin pendant la saison")
local tree = ArenaService.tree()
check(tree ~= nil and tree.Parent == arena, "le sapin est planté au centre de l'Arène")
check(arenaInfo.flag.Transparency == 1 and not arenaInfo.flagParts[2].CanCollide, "le mât et le drapeau disparaissent")
check(arenaInfo.flagParts[1].Transparency < 1, "le podium reste sous le sapin")
eq(arenaInfo.flagLabel.Text, "Sapin libre", "étiquette du sapin")
moveTo(alice, Vector3.new(2, 3, 0))
advance(Config.Arena.captureTime + 1)
check(arena:GetAttribute("OwnerPlotId") == plotA.id, "Alice prend le sapin")
check(string.find(lastNotification(alice), "sapin", 1, true) ~= nil, "annonce : le sapin")
local star = tree and tree:FindFirstChild("Star")
check(star ~= nil and star.Color == plotA.slot.color, "l'étoile prend la couleur de l'équipe")
check(plotA.hasFlag == true, "le sapin donne le même bonus")
workspaceAttributes.Season = ""
advance(0.25)
eq(arena:GetAttribute("Prize"), "flag", "retour au drapeau après la saison")
check(tree and tree.Parent == nil, "le sapin est retiré")
check(arenaInfo.flag.Transparency < 1 and arenaInfo.flag.Color == plotA.slot.color, "le drapeau revient aux couleurs de l'équipe")
moveTo(alice, local2world(plotA, 0, 0))
plotB.status = "active"
plotB.members = { bob }

-- 5. Défenses -------------------------------------------------------------------------------------------------
section("Défenses")
for _, id in { "barrier_gate", "tower_1" } do
	plotA.base.owned[id] = true
	ModelLibrary.buildItem(realBuildings[plotA.id], plotA.slot.origin, Items.ById[id], plotA.slot.color)
end
DefenseService.attach(plotA)
check(plotA.defense.towers.tower_1 ~= nil, "tour enregistrée")
check(#plotA.defense.barriers == 1, "barrière enregistrée")
check(plotA.defense.barriers[1].half.Y * 2 >= load("shared/Config").WallHeight, "la barrière couvre toute la hauteur des murs (pas de saut en jet pack)")

-- Bob traverse la barrière de l'entrée ; Alice aussi (elle ne doit rien prendre)
bob.Character = makeCharacter(local2world(plotA, 0, -77))
alice.Character = makeCharacter(local2world(plotA, 2, -77))
nextRaycast = nil -- ligne de vue dégagée
advance(0.25)
check(bob.Character.humanoid.Health < 100, "la barrière laser blesse Bob")
check(alice.Character.humanoid.Health == 100, "la barrière ne blesse pas son équipe")

-- la tour tire sur Bob hors de la barrière mais à portée
bob.Character = makeCharacter(local2world(plotA, -40, -95))
advance(2)
check(bob.Character.humanoid.Health < 100, "la tour tire sur Bob à portée")
local towerShots = 0
for _, message in sent do
	if message.remote == "Shot" and message.args[3] == "tower" then
		towerShots += 1
	end
end
check(towerShots > 0, "les tirs de la tour sont envoyés aux clients")

-- hors de portée : rien
bob.Character = makeCharacter(local2world(plotA, 0, -300))
advance(2)
check(bob.Character.humanoid.Health == 100, "hors de portée, la tour ne tire pas")

-- ligne de vue bloquée : rien
bob.Character = makeCharacter(local2world(plotA, -40, -95))
nextRaycast = { Instance = { IsDescendantOf = function() return false end }, Position = Vector3.new() }
advance(2)
check(bob.Character.humanoid.Health == 100, "pas de tir sans ligne de vue")
nextRaycast = nil

-- 6. Armes ----------------------------------------------------------------------------------------------------
section("Armes")
WeaponService.syncPlayer(bob)
check(#bob.backpack:GetChildren() == 1, "sans recherche, seulement la matraque")
plotB.base.research.done.optics = true -- avancée « Optique laser » terminée
WeaponService.syncPlayer(bob)
local tools = {}
for _, child in bob.backpack:GetChildren() do
	tools[child:GetAttribute("WeaponId")] = true
end
check(tools.baton and tools.pistol and not tools.rifle, "Bob reçoit la matraque et le pistolet (pas le fusil)")
WeaponService.syncPlayer(carl)
check(#carl.backpack:GetChildren() == 0, "pas d'arme sans base")

local fire = remotes.WeaponFire.fire
local function fakeTool(id: string)
	return { GetAttribute = function() return id end, FindFirstChild = function() return nil end }
end
-- Bob vise Alice avec le pistolet
bob.Character = makeCharacter(local2world(plotA, 0, -110))
alice.Character = makeCharacter(local2world(plotA, 0, -100))
bob.Character.tool = fakeTool("pistol")
nextRaycast = { Instance = alice.Character.root, Position = alice.Character.root.Position }
fire(bob, "pistol", alice.Character.root.Position)
check(alice.Character.humanoid.Health == 100 - load("shared/Weapons").ById.pistol.damage, "le pistolet touche Alice")
fire(bob, "pistol", alice.Character.root.Position)
check(alice.Character.humanoid.Health == 100 - load("shared/Weapons").ById.pistol.damage, "cadence de tir respectée")
clock += 1
fire(bob, "rifle", alice.Character.root.Position)
check(alice.Character.humanoid.Health == 100 - load("shared/Weapons").ById.pistol.damage, "arme non débloquée refusée")
bob.Character.tool = nil
fire(bob, "pistol", alice.Character.root.Position)
check(alice.Character.humanoid.Health == 100 - load("shared/Weapons").ById.pistol.damage, "arme pas en main refusée")
fire(bob, "pistol", "pas un vecteur")
fire(bob, 42, Vector3.new())
check(true, "entrées invalides ignorées sans erreur")

-- Bob détruit la tour d'Alice
bob.Character.tool = fakeTool("pistol")
local tower = plotA.defense.towers.tower_1
local towerPart = tower.model:FindFirstChild("Platform")
local shots = 0
while tower.disabledUntil == 0 and shots < 100 do
	clock += 1
	nextRaycast = { Instance = towerPart, Position = towerPart.CFrame.Position }
	fire(bob, "pistol", towerPart.CFrame.Position)
	shots += 1
end
check(tower.disabledUntil > 0, "la tour est détruite après " .. shots .. " tirs")
check(tower.model:GetAttribute("Destroyed") == true, "tour marquée détruite")
bob.Character = makeCharacter(local2world(plotA, -40, -95))
nextRaycast = nil
advance(2)
check(bob.Character.humanoid.Health == 100, "une tour détruite ne tire plus")
advance(Config.Combat.towerRespawn + 1)
check(tower.disabledUntil == 0 and tower.hp == Items.ById.tower_1.health, "la tour se répare")
bob.Character = makeCharacter(local2world(plotA, -40, -95))
advance(2)
check(bob.Character.humanoid.Health < 100, "la tour réparée tire de nouveau")

-- Alice ne peut pas endommager sa propre tour
local hpBefore = tower.hp
alice.Character.tool = fakeTool("pistol")
clock += 1
nextRaycast = { Instance = towerPart, Position = towerPart.CFrame.Position }
fire(alice, "pistol", towerPart.CFrame.Position)
check(tower.hp == hpBefore, "on n'endommage pas ses propres tours")
nextRaycast = nil

-- 7. Scientifiques et recherche ----------------------------------------------------------------------
section("Scientifiques")
plotB.base.research.done.optics = nil
local rollRemote = remotes.RollScientist.fire
local chooseRemote = remotes.SetResearch.fire
plotB.base.credits = 0
plotB.base.research = Research.newState()
plotB.incomePerSec = 0
local shopX, shopZ = Config.shopCenter()
local shopPosition = Vector3.new(shopX, 3, shopZ)
check(CombatService.isInSafeZone(shopPosition), "la boutique de scientifiques est une zone sûre")
check(not CombatService.isInSafeZone(Vector3.new(0, 3, 0)), "le centre de l'Arène n'est pas une zone sûre")
check(WorldBuilder.shop ~= nil and #WorldBuilder.shop.prompts == #Research.Packs, "un présentoir par paquet à la boutique")
bob.Character = makeCharacter(Vector3.new(0, 3, 0)) -- loin de la boutique
plotB.base.credits = 1e9
clock += 1
rollRemote(bob, "intern")
check(#plotB.base.research.scientists == 0, "pas d'achat loin de la boutique")
check(string.find(lastNotification(bob), "boutique", 1, true) ~= nil, "Bob est envoyé à la boutique")
bob.Character = makeCharacter(shopPosition + Vector3.new(Config.Shop.radius + 2, 0, 0)) -- au bord de la boutique
plotB.base.credits = 0
clock += 1
rollRemote(bob, "intern")
check(#plotB.base.research.scientists == 0, "pas de recrutement sans crédits")
plotB.base.credits = 1e9
clock += 1
local sentBefore = #sent
rollRemote(bob, "intern")
check(#plotB.base.research.scientists == 1, "un scientifique recruté")
check(plotB.base.credits == 1e9 - Research.Packs[1].cost, "paquet payé")
local first = plotB.base.research.scientists[1]
check(Research.ScientistById[first.kind] and Research.ScientistById[first.kind].pack == "intern", "un scientifique du Paquet Stagiaire")
check(plotB.base.research.discovered[first.kind] == true, "ajouté à la collection")
check(string.find(plotB.slot.model:GetAttribute("Discovered"), first.kind, 1, true) ~= nil, "collection répliquée")
local reveal = nil
for i = sentBefore + 1, #sent do
	if sent[i].remote == "Effect" and sent[i].args[2] == "scientist" then
		reveal = sent[i].args
	end
end
check(reveal ~= nil and reveal[3] == first.kind and reveal[5] == true, "carte de révélation « nouveau dans la collection »")
check(reveal ~= nil and reveal[6] == bob.UserId, "l'animation d'ouverture est jouée chez celui qui a ouvert le paquet")
check(plotB.base.research.current == "automation", "le labo choisit la première recherche")
check(type(plotB.slot.model:GetAttribute("Scientists")) == "string", "liste des scientifiques répliquée")
check(#plotB.slot.lab.scientists:GetChildren() == 1, "le scientifique apparaît dans le labo")
clock += 1
alice.Character = makeCharacter(shopPosition)
rollRemote(alice, "nobel")
check(#plotB.base.research.scientists == 1, "Alice ne recrute pas pour la base de Bob")
rollRemote(bob, "inconnu")
rollRemote(bob, 12)
check(#plotB.base.research.scientists == 1, "paquet invalide ignoré")
for _ = 1, 10 do
	clock += 1
	rollRemote(bob, "nobel")
end
check(#plotB.base.research.scientists == Research.maxScientists, "labo plafonné à " .. Research.maxScientists)
check(#plotB.slot.lab.scientists:GetChildren() == Research.maxScientists, Research.maxScientists .. " scientifiques affichés au sous-sol")
eq(Economy.labSlots(plotB.base.owned), Research.baseSlots, "3 postes de recherche au départ")
local working = 0
for _, figure in plotB.slot.lab.scientists:GetChildren() do
	local body = if figure:IsA("BasePart") then figure else figure:FindFirstChildWhichIsA("BasePart", true)
	local here = plotB.slot.origin:PointToObjectSpace(body.CFrame.Position)
	check(here.Y < 0, "les scientifiques travaillent au sous-sol")
	for _, slot in Items.Layout.Lab.slots do
		if math.abs(here.X - slot.x) < 2.5 and math.abs(here.Z - slot.z) < 3 then
			working += 1
			break
		end
	end
end
eq(working, Research.baseSlots, "seuls 3 scientifiques sont à un poste, les autres attendent")
local rateBefore = Economy.researchRate(plotB.base.owned, plotB.base.research.scientists)
plotB.base.owned.labslot_4 = true
plotB.base.owned.supercomputer = true
ResearchService.publish(plotB)
local rateAfter = Economy.researchRate(plotB.base.owned, plotB.base.research.scientists)
local expectedRate = 0
for index = 1, Research.baseSlots + 1 do
	expectedRate += Research.speed(plotB.base.research.scientists[index])
end
expectedRate *= 1.25
check(math.abs(rateAfter - expectedRate) < 1e-6 and rateAfter > rateBefore * 1.25, "un poste de plus et le supercalculateur accélèrent la recherche")
check((plotB.slot.model:GetAttribute("ResearchSlots") or 0) == 4, "nombre de postes répliqué")
plotB.base.owned.labslot_4 = nil
plotB.base.owned.supercomputer = nil
ResearchService.publish(plotB)
for _, scientist in plotB.base.research.scientists do
	check(Research.speed(scientist) >= Research.ScientistById.victor.speed, "les Prix Nobel ont remplacé le Stagiaire")
end
check(Research.collectionCount(plotB.base.research.discovered) >= 2, "la collection grandit")
-- le prix suit les sauts hyperespace
plotB.base.rebirths = 1
local creditsBefore = plotB.base.credits
clock += 1
rollRemote(bob, "intern")
check(creditsBefore - plotB.base.credits >= Research.packCost(Research.Packs[1], 1) - math.floor(Research.packCost(Research.Packs[1], 1) * Research.dismissRefund) - 1, "prix après un saut")
plotB.base.rebirths = 0

-- choisir une recherche
clock += 1
chooseRemote(bob, "robotics")
check(plotB.base.research.current ~= "robotics", "Robotique impossible sans Champs de force")
clock += 1
chooseRemote(bob, "optics")
check(plotB.base.research.current == "optics", "Bob lance l'Optique laser")

-- la recherche avance et débloque le pistolet
for _, child in bob.backpack:GetChildren() do
	child:Destroy()
end
local remaining = Research.TechById.optics.cost - (plotB.base.research.progress.optics or 0)
local seconds = math.ceil(remaining / Economy.researchRate(plotB.base.owned, plotB.base.research.scientists)) + 1
advance(seconds, 1)
check(plotB.base.research.done.optics == true, "Optique laser terminée")
local hasPistol = false
for _, child in bob.backpack:GetChildren() do
	if child:GetAttribute("WeaponId") == "pistol" then
		hasPistol = true
	end
end
check(hasPistol, "le Pistolet laser est donné à l'équipe")
check(string.find(plotB.slot.model:GetAttribute("ResearchDone"), "optics", 1, true) ~= nil, "avancées terminées répliquées")

-- la défense apparaît après Champs de force
clock += 1
chooseRemote(bob, "forcefields")
plotB.base.research.progress.forcefields = Research.TechById.forcefields.cost - 1
advance(1, 1)
check(plotB.base.research.done.forcefields == true, "Champs de force terminés")
local gatePad = plotB.slot.pads.barrier_gate
check(gatePad:GetAttribute("State") == "available", "le bouton de la barrière laser apparaît")

-- 8. Téléportation (boutons « Ma base » et « Boutique ») -------------------------------------------
section("Téléportation")
local travelRemote = remotes.Travel.fire
local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end
bob.Character = makeCharacter(Vector3.new(0, 3, 0))
CombatService.hookCharacter(bob)
bob.Character.shield = nil
clock += 100
travelRemote(bob, "shop")
check(ResearchService.isAtShop(bob.Character.root.Position), "« Boutique » mène à la boutique")
check(CombatService.isInSafeZone(bob.Character.root.Position), "on arrive en zone sûre")
check(flatDistance(bob.Character.root.Position, shopPosition) > 4, "on n'arrive pas dans le présentoir central")
check(bob:GetAttribute("TravelReadyAt") == clock + Config.Travel.cooldown, "recharge affichée sur les boutons")
local sentTeleport = false
for i = #sent, math.max(1, #sent - 3), -1 do
	if sent[i].remote == "Effect" and sent[i].args[2] == "teleport" then
		sentTeleport = true
	end
end
check(sentTeleport, "effet de téléportation")
clock += 1
travelRemote(bob, "base")
check(ResearchService.isAtShop(bob.Character.root.Position), "pas de nouvelle téléportation pendant la recharge")
check(string.find(lastNotification(bob), "Recharge", 1, true) ~= nil, "Bob est prévenu de la recharge")
clock += Config.Travel.cooldown
travelRemote(bob, "base")
check(flatDistance(bob.Character.root.Position, plotB.slot.spawnCFrame.Position) < 1, "« Ma base » ramène à sa base")
-- pas de fuite en plein combat
clock += Config.Travel.cooldown + 1
alice.Character = makeCharacter(Vector3.new(0, 3, 0))
CombatService.hookCharacter(alice)
check(CombatService.damage(bob, 5, { player = alice, label = "test" }), "Alice touche Bob")
clock += 1
travelRemote(bob, "shop")
check(not ResearchService.isAtShop(bob.Character.root.Position), "pas de téléportation juste après un coup")
check(string.find(lastNotification(bob), "combat", 1, true) ~= nil, "Bob est prévenu (combat)")
clock += Config.Travel.combatLock
travelRemote(bob, "shop")
check(ResearchService.isAtShop(bob.Character.root.Position), "téléportation possible une fois à l'abri")
-- pas de téléportation avec un butin
clock += Config.Travel.cooldown + Config.Travel.combatLock + 1
bob:SetAttribute("Loot", 500)
travelRemote(bob, "base")
check(ResearchService.isAtShop(bob.Character.root.Position), "pas de téléportation avec un butin")
check(string.find(lastNotification(bob), "butin", 1, true) ~= nil, "Bob doit ramener le butin à pied")
bob:SetAttribute("Loot", 0)
bob:SetAttribute("LootResearch", 40)
travelRemote(bob, "base")
check(ResearchService.isAtShop(bob.Character.root.Position), "ni avec de la science volée")
bob:SetAttribute("LootResearch", 0)
-- sans base : seulement la boutique
local dave = makePlayer("Dave", 99)
clock += 1
travelRemote(dave, "base")
check(flatDistance(dave.Character.root.Position, Vector3.new(0, 0, 0)) < 1, "pas de « Ma base » sans base")
travelRemote(dave, "lune")
travelRemote(dave, 42)
check(flatDistance(dave.Character.root.Position, Vector3.new(0, 0, 0)) < 1, "destination invalide ignorée")
clock += 1
travelRemote(dave, "shop")
check(ResearchService.isAtShop(dave.Character.root.Position), "la boutique est ouverte à tous")

-- 9. Thèmes de base ------------------------------------------------------------------------------------
section("Thèmes de base")
local themeRemote = remotes.SetTheme.fire
local function color3(c: { number }): any
	return roblox.Color3.fromRGB(c[1], c[2], c[3])
end
local function close(a: any, b: any): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.01
end
local function countColor(root: any, color: any): number
	local count = 0
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and close(d.Color, color) then
			count += 1
		end
	end
	return count
end
local slotB = plotB.slot
slotB.claimPad.Color = slotB.color -- base revendiquée : cercle aux couleurs de l'équipe
ModelLibrary.buildItem(realBuildings[slotB.id], slotB.origin, Items.ById.tower_1, ThemeService.accent(plotB)) -- un bâtiment existant
local teamColorParts = countColor(slotB.model:FindFirstChild("Static"), slotB.color)
check(teamColorParts > 5, "néons aux couleurs de l'équipe au départ")
local gold = color3(Themes.ById.gold.accent)
clock += 2
themeRemote(bob, "gold")
check((plotB.base.theme or "default") == "default", "pas de thème Or sans le pass")
check(string.find(lastNotification(bob), "boutique", 1, true) ~= nil, "Bob est envoyé à la boutique")
bob:SetAttribute("Pass_ThemeGold", true)
clock += 2
themeRemote(bob, "gold")
check(plotB.base.theme == "gold", "thème Or appliqué")
check(slotB.model:GetAttribute("Theme") == "gold", "thème répliqué")
check(countColor(slotB.model:FindFirstChild("Static"), gold) >= teamColorParts - 1, "néons de la base dorés")
check(close(slotB.claimPad.Color, slotB.color), "le cercle garde la couleur de l'équipe")
check(slotB.model.PrimaryPart.Material == roblox.Enum.Material.Foil, "sol en feuille d'or")
check(countColor(slotB.buildings, gold) > 0, "bâtiments existants dorés")
check(countColor(slotB.buildings, slotB.color) == 0, "plus de néon d'équipe sur les bâtiments")
check(string.find(lastNotification(alice) or "", "Or", 1, true) == nil, "les autres équipes ne sont pas notifiées")
-- les nouveaux bâtiments prennent la couleur du thème
check(close(ThemeService.accent(plotB), gold), "nouveaux bâtiments aux couleurs du thème")
clock += 2
themeRemote(bob, "ice")
check(plotB.base.theme == "gold", "pas de thème Glace sans son pass")
clock += 2
themeRemote(bob, "default")
check(plotB.base.theme == "default", "retour au thème Standard (gratuit)")
check(countColor(slotB.model:FindFirstChild("Static"), slotB.color) >= teamColorParts, "néons revenus aux couleurs de l'équipe")
check(countColor(slotB.model, gold) == 0, "plus aucun néon doré")
check(slotB.model.PrimaryPart.Material == roblox.Enum.Material.DiamondPlate, "sol d'origine")
clock += 2
themeRemote(alice, "gold")
check(plotA.base.theme == nil or plotA.base.theme == "default", "Alice n'a pas le pass Or")
themeRemote(bob, "arc-en-ciel")
themeRemote(bob, 7)
check(plotB.base.theme == "default", "thème invalide ignoré")

-- 10. Pack de départ et largage ------------------------------------------------------------------------
section("Pack de départ et largage")
bob.profile.Data.cosmetics = { trail = false }
bob.profile.Data.starterPackBought = false
plotB.base.research = Research.newState()
plotB.base.boostUntil = 0
local starter = Monetization.productByKey("StarterPack")
check(MonetizationService.grantProduct(starter, bob, plotB) == true, "pack de départ donné")
eq(#plotB.base.research.scientists, 1, "un scientifique offert")
local gift = Research.ScientistById[plotB.base.research.scientists[1].kind]
check(gift.pack == Monetization.Starter.pack and Research.RarityRank[gift.rarity] >= Research.RarityRank.rare, "scientifique Rare ou mieux du bon paquet")
check(plotB.base.boostUntil >= fakeOs.time() + Config.BoostDuration - 1, "Surcharge de 15 min")
check(bob:GetAttribute("Cosmetic_Trail") == true and bob.profile.Data.cosmetics.trail == true, "Traînée cosmique débloquée et sauvegardée")
check(bob:GetAttribute("StarterPackBought") == true and bob.profile.Data.starterPackBought == true, "pack de départ marqué comme acheté")
check(cosmeticsApplied > 0, "traînée affichée tout de suite")
-- labo plein de scientifiques plus rapides : le prix du paquet est rendu
plotB.base.research = Research.newState()
for i = 1, Research.maxScientists do
	Research.addScientist(plotB.base.research.scientists, { id = 100 + i, kind = "omega" })
end
plotB.base.research.nextId = 200
local before = plotB.base.credits
MonetizationService.grantProduct(starter, bob, plotB)
eq(plotB.base.credits - before, Research.packCost(Research.PackById[Monetization.Starter.pack], plotB.base.rebirths), "labo plein : prix du paquet rendu en crédits")

local airdrop = Monetization.productByKey("Airdrop")
plotA.incomePerSec, plotB.incomePerSec = 100, 0
local creditsA, creditsB = plotA.base.credits, plotB.base.credits
notifications = {}
local sentBeforeDrop = #sent
check(MonetizationService.grantProduct(airdrop, alice, plotA) == true, "largage donné")
eq(plotA.base.credits - creditsA, Monetization.creditPackAmount(airdrop, 100) * Monetization.AirdropGiverMultiplier, "l'équipe d'Alice reçoit le double")
eq(plotB.base.credits - creditsB, Monetization.creditPackAmount(airdrop, 0), "l'équipe de Bob reçoit sa part (minimum)")
for _, who in { alice, bob, carl } do
	check(string.find(lastNotification(who), "largage", 1, true) ~= nil, who.Name .. " voit l'annonce du largage")
end
check(string.find(lastNotification(carl), "Prends une base", 1, true) ~= nil, "Carl (sans base) est invité à revendiquer une base")
local drops = 0
for i = sentBeforeDrop + 1, #sent do
	if sent[i].remote == "Effect" and sent[i].args[2] == "airdrop" and sent[i].args[3] == "Alice" then
		drops += 1
	end
end
check(drops >= 2, "une caisse tombe dans chaque base")
eq(alice.profile.Data.stats.airdrops, 1, "statistique des largages offerts")

-- 11. Vengeance ----------------------------------------------------------------------------------------------
section("Vengeance")
local revenge = Monetization.productByKey("Revenge")
check(revenge ~= nil and revenge.kind == "revenge", "produit Vengeance déclaré")
check(revenge ~= nil and revenge.suggestedPrice == 25, "prix conseillé : 25 R$")

local function fresh(player, position: Vector3)
	player.Character = makeCharacter(position)
	CombatService.hookCharacter(player)
	player.Character.shield = nil -- pas de bouclier de réapparition dans ces tests
end
local function heard(player, needle: string): boolean
	for _, text in notifications[player.Name] or {} do
		if string.find(text, needle, 1, true) then
			return true
		end
	end
	return false
end
local alicePos, bobPos = local2world(plotA, 0, 0), local2world(plotB, 0, 0)
local function bobKillsAlice()
	fresh(alice, alicePos)
	fresh(bob, bobPos)
	CombatService.damage(alice, 500, { player = bob, label = "Pistolet laser" })
	fresh(alice, alicePos) -- Alice réapparaît
end

-- Bob élimine Alice : elle peut se venger pendant la fenêtre
bobKillsAlice()
check(alice:GetAttribute("RevengeTarget") == "Bob", "Alice voit qui se venger")
eq(alice:GetAttribute("RevengeUntil"), clock + Config.Revenge.window, "fin de la fenêtre publiée (heure serveur)")
check(CombatService.revengeTarget(alice) == bob, "Bob est la cible de la vengeance d'Alice")
check(CombatService.revengeTarget(bob) == nil, "Bob n'a personne à venger")

-- Alice achète la vengeance : Bob est foudroyé
local bobKills, bobDeaths, aliceKills2 = bob.profile.Data.stats.kills, bob.profile.Data.stats.deaths, alice.profile.Data.stats.kills
notifications = {}
local sentBefore = #sent
check(MonetizationService.grantProduct(revenge, alice, plotA) == true, "vengeance donnée")
eq(bob.Character.humanoid.Health, 0, "Bob est foudroyé")
eq(bob.profile.Data.stats.deaths, bobDeaths + 1, "mort comptée pour Bob")
eq(alice.profile.Data.stats.kills, aliceKills2, "la vengeance ne compte pas comme une élimination")
eq(bob.profile.Data.stats.kills, bobKills, "les éliminations de Bob ne changent pas")
eq(alice.profile.Data.stats.revenges, 1, "statistique des vengeances")
local bolt = false
for i = sentBefore + 1, #sent do
	local args = sent[i].args
	if sent[i].remote == "Effect" and args[1] == "revenge" and args[3] == "Alice" and args[4] == "Bob" then
		bolt = true
	end
end
check(bolt, "tout le serveur voit l'éclair")
check(heard(bob, "s'est vengé"), "Bob sait qui l'a foudroyé")
check(heard(alice, "est foudroyé"), "Alice est prévenue")
check(alice:GetAttribute("RevengeTarget") == nil, "une seule vengeance par mort (bouton masqué)")
check(CombatService.revengeTarget(bob) == nil and bob:GetAttribute("RevengeTarget") == nil, "pas de contre-vengeance pour Bob")

-- racheter sans nouvelle mort : compensée en crédits
fresh(bob, bobPos)
plotA.incomePerSec = 40
local creditsBefore = plotA.base.credits
notifications = {}
check(MonetizationService.grantProduct(revenge, alice, plotA) == true, "achat sans cible accepté")
eq(plotA.base.credits - creditsBefore, Monetization.creditPackAmount(revenge, 40), "achat sans cible : compensé en crédits")
check(bob.Character.humanoid.Health > 0, "personne n'est foudroyé sans cible")
check(heard(alice, "Plus personne"), "Alice sait pourquoi")

-- la fenêtre expire
bobKillsAlice()
advance(Config.Revenge.window + 1, 1)
check(CombatService.revengeTarget(alice) == nil, "plus de vengeance après la fenêtre")
creditsBefore = plotA.base.credits
MonetizationService.grantProduct(revenge, alice, plotA)
check(plotA.base.credits > creditsBefore and bob.Character.humanoid.Health > 0, "fenêtre passée : compensation, pas de foudre")

-- la cible est protégée : la foudre attend son retour en jeu
bobKillsAlice()
bob.Character.shield = {}
notifications = {}
MonetizationService.grantProduct(revenge, alice, plotA)
check(bob.Character.humanoid.Health > 0, "le bouclier retarde la foudre")
check(heard(alice, "dès qu'il revient"), "Alice sait que la foudre attend")
bob.Character.shield = nil
advance(1)
eq(bob.Character.humanoid.Health, 0, "Bob est foudroyé dès la fin de son bouclier")

-- la cible ne revient pas à temps : compensation
bobKillsAlice()
bob.Character.shield = {}
creditsBefore = plotA.base.credits
notifications = {}
MonetizationService.grantProduct(revenge, alice, plotA)
advance(Config.Revenge.pendingTime + 1, 1)
check(bob.Character.humanoid.Health > 0, "toujours protégé")
check(plotA.base.credits > creditsBefore and heard(alice, "à temps"), "délai d'attente passé : compensation")
bob.Character.shield = nil
advance(1)
check(bob.Character.humanoid.Health > 0, "pas de foudre après la compensation")

-- la cible quitte le serveur pendant l'attente : compensation
bobKillsAlice()
bob.Character.shield = {}
MonetizationService.grantProduct(revenge, alice, plotA)
creditsBefore = plotA.base.credits
notifications = {}
CombatService.clear(bob)
check(plotA.base.credits > creditsBefore and heard(alice, "est parti avant la foudre"), "cible partie : compensation")
bob.Character.shield = nil

-- la cible quitte le serveur avant l'achat : le bouton disparaît
bobKillsAlice()
CombatService.clear(bob)
check(alice:GetAttribute("RevengeTarget") == nil, "cible partie : bouton masqué")

-- se venger à la main rend la vengeance inutile
bobKillsAlice()
CombatService.damage(bob, 500, { player = alice, label = "Matraque" })
check(alice:GetAttribute("RevengeTarget") == nil, "Alice s'est vengée elle-même : plus de bouton")
check(bob:GetAttribute("RevengeTarget") == "Alice", "Bob peut se venger à son tour")
fresh(bob, bobPos)

-- 11. Tour du QG : ascenseur et conservation des avancées ------------------------------------------
section("Tour du QG")
local function elevatorPrompt(plot, name: string, level: number)
	for _, descendant in plot.slot.model:GetDescendants() do
		if descendant:IsA("ProximityPrompt") and descendant.Name == name and descendant:GetAttribute("Level") == level then
			return descendant
		end
	end
	return nil
end
local function localY(player): number
	return plotB.slot.origin:PointToObjectSpace(player.Character.root.Position).Y
end
plotB.base.owned.floor_1 = nil
ElevatorService.refresh(plotB)
local upBasement = elevatorPrompt(plotB, "ElevatorUp", -1)
local upGround = elevatorPrompt(plotB, "ElevatorUp", 0)
local downGround = elevatorPrompt(plotB, "ElevatorDown", 0)
check(upBasement ~= nil and upGround ~= nil and downGround ~= nil, "ascenseur au sous-sol et au rez-de-chaussée")
check(elevatorPrompt(plotB, "ElevatorDown", -1) == nil, "pas de bouton « Descendre » au sous-sol")
check(upBasement.Enabled and not upGround.Enabled, "« Monter » grisé tant que le 1er étage n'est pas construit")
bob.Character = makeCharacter(local2world(plotB, 50, 100))
clock += 1
ElevatorService.use(bob, downGround)
check(localY(bob) < -10, "« Descendre » emmène au sous-sol")
clock += 1
ElevatorService.use(bob, upGround)
check(localY(bob) < -10, "pas de montée sans étage construit")
clock += 1
ElevatorService.use(bob, upBasement)
check(math.abs(localY(bob) - 3.5) < 0.5, "« Monter » ramène au rez-de-chaussée")
ElevatorService.use(bob, downGround)
check(math.abs(localY(bob) - 3.5) < 0.5, "ascenseur limité : pas deux trajets dans la même seconde")
plotB.base.owned.floor_1 = true
ElevatorService.refresh(plotB)
check(upGround.Enabled, "1er étage construit : « Monter » disponible")
clock += 1
ElevatorService.use(bob, upGround)
check(math.abs(localY(bob) - (Items.Layout.Tower.levelHeight + 3.5)) < 0.5, "« Monter » emmène au 1er étage")
check(ElevatorService.destination(plotB.base.owned, 1, true) == nil, "pas de 2e étage sans l'acheter")
plotB.base.owned.floor_1 = nil
ElevatorService.refresh(plotB)
check(Items.ById.rocket.level == Items.Layout.Tower.roofLevel, "la fusée se construit sur le toit terrasse")
check(Items.ById.lab == nil or Items.ById.lab.level == 0, "le labo reste au rez-de-chaussée")

-- le saut hyperespace garde les avancées et les scientifiques
plotB.base.research.done.optics = true
plotB.base.research.progress.automation = 42
local scientistsBefore = #plotB.base.research.scientists
for _, item in Items.List do
	plotB.base.owned[item.id] = true
end
plotB.busy = false
BaseService.rebirth(plotB, bob)
advance(15, 1)
check(plotB.base.rebirths >= 1 and next(plotB.base.owned) == nil, "saut hyperespace : la base repart de zéro")
check(plotB.base.research.done.optics == true, "saut hyperespace : les avancées sont conservées")
check(plotB.base.research.progress.automation == 42, "saut hyperespace : la recherche en cours est conservée")
eq(#plotB.base.research.scientists, scientistsBefore, "saut hyperespace : les scientifiques restent")

-- 12. Rapports de bugs et suggestions ---------------------------------------------------------------
section("Rapports de bugs")
local Reports = load("shared/Reports")
local ReportService = load("server/Services/ReportService")
local storeFails = false
local stored: { any } = {}
ReportService.store = {
	add = function(report)
		if storeFails then
			return false
		end
		table.insert(stored, report)
		return true
	end,
	list = function()
		local newest = {}
		for index = #stored, 1, -1 do
			table.insert(newest, stored[index])
		end
		return newest
	end,
	remove = function(id)
		for index = #stored, 1, -1 do
			if stored[index].id == id then
				table.remove(stored, index)
			end
		end
		return true
	end,
}
ReportService.init({ PlotService = FakePlotService, notify = notify })
check(alice:GetAttribute("IsAdmin") == true, "le créateur du jeu peut lire les rapports")
check(bob:GetAttribute("IsAdmin") == false and not ReportService.isAdmin(bob), "un joueur ordinaire ne peut pas les lire")
local submit = remotes.SubmitReport.fire
local adminRemote = remotes.ReportAdmin.fire
notifications = {}
clock += 3
submit(bob, "bug", "  Le tapis   roulant\r\nse bloque près de la raffinerie  ", "mobile")
eq(#stored, 1, "rapport enregistré")
local report = stored[1]
check(report ~= nil and report.text == "Le tapis roulant\nse bloque près de la raffinerie", "texte nettoyé (espaces, sauts de ligne)")
check(report ~= nil and report.kind == "bug" and report.userId == bob.UserId and report.name == "Bob", "type et auteur joints")
check(report ~= nil and report.plotId == plotB.id and report.device == "mobile" and report.placeVersion == 42, "contexte joint (base, appareil, version)")
check(report ~= nil and report.filtered ~= nil, "texte filtré par Roblox pour l'affichage en jeu")
check(heard(bob, "merci"), "Bob est remercié")
check((bob:GetAttribute("ReportReadyAt") or 0) > clock, "délai avant le prochain envoi")
clock += 3
submit(bob, "idea", "Une deuxième idée tout de suite", "pc")
eq(#stored, 1, "pas deux envois de suite")
bob:SetAttribute("ReportReadyAt", 0)
clock += 3
submit(bob, "idea", "court", "pc")
eq(#stored, 1, "message trop court refusé")
check(heard(bob, "Un peu court"), "Bob apprend que son message est trop court")
clock += 3
submit(bob, "spam", "Un type de message inconnu", "pc")
submit(bob, "idea", { "pas du texte" }, "pc")
submit(bob, "idea", string.rep("x", 9000), "pc")
eq(#stored, 1, "type ou texte invalide ignoré")
clock += 3
submit(bob, "idea", string.rep("é", Reports.maxLength + 50) .. " fin", "grille-pain")
eq(#stored, 2, "message long accepté")
check(Reports.length(stored[2].text) == Reports.maxLength, "message long coupé à " .. Reports.maxLength .. " caractères")
check(stored[2].device == "pc", "appareil inconnu remplacé par « pc »")
-- limite par partie
for _ = 1, Reports.perSession + 2 do
	bob:SetAttribute("ReportReadyAt", 0)
	clock += 3
	submit(bob, "bug", "Encore un rapport pour tester la limite", "pc")
end
eq(#stored, Reports.perSession, "au plus " .. Reports.perSession .. " rapports par partie")
-- échec d'enregistrement : le joueur peut réessayer
storeFails = true
carl:SetAttribute("ReportReadyAt", 0)
clock += 3
notifications = {}
submit(carl, "bug", "Bug vu par un joueur sans base", "pc")
check(heard(carl, "réessaie"), "échec d'envoi signalé")
check((carl:GetAttribute("ReportReadyAt") or 0) <= clock, "après un échec, pas de délai d'attente")
storeFails = false
clock += 3
submit(carl, "bug", "Bug vu par un joueur sans base", "pc")
eq(stored[#stored].plotId, nil, "joueur sans base : pas de base jointe")
-- lecture et suppression (administrateur seulement)
local listSent = nil
local function lastList()
	for i = #sent, 1, -1 do
		if sent[i].remote == "ReportList" then
			return sent[i]
		end
	end
	return nil
end
clock += 3
adminRemote(bob, "list")
check(lastList() == nil, "Bob ne reçoit pas les rapports")
adminRemote(alice, "list")
listSent = lastList()
check(listSent ~= nil and listSent.args[1] == alice, "Alice reçoit la liste")
check(listSent ~= nil and listSent.args[3] == #stored and listSent.args[2][1].name == "Carl", "liste du plus récent au plus ancien")
check(listSent ~= nil and listSent.args[2][1].text ~= nil, "texte filtré envoyé")
stored[1].filtered = "un mot grossier ########"
local victim = stored[1].id
clock += 3
adminRemote(bob, "delete", victim)
eq(stored[1].id, victim, "Bob ne peut pas supprimer")
clock += 3
adminRemote(alice, "delete", victim)
check(stored[1].id ~= victim, "Alice supprime un rapport traité")
check(Reports.sanitize("Bonjour\0 \27[31m le monde") == "Bonjour [31m le monde", "caractères de contrôle retirés")

-- Armures et jet pack ----------------------------------------------------------------------------------------
section("Armures et jet pack")
local Gear = load("shared/Gear")
local GearService = load("server/Services/GearService")
GearService.init()
local doneB = plotB.base.research.done
for _, id in { "alloys", "titanium", "exoskeleton", "quantumarmor", "propulsion" } do
	doneB[id] = nil
end
local function freshBob()
	bob.Character = makeCharacter(local2world(plotA, 0, -100))
	alice.Character = makeCharacter(local2world(plotA, 0, -110))
	WeaponService.syncPlayer(bob)
	return bob.Character.humanoid
end
local hum = freshBob()
eq(bob:GetAttribute("ArmorId"), "", "sans recherche : pas d'armure")
eq(bob:GetAttribute("Jetpack"), false, "sans recherche : pas de jet pack")
eq(hum.MaxHealth, 100, "100 PV sans armure")
CombatService.damage(bob, 20, { player = alice, label = "test" })
eq(hum.Health, 80, "dégâts entiers sans armure")

doneB.alloys = true
hum = freshBob()
eq(bob:GetAttribute("ArmorId"), "suit", "Alliages : combinaison renforcée")
CombatService.damage(bob, 20, { player = alice, label = "test" })
eq(hum.Health, 82, "la combinaison retire 10 % des dégâts")

doneB.titanium = true
hum = freshBob()
eq(bob:GetAttribute("ArmorId"), "titanium", "la meilleure armure est portée")
eq(hum.MaxHealth, 115, "titane : +15 PV")
eq(hum.Health, 115, "le joueur reçoit les PV en plus")
CombatService.damage(bob, 20, { player = alice, label = "test" })
eq(hum.Health, 98, "le titane retire 15 % des dégâts")

-- débloquée en pleine partie : la proportion de vie est gardée
doneB.titanium = nil
hum = freshBob()
hum.Health = 50
doneB.titanium = true
WeaponService.syncPlayer(bob)
eq(hum.MaxHealth, 115, "PV max mis à jour en cours de partie")
eq(hum.Health, 57.5, "proportion de vie gardée")

-- l'armure de Bob ne protège pas les autres, et Carl (sans base) n'a rien
WeaponService.syncPlayer(carl)
eq(carl:GetAttribute("ArmorId"), "", "pas d'armure sans base")
eq(Gear.reduce(20, nil), 20, "sans armure : aucun effet")

-- jet pack
doneB.propulsion = true
freshBob()
eq(bob:GetAttribute("Jetpack"), true, "Propulsion ionique : jet pack")
local flame = { Enabled = false }
function flame:IsA(className)
	return className == "ParticleEmitter"
end
local characterFind = bob.Character.FindFirstChild
local packDestroyed = false
local pack = {
	GetDescendants = function()
		return { flame }
	end,
	Destroy = function()
		packDestroyed = true
		bob.Character.FindFirstChild = characterFind
	end,
}
bob.Character.FindFirstChild = function(self, name)
	if name == "Jetpack" then
		return pack
	end
	return characterFind(self, name)
end
clock += 1
remotes.JetpackThrust.fire(bob, true)
check(flame.Enabled, "les flammes s'allument")
clock += 1
remotes.JetpackThrust.fire(bob, false)
check(not flame.Enabled, "les flammes s'éteignent")
clock += 1
remotes.JetpackThrust.fire(bob, "oui")
check(not flame.Enabled, "valeur invalide ignorée")
clock += 1
remotes.JetpackThrust.fire(bob, true)
bob:SetAttribute("Loot", 500)
check(not flame.Enabled, "ramasser un butin coupe les réacteurs")
clock += 1
remotes.JetpackThrust.fire(bob, true)
check(not flame.Enabled, "pas de vol avec un butin")
bob:SetAttribute("Loot", 0)
bob:SetAttribute("LootResearch", 40)
clock += 1
remotes.JetpackThrust.fire(bob, true)
check(not flame.Enabled, "pas de vol avec de la science volée")
bob:SetAttribute("LootResearch", 0)
doneB.propulsion = nil
WeaponService.syncPlayer(bob)
eq(bob:GetAttribute("Jetpack"), false, "jet pack retiré sans l'avancée")
check(packDestroyed, "le modèle du jet pack est retiré")
clock += 1
remotes.JetpackThrust.fire(bob, true)
check(not flame.Enabled, "pas de flammes sans jet pack")
for _, id in { "alloys", "titanium" } do
	doneB[id] = nil
end
WeaponService.syncPlayer(bob)

-- Récompenses de fidélité ------------------------------------------------------------------------------------
section("Récompenses")
local Rewards = load("shared/Rewards")
local RewardService = load("server/Services/RewardService")
local pushed, queued = {}, {}
RewardService.store = {
	push = function(inviterId, friendId)
		table.insert(pushed, { inviterId, friendId })
	end,
	drain = function(inviterId)
		local list = queued[inviterId] or {}
		queued[inviterId] = nil
		return list
	end,
}
RewardService.init({ BaseService = BaseService, PlotService = FakePlotService, ResearchService = ResearchService, notify = notify })
for _, player in { alice, bob, carl } do
	RewardService.setupPlayer(player, player.profile)
end
eq(alice:GetAttribute("DailyStreak"), 0, "série de connexion à 0")
check(string.find(lastNotification(alice), "Cadeau du jour", 1, true) ~= nil, "la récompense du jour est annoncée")
local before = plotA.base.credits
clock += 1
remotes.ClaimReward.fire(alice, "daily")
eq(plotA.base.credits - before, Rewards.creditAmount(Rewards.Daily[1], plotA.incomePerSec), "jour 1 : minutes de revenus")
eq(alice:GetAttribute("DailyStreak"), 1, "série à 1")
before = plotA.base.credits
clock += 1
remotes.ClaimReward.fire(alice, "daily")
eq(plotA.base.credits, before, "une seule récompense par jour")
check(string.find(lastNotification(alice), "Déjà", 1, true) ~= nil, "message : déjà récupérée")
clock += 1
remotes.ClaimReward.fire(carl, "daily")
check(string.find(lastNotification(carl), "base", 1, true) ~= nil, "sans base : il faut une base")
eq(carl.profile.Data.daily.lastDay, -1, "sans base : la récompense n'est pas perdue")
-- le lendemain : paquet offert
alice.profile.Data.daily.lastDay -= 1
local recruited = alice.profile.Data.stats.scientists or 0
clock += 1
remotes.ClaimReward.fire(alice, "daily")
eq(alice.profile.Data.stats.scientists, recruited + 1, "jour 2 : un scientifique offert")
eq(alice:GetAttribute("DailyStreak"), 2, "série à 2")
-- temps de jeu
clock += 1
remotes.ClaimReward.fire(alice, "playtime")
eq(alice:GetAttribute("PlaytimeClaimed"), 0, "cadeau pas encore prêt")
RewardService.tick(Rewards.Playtime[1].at * 60)
before = plotA.base.credits
clock += 1
remotes.ClaimReward.fire(alice, "playtime")
check(plotA.base.credits > before, "cadeau de temps de jeu reçu")
eq(alice:GetAttribute("PlaytimeClaimed"), 1, "un cadeau réclamé")
clock += 1
remotes.ClaimReward.fire(alice, "playtime")
eq(alice:GetAttribute("PlaytimeClaimed"), 1, "il faut attendre le cadeau suivant")
clock += 1
remotes.ClaimReward.fire(alice, "tout")
eq(alice:GetAttribute("PlaytimeClaimed"), 1, "demande invalide ignorée")

-- parrainage : Dan rejoint grâce à Alice
local dan = makePlayer("Dan", 4)
function dan:GetJoinData()
	return { ReferredByPlayerId = 1 }
end
local aliceRecruits = alice.profile.Data.stats.scientists
before = plotA.base.credits
RewardService.setupPlayer(dan, dan.profile)
check(dan.profile.Data.referrals.welcomed, "Dan reçoit un cadeau de bienvenue")
eq(#dan.profile.Data.pendingRewards, 1, "cadeau en attente tant que Dan n'a pas de base")
eq(alice.profile.Data.referrals.count, 1, "Alice a invité un ami")
check(plotA.base.credits > before and alice.profile.Data.stats.scientists == aliceRecruits + 1, "Alice récompensée (crédits + paquet)")
eq(alice:GetAttribute("ReferralCount"), 1, "nombre d'amis répliqué")
RewardService.setupPlayer(dan, dan.profile) -- Dan revient plus tard
eq(alice.profile.Data.referrals.count, 1, "le même ami ne compte qu'une fois")
eq(#dan.profile.Data.pendingRewards, 1, "pas de deuxième bienvenue")
local plotC = plots[3]
join(dan, plotC, {})
local danBefore = plotC.base.credits
RewardService.tick(1)
eq(#dan.profile.Data.pendingRewards, 0, "cadeau reçu dès que Dan a une base")
check(plotC.base.credits > danBefore, "crédits de bienvenue")
-- parrain sur un autre serveur
local erin = makePlayer("Erin", 5)
function erin:GetJoinData()
	return { ReferredByPlayerId = 99 }
end
RewardService.setupPlayer(erin, erin.profile)
check(#pushed == 1 and pushed[1][1] == 99 and pushed[1][2] == 5, "parrain absent : invitation notée pour plus tard")
local selfie = makePlayer("Gus", 7)
function selfie:GetJoinData()
	return { ReferredByPlayerId = 7 }
end
RewardService.setupPlayer(selfie, selfie.profile)
check(not selfie.profile.Data.referrals.welcomed and #pushed == 1, "on ne peut pas se parrainer soi-même")
queued[98] = { 40, 41, 41 }
local frank = makePlayer("Frank", 98)
join(frank, plots[4], {})
RewardService.setupPlayer(frank, frank.profile)
eq(frank.profile.Data.referrals.count, 2, "invitations notées récompensées à la connexion (sans doublon)")
-- paliers
for id = 200, 203 do
	RewardService.creditInviter(alice, id, "Ami")
end
eq(alice.profile.Data.referrals.count, 5, "5 amis invités")
eq(alice.profile.Data.referrals.title, "ambassador", "palier de 5 amis : titre Ambassadeur")
eq((RewardService.titleOf(alice)), Rewards.Titles.ambassador.text, "titre d'Ambassadeur")
eq((RewardService.titleOf(bob)), nil, "pas de titre sans palier")
-- jouer entre amis
function alice:IsFriendsWithAsync(id)
	return id == 2
end
function bob:IsFriendsWithAsync(id)
	return id == 1
end
local multBefore = plotA.multiplier
RewardService.refreshFriends()
eq(plotA.friends, 1, "un ami (Bob) sur le serveur")
check(math.abs(plotA.multiplier - multBefore * Rewards.friendMultiplier(1)) < 1e-6, "+10 % de revenus entre amis")
check(string.find(lastNotification(alice), "Amis", 1, true) ~= nil, "bonus entre amis annoncé")
eq(plotC.friends or 0, 0, "Dan n'a pas d'ami sur le serveur")

-- Événements de l'Arène -----------------------------------------------------------------------------------
section("Événements de l'Arène")
local Events = load("shared/Events")
local Config = load("shared/Config")
local TitleService = load("server/Services/TitleService")
local EventService = load("server/Services/EventService")
FakePlotService.teleportToHub = function(player)
	player.Character:PivotTo(CFrame.new(0, 5, -210))
end
TitleService.init()
EventService.init({
	BaseService = BaseService,
	PlotService = FakePlotService,
	ArenaService = ArenaService,
	RaidService = RaidService,
	PlayerService = FakePlayerService,
	TravelService = TravelService,
	TitleService = TitleService,
	notify = notify,
	arena = WorldBuilder.arena,
})
TitleService.addProvider(RewardService.titleOf)
local arenaModel = WorldBuilder.arena.model
local function flatDistance(position: Vector3): number
	return Vector3.new(position.X, 0, position.Z).Magnitude
end
eq(arenaModel:GetAttribute("EventPhase"), "idle", "aucun événement au départ")
local nextAt = arenaModel:GetAttribute("EventNextAt")
check(nextAt % Events.interval == 0 and nextAt > clock + Events.warning, "prochain événement calé sur l'horloge")
local function freshCharacters()
	for _, player in { alice, bob, carl, dan, erin, frank, selfie } do
		player.Character = makeCharacter(Vector3.new(0, 3, 0))
		CombatService.hookCharacter(player)
		player.Character.shield = nil
		remotes.Activity.fire(player) -- le joueur touche au jeu (signe de vie du client)
	end
end
freshCharacters()
-- pas assez d'équipes : annulé
local minTeams = Events.minTeams
Events.minTeams = 10
check(EventService.announce("melee", 2), "annonce")
advance(2.5)
eq(EventService.phase(), "idle", "pas assez d'équipes : événement annulé")
check(string.find(lastNotification(alice), "annulé", 1, true) ~= nil, "annulation annoncée")
Events.minTeams = minTeams
-- le créateur lance une Mêlée
alice:SetAttribute("IsAdmin", true)
clock += 3
remotes.EventAdmin.fire(bob, "start")
eq(EventService.phase(), "idle", "seul le créateur peut lancer un événement")
remotes.EventAdmin.fire(alice, "start", "melee")
eq(arenaModel:GetAttribute("EventPhase"), "announce", "le créateur lance un événement")
eq(arenaModel:GetAttribute("EventId"), "melee", "événement choisi")
check(not EventService.announce("zone", 5), "pas deux événements à la fois")
advance(11)
eq(EventService.phase(), "running", "l'événement commence")
check(EventService.isParticipant(alice) and EventService.isParticipant(bob) and EventService.isParticipant(dan), "les joueurs avec une base participent")
check(not EventService.isParticipant(carl), "Carl (sans base) ne participe pas")
local aliceSpot = flatDistance(alice.Character.root.Position)
check(aliceSpot < Config.Arena.radius and aliceSpot > Config.Arena.captureRadius, "Alice est téléportée dans l'Arène")
check(flatDistance(carl.Character.root.Position) > Config.Arena.radius + 6, "Carl sort de l'Arène avant la fermeture")
check(arenaModel.Parent:FindFirstChild("EventDome") ~= nil, "le dôme ferme l'Arène")
check(ArenaService.paused, "le drapeau de l'Arène est figé")
eq(arenaModel:GetAttribute("Prize"), "hidden", "drapeau et sapin cachés pendant le mini-jeu")
check(WorldBuilder.arena.flagParts[2].Transparency == 1 and WorldBuilder.arena.flagParts[1].Transparency == 1, "il ne reste que l'Arène")
check(not WorldBuilder.arena.flagGui.Enabled, "plus d'étiquette au centre")
local raidAmount, raidReason = RaidService.raidCheck(bob, plotA)
check(raidAmount == 0 and raidReason ~= nil and string.find(raidReason, "événement", 1, true) ~= nil, "pas de pillage pendant l'événement")
local canTravel, travelReason = TravelService.check(alice, "base")
check(not canTravel and travelReason ~= nil and string.find(travelReason, "Arène", 1, true) ~= nil, "pas de téléportation pendant l'événement")
alice.Character:PivotTo(CFrame.new(0, 3, 300))
advance(0.5)
check(flatDistance(alice.Character.root.Position) < Config.Arena.radius, "un participant sorti est ramené dans l'Arène")
-- une élimination = un point
bob.Character.shield = nil
alice.Character.shield = nil
CombatService.damage(bob, 500, { player = alice, label = "test" })
eq(EventService.scoreOf(plotA), 1, "Mêlée : élimination = 1 point")
eq(arenaModel:GetAttribute("EventScores"), Events.encodeScores({ [plotA.id] = 1, [plotB.id] = 0, [plotC.id] = 0, [4] = 0 }), "scores répliqués")
local respawn = FakePlayerService.spawnOverride(bob)
check(respawn ~= nil and flatDistance(respawn.Position) < Config.Arena.radius, "un participant éliminé réapparaît dans l'Arène")
eq(FakePlayerService.spawnOverride(carl), nil, "les autres réapparaissent normalement")
-- fin et récompenses
local creditsA, creditsB = plotA.base.credits, plotB.base.credits
advance(Events.duration)
eq(EventService.phase(), "results", "fin de l'événement")
check(EventService.isChampion(alice) and not EventService.isChampion(bob), "Alice est championne")
check(plotA.champion == true and plotB.champion ~= true, "sa base a le bonus des champions")
check(plotA.base.credits - creditsA >= Events.winnerMinimum, "récompense des gagnants")
check(plotB.base.credits - creditsB >= Events.participationMinimum, "récompense de participation")
eq(arenaModel:GetAttribute("ChampionEventId"), "melee", "champions répliqués")
eq(alice.profile.Data.stats.eventWins, 1, "victoire comptée")
TitleService.refreshAll()
eq(alice:GetAttribute("Title"), Events.ById.melee.title, "titre de champion (prioritaire sur Ambassadeur)")
eq(bob:GetAttribute("Title") or "", "", "pas de titre pour Bob")
plotA.champion = false
BaseService.refreshStats(plotA)
local normal = plotA.multiplier
EventService.refreshChampions()
check(math.abs(plotA.multiplier - normal * Events.championBonus) < 1e-6, "+25 % de revenus pour les champions")
advance(Events.resultsTime + 0.5)
eq(EventService.phase(), "idle", "retour au calme")
eq(arenaModel.Parent:FindFirstChild("EventDome"), nil, "le dôme disparaît")
check(not ArenaService.paused, "le drapeau de l'Arène redevient prenable")
advance(0.25)
eq(arenaModel:GetAttribute("Prize"), "flag", "le drapeau revient après le mini-jeu")
check(WorldBuilder.arena.flagParts[2].CanCollide == true, "le mât redevient solide")
check((alice.Character.root.Position - plotA.slot.spawnCFrame.Position).Magnitude < 1, "chacun rentre dans sa base")
check(arenaModel:GetAttribute("EventNextAt") > clock, "prochain événement programmé")
-- Drapeau d'or : Bob le prend, le garde, le perd
freshCharacters()
check(EventService.announce("goldflag", 1), "annonce du Drapeau d'or")
advance(1.5)
eq(EventService.current().id, "goldflag", "Drapeau d'or en cours")
local flagPosition = EventService.debugState().flagPosition
bob.Character:PivotTo(CFrame.new(flagPosition + Vector3.new(1, 3, 0)))
advance(0.5)
eq(EventService.debugState().flagCarrier, bob, "Bob attrape le drapeau d'or")
advance(5)
check(EventService.scoreOf(plotB) >= 4, "chaque seconde portée rapporte un point")
bob.Character.shield = nil
CombatService.damage(bob, 500, { player = alice, label = "test" })
advance(0.25)
eq(EventService.debugState().flagCarrier, nil, "le porteur éliminé lâche le drapeau")
eq(EventService.scoreOf(plotA), 0, "pas de point par élimination dans cet événement")
advance(Events.duration)
check(EventService.isChampion(bob) and not EventService.isChampion(alice), "les champions changent à chaque événement")
TitleService.refreshAll()
eq(alice:GetAttribute("Title"), Rewards.Titles.ambassador.text, "Alice retrouve son titre d'Ambassadeur")
eq(bob:GetAttribute("Title"), Events.ById.goldflag.title, "Bob porte le titre du Drapeau d'or")
check(plotB.champion == true and plotA.champion ~= true, "le bonus passe à la base de Bob")
advance(Events.resultsTime + 0.5)
-- Pluie de cristaux et zone mouvante
freshCharacters()
check(EventService.announce("crystals", 1), "annonce de la Pluie de cristaux")
advance(1.5)
advance(3)
check(EventService.debugState().crystals > 0, "des cristaux tombent")
advance(Events.duration + Events.resultsTime + 1)
for _, player in { alice, bob, dan, frank } do
	remotes.Activity.fire(player) -- toujours devant l'écran
end
check(EventService.announce("zone", 1), "annonce de la Zone mouvante")
advance(1.5)
local zoneCenter = EventService.debugState().zoneCenter
dan.Character:PivotTo(CFrame.new(zoneCenter + Vector3.new(0, 3, 0)))
advance(3)
check(EventService.scoreOf(plotC) >= 2, "seul dans la zone : des points")
local zoneScore = EventService.scoreOf(plotC)
frank.Character:PivotTo(CFrame.new(EventService.debugState().zoneCenter + Vector3.new(1, 3, 0)))
dan.Character:PivotTo(CFrame.new(EventService.debugState().zoneCenter + Vector3.new(0, 3, 0)))
advance(2)
check(EventService.scoreOf(plotC) - zoneScore < 0.5, "zone disputée : personne ne marque")
advance(Events.duration + Events.resultsTime + 1)
eq(EventService.phase(), "idle", "cycle complet")

-- Livraison du Père Noël (saison de Noël) ------------------------------------------------------------------
section("Livraison du Père Noël")
check(not Events.isAvailable(Events.ById.delivery, nil), "hors saison : pas de Livraison du Père Noël")
check(Events.isAvailable(Events.ById.delivery, "noel2026"), "pendant la saison : Livraison possible")
freshCharacters()
check(EventService.announce("delivery", 1), "annonce de la Livraison du Père Noël")
advance(1.5)
eq(EventService.current().id, "delivery", "Livraison en cours")
local chimneyA = EventService.debugState().chimneys[plotA]
local chimneyB = EventService.debugState().chimneys[plotB]
check(chimneyA ~= nil and chimneyB ~= nil, "une cheminée par équipe")
check(chimneyA and flatDistance(chimneyA) < Config.Arena.radius and flatDistance(chimneyA) > Config.Arena.radius - 12, "cheminée au bord de l'Arène")
check(chimneyA and (chimneyA - plotA.slot.origin.Position).Magnitude < (chimneyA - plotB.slot.origin.Position).Magnitude, "cheminée du côté de sa base")
advance(3)
local giftsOnGround = EventService.debugState().gifts
check(#giftsOnGround > 0, "le traîneau lâche des cadeaux")
-- Alice ramasse un cadeau...
alice.Character:PivotTo(CFrame.new(giftsOnGround[1] + Vector3.new(0, 2, 0)))
advance(0.3)
local carried = EventService.debugState().carriers[alice]
check(carried ~= nil and carried >= 1, "Alice porte un cadeau")
eq(alice:GetAttribute("CarryingGift"), carried, "attribut CarryingGift")
-- ... et ne peut pas en porter un deuxième
local secondGift = EventService.debugState().gifts[1]
local giftCount = #EventService.debugState().gifts
if secondGift then
	alice.Character:PivotTo(CFrame.new(secondGift + Vector3.new(0, 2, 0)))
	advance(0.25)
	check(#EventService.debugState().gifts >= giftCount, "un seul cadeau à la fois")
end
-- livraison dans la mauvaise cheminée : rien
alice.Character:PivotTo(CFrame.new((chimneyB :: Vector3) + Vector3.new(0, 3, 0)))
advance(0.3)
eq(EventService.scoreOf(plotA), 0, "la cheminée d'une autre équipe ne compte pas")
-- livraison dans sa cheminée
local giftsBefore = alice.profile.Data.stats.gifts or 0
alice.Character:PivotTo(CFrame.new((chimneyA :: Vector3) + Vector3.new(1, 3, 0)))
advance(0.3)
eq(EventService.scoreOf(plotA), carried, "cadeau livré : ses points pour l'équipe")
eq(EventService.debugState().carriers[alice], nil, "plus de cadeau porté après la livraison")
eq(alice:GetAttribute("CarryingGift"), 0, "attribut remis à zéro")
eq((alice.profile.Data.stats.gifts or 0) - giftsBefore, carried, "statistique des cadeaux livrés")
-- Bob ramasse un cadeau, Alice l'élimine : le cadeau tombe et Alice le vole
advance(2)
local target = EventService.debugState().gifts[1]
bob.Character:PivotTo(CFrame.new(target + Vector3.new(0, 2, 0)))
advance(0.3)
local bobGift = EventService.debugState().carriers[bob]
check(bobGift ~= nil, "Bob porte un cadeau")
local groundBefore = #EventService.debugState().gifts
local bobPosition = (CombatService.rootOf(bob) :: any).Position
bob.Character.shield = nil
CombatService.damage(bob, 500, { player = alice, label = "test" })
advance(0.25)
eq(EventService.debugState().carriers[bob], nil, "le porteur éliminé lâche son cadeau")
check(#EventService.debugState().gifts >= groundBefore, "le cadeau lâché est au sol")
local dropped = nil
for _, position in EventService.debugState().gifts do
	if flatDistance(position - bobPosition) < 8 then
		dropped = position
	end
end
check(dropped ~= nil, "le cadeau tombe là où le porteur est éliminé")
if dropped then
	alice.Character:PivotTo(CFrame.new(dropped + Vector3.new(0, 2, 0)))
	advance(0.25)
	eq(EventService.debugState().carriers[alice], nil, "un cadeau lâché ne se ramasse pas tout de suite")
	advance(Events.Delivery.dropDelay + 0.3)
	check(EventService.debugState().carriers[alice] ~= nil, "Alice vole le cadeau de Bob")
end
advance(Events.duration)
eq(EventService.debugState().carriers[alice], nil, "fin de l'événement : plus aucun cadeau porté")
eq(alice:GetAttribute("CarryingGift"), 0, "fin de l'événement : attribut remis à zéro")
check(EventService.isChampion(alice), "l'équipe qui a livré le plus de cadeaux gagne")
advance(Events.resultsTime + 0.5)
eq(EventService.phase(), "idle", "retour au calme après la Livraison")

-- Équité des mini-jeux ------------------------------------------------------------------------------------
section("Mini-jeux : équité")
local function activate(list)
	for _, player in list do
		remotes.Activity.fire(player)
	end
end
local function countKeys(map): number
	local n = 0
	for _ in map do
		n += 1
	end
	return n
end
-- Erin rejoint Alice : un duo face à des joueurs seuls
join(erin, plotA, starter)
plotA.slot.model:SetAttribute("TeamName", "Alice")
local everyone = { alice, bob, dan, frank, erin }
freshCharacters()
-- Bob élimine Alice avant le mini-jeu : Alice peut se venger
alice.Character.shield = nil
CombatService.damage(alice, 500, { player = bob, label = "test" })
eq(CombatService.revengeTarget(alice), bob, "Vengeance possible avant le mini-jeu")
freshCharacters()
-- la base d'Alice a une armure et le jet pack ; Alice a les bottes lunaires
local doneA = plotA.base.research.done
local hadTitanium, hadPropulsion = doneA.titanium, doneA.propulsion
doneA.titanium = true
doneA.propulsion = true
alice:SetAttribute("Pass_MoonBoots", true)
WeaponService.syncPlayer(alice)
eq(alice:GetAttribute("ArmorId"), "titanium", "hors mini-jeu : l'armure de la base")
eq(alice:GetAttribute("Jetpack"), true, "hors mini-jeu : le jet pack de la base")
activate(everyone)
check(EventService.announce("melee", 1), "annonce d'une Mêlée")
eq(arenaModel:GetAttribute("EventSolo"), 0, "plusieurs équipes : pas de défi solo")
advance(1.5)
eq(EventService.phase(), "running", "la Mêlée commence")
check(EventService.debugState().hasDuo, "un duo affronte des joueurs seuls")
local kitAlice = CombatService.loadoutOf(alice)
check(kitAlice ~= nil and kitAlice.weapons.baton and kitAlice.weapons.pistol and not kitAlice.armor and not kitAlice.jetpack, "équipement d'Arène : matraque et pistolet, sans armure ni jet pack")
eq(CombatService.loadoutOf(carl), nil, "Carl (hors mini-jeu) garde son équipement")
eq(alice:GetAttribute("ArmorId"), "", "pas d'armure dans l'Arène")
eq(alice:GetAttribute("Jetpack"), false, "pas de jet pack dans l'Arène")
local tools = {}
for _, tool in alice.backpack:GetChildren() do
	tools[tool:GetAttribute("WeaponId")] = true
end
check(tools.baton and tools.pistol and countKeys(tools) == 2, "les mêmes armes pour tous")
check(FakePlayerService.equalMovement(alice), "bottes lunaires sans effet dans l'Arène")
alice.Character.shield = nil
CombatService.damage(alice, 20, { player = bob, label = "test" })
eq(alice.Character.humanoid.Health, 80, "dégâts entiers : l'armure ne compte pas")
-- Vengeance en pause
eq(alice:GetAttribute("RevengePaused"), true, "Vengeance en pause pendant le mini-jeu")
eq(CombatService.revengeTarget(alice), nil, "pas de Vengeance pendant le mini-jeu")
-- seul face à un duo : ×1,5
erin.Character.shield = nil
CombatService.damage(erin, 500, { player = bob, label = "test" })
eq(EventService.scoreOf(plotB), Events.soloMultiplier, "Bob (seul) élimine Erin (duo) : 1,5 point")
eq(CombatService.revengeTarget(erin), nil, "une élimination de mini-jeu n'ouvre pas de Vengeance")
bob.Character.shield = nil
CombatService.damage(bob, 500, { player = alice, label = "test" })
eq(EventService.scoreOf(plotA), 1, "le duo marque normalement")
-- dernières secondes : points doublés
advance(Events.duration - Events.rushTime + 1)
eq(arenaModel:GetAttribute("EventRush"), true, "dernières secondes : points doublés")
bob.Character = makeCharacter(Vector3.new(0, 3, 0))
CombatService.hookCharacter(bob)
bob.Character.shield = nil
dan.Character.shield = nil
local beforeRush = EventService.scoreOf(plotB)
CombatService.damage(dan, 500, { player = bob, label = "test" })
eq(EventService.scoreOf(plotB) - beforeRush, Events.soloMultiplier * Events.rushMultiplier, "seul et fin de partie : 3 points")
advance(Events.rushTime)
eq(EventService.phase(), "results", "fin de la Mêlée")
check(EventService.isChampion(bob) and not EventService.isChampion(alice), "Bob gagne")
eq(arenaModel:GetAttribute("EventResult"), "Bob gagne", "résultat affiché")
eq(arenaModel:GetAttribute("EventMVP"), "Bob", "meilleur joueur")
eq(arenaModel:GetAttribute("EventMVPScore"), math.floor(Events.soloMultiplier + Events.soloMultiplier * Events.rushMultiplier), "points du meilleur joueur")
advance(Events.resultsTime + 0.5)
eq(EventService.phase(), "idle", "retour au calme")
eq(alice:GetAttribute("RevengePaused"), nil, "Vengeance relancée après le mini-jeu")
eq(CombatService.revengeTarget(alice), bob, "Alice peut toujours se venger de Bob")
check(alice:GetAttribute("RevengeUntil") > clock + 100, "le délai de Vengeance n'a pas coulé pendant le mini-jeu")
eq(alice:GetAttribute("ArmorId"), "titanium", "Alice retrouve son armure")
eq(alice:GetAttribute("Jetpack"), true, "et son jet pack")
check(not FakePlayerService.equalMovement(alice), "bottes lunaires de retour")
doneA.titanium = hadTitanium
doneA.propulsion = hadPropulsion
alice:SetAttribute("Pass_MoonBoots", nil)

section("Mini-jeux : absents et retours")
local idleLimit = Events.idleLimit
Events.idleLimit = 3
freshCharacters()
advance(4.5)
activate({ alice, bob })
check(EventService.isActive(alice) and not EventService.isActive(dan) and not EventService.isActive(erin), "Dan et Erin sont absents")
check(EventService.announce("crystals", 1), "annonce de la Pluie de cristaux")
advance(1.5)
check(EventService.isParticipant(alice) and EventService.isParticipant(bob), "les joueurs actifs participent")
check(not EventService.isParticipant(dan) and not EventService.isParticipant(erin), "les absents restent dans leur base")
eq(Events.decodeScores(arenaModel:GetAttribute("EventScores"))[plotC.id], nil, "l'équipe absente ne joue pas")
check(not EventService.debugState().hasDuo, "Erin absente : Alice joue seule")
remotes.Activity.fire(dan)
advance(0.5)
check(EventService.isParticipant(dan), "Dan revient : il rejoint le mini-jeu")
check(flatDistance(dan.Character.root.Position) < Config.Arena.radius, "Dan est téléporté dans l'Arène")
eq(dan:GetAttribute("RevengePaused"), true, "Dan reçoit les règles du mini-jeu")
check(Events.decodeScores(arenaModel:GetAttribute("EventScores"))[plotC.id] ~= nil, "l'équipe de Dan entre au classement")
advance(Events.duration + Events.resultsTime + 1)
eq(EventService.phase(), "idle", "fin de la Pluie de cristaux")

section("Mini-jeux : défi solo")
freshCharacters()
advance(4.5)
activate({ alice })
check(EventService.announce("rings", 1), "annonce de la Course au jet pack")
eq(arenaModel:GetAttribute("EventSolo"), Events.ById.rings.soloTarget, "une seule équipe : défi solo annoncé")
advance(1.5)
eq(EventService.debugState().soloTarget, Events.ById.rings.soloTarget, "défi solo en cours")
check(EventService.isParticipant(alice) and not EventService.isParticipant(bob), "seule l'équipe d'Alice joue")
local kitRings = CombatService.loadoutOf(alice)
check(kitRings ~= nil and kitRings.jetpack and next(kitRings.weapons) == nil, "jet pack pour tous, pas d'arme")
eq(alice:GetAttribute("Jetpack"), true, "Alice a un jet pack pour la course")
eq(alice:GetAttribute("JetpackCeiling"), Events.Rings.ceiling, "plafond du jet pack relevé")
local ringCenters = EventService.debugState().rings
eq(#ringCenters, Events.Rings.maxActive, "des anneaux sous le dôme")
local ringsOk = true
for _, center in ringCenters do
	if center.Y < Events.Rings.minHeight or center.Y > Events.Rings.maxHeight or flatDistance(center) > Config.Arena.radius - Events.Rings.radius then
		ringsOk = false
	end
end
check(ringsOk, "anneaux en hauteur, dans l'Arène")
remotes.Activity.fire(bob)
advance(0.5)
check(not EventService.isParticipant(bob), "un défi solo reste solo")
local target = Events.ById.rings.soloTarget
local guard = 0
while EventService.scoreOf(plotA) < target and guard < 80 do
	guard += 1
	alice.Character:PivotTo(CFrame.new(EventService.debugState().rings[1]))
	advance(0.25)
end
check(EventService.scoreOf(plotA) >= target, "Alice traverse assez d'anneaux")
eq(#EventService.debugState().rings, Events.Rings.maxActive, "les anneaux réapparaissent")
advance(arenaModel:GetAttribute("EventEndsAt") - clock - 20)
eq(arenaModel:GetAttribute("EventRush"), true, "fin de course : points doublés")
local beforeRing = EventService.scoreOf(plotA)
alice.Character:PivotTo(CFrame.new(EventService.debugState().rings[1]))
advance(0.25)
local ringGain = EventService.scoreOf(plotA) - beforeRing
check(ringGain == 2 or ringGain == 2 * Events.Rings.goldValue, "anneau en fin de course : points doublés")
local creditsSolo = plotA.base.credits
local bobWasChampion = EventService.isChampion(bob)
local aliceWasChampion = EventService.isChampion(alice)
advance(25)
eq(EventService.phase(), "results", "fin du défi")
check(string.find(arenaModel:GetAttribute("EventResult"), "Défi réussi", 1, true) ~= nil, "défi réussi")
check(plotA.base.credits - creditsSolo >= Events.SoloReward.minimum, "récompense du défi solo")
eq(EventService.isChampion(bob), bobWasChampion, "un défi solo ne change pas les champions")
eq(EventService.isChampion(alice), aliceWasChampion, "pas de nouveau titre pour un défi solo")
advance(Events.resultsTime + 0.5)
eq(alice:GetAttribute("JetpackCeiling"), nil, "plafond normal après la course")
eq(alice:GetAttribute("Jetpack"), Gear.hasJetpack(plotA.base.research.done), "Alice retrouve l'équipement de sa base")
-- une seule équipe et un mini-jeu de duel : annulé
freshCharacters()
advance(4.5)
activate({ alice })
check(EventService.announce("melee", 1), "annonce d'une Mêlée")
advance(1.5)
eq(EventService.phase(), "idle", "une Mêlée ne se joue pas seul : annulée")
local soloPick = 0
for _ = 1, 10 do
	activate({ alice })
	advance(1)
end

section("Mini-jeux : Pluie de météores")
freshCharacters()
advance(4.5)
activate({ alice, erin, bob })
check(EventService.announce("meteors", 1), "annonce de la Pluie de météores")
advance(1.5)
local meteorState = EventService.debugState()
eq(meteorState.lives[bob], Events.soloLives, "seul face à un duo : une vie en plus")
eq(meteorState.lives[alice], 1, "le duo a une vie chacun")
local kitMeteors = CombatService.loadoutOf(bob)
check(kitMeteors ~= nil and next(kitMeteors.weapons) == nil, "pas d'arme à la Pluie de météores")
alice.Character.shield = {} -- Alice et Erin restent protégées pendant le test
erin.Character.shield = {}
bob.Character.shield = nil
eq(#EventService.debugState().meteors, 0, "pas de météore pendant le bouclier de départ")
advance(Events.startShield + 0.5)
local function meteorSpot(): Vector3
	local tries = 0
	while #EventService.debugState().meteors == 0 and tries < 20 do
		tries += 1
		advance(0.25)
	end
	return EventService.debugState().meteors[1]
end
local spot = meteorSpot()
check(spot ~= nil, "une zone rouge prévient de l'impact")
bob.Character:PivotTo(CFrame.new(spot + Vector3.new(0, 3, 0)))
advance(Events.Meteors.warnTime + 0.3)
eq(EventService.debugState().lives[bob], 1, "Bob touché : il lui reste une vie")
check(EventService.isParticipant(bob), "Bob reste en jeu")
check(FakePlayerService.spawnOverride(bob) ~= nil, "il réapparaît dans l'Arène")
bob.Character = makeCharacter(Vector3.new(20, 3, 20))
CombatService.hookCharacter(bob)
bob.Character.shield = nil
spot = meteorSpot()
bob.Character:PivotTo(CFrame.new(spot + Vector3.new(0, 3, 0)))
advance(Events.Meteors.warnTime + 0.3)
check(EventService.debugState().out[bob] == true or EventService.phase() == "results", "Bob touché deux fois : éliminé")
eq(EventService.phase(), "results", "il ne reste qu'une équipe : fin anticipée")
check(EventService.isChampion(alice) and EventService.isChampion(erin), "le duo gagne")
check(EventService.scoreOf(plotA) >= EventService.scoreOf(plotB) and not EventService.isChampion(bob), "le dernier debout gagne, même à la fraction de seconde")
eq(arenaModel:GetAttribute("EventMVP"), "Alice", "meilleur joueur (égalité : premier nom)")
advance(Events.resultsTime + 0.5)
eq(EventService.phase(), "idle", "fin de la Pluie de météores")
eq(bob:GetAttribute("RevengePaused"), nil, "le joueur éliminé retrouve la Vengeance à la fin")

-- remise en état pour la suite
Events.idleLimit = idleLimit
table.remove(plotA.members, table.find(plotA.members, erin) :: number)
erin.plot = nil
erin:SetAttribute("PlotId", nil)
plotA.slot.model:SetAttribute("TeamName", "Alice")
freshCharacters()
activate(everyone)

-- Passe de saison ---------------------------------------------------------------------------------------------
section("Passe de saison")
local Season = load("shared/Season")
local Monetization = load("shared/Monetization")
local SeasonService = load("server/Services/SeasonService")
local seasonTime = Season.Current.startsAt + 5 * 86400 + 3600 -- 6 décembre 2026, 1 h
SeasonService.now = function()
	return seasonTime
end
local giftQueue, giftPushed = {}, {}
SeasonService.store = {
	push = function(userId, fromName)
		table.insert(giftPushed, { userId, fromName })
		giftQueue[userId] = giftQueue[userId] or {}
		table.insert(giftQueue[userId], fromName)
	end,
	drain = function(userId)
		local list = giftQueue[userId] or {}
		giftQueue[userId] = nil
		return list
	end,
}
SeasonService.init({ BaseService = BaseService, PlotService = FakePlotService, ResearchService = ResearchService, TitleService = TitleService, ThemeService = ThemeService, notify = notify })
for _, player in { alice, bob, carl } do
	SeasonService.setupPlayer(player, player.profile)
end
advance(0.1)
eq(alice:GetAttribute("SeasonStars"), 0, "saison : 0 étoile au départ")
eq(alice:GetAttribute("SeasonPremium"), false, "pas de premium au départ")
local seasonA = alice.profile.Data.season
eq(#seasonA.daily.ids, Season.QuestsPerDay, "3 défis du jour")
eq(#seasonA.weekly.ids, Season.QuestsPerWeek, "3 défis de la semaine")
check(string.find(alice:GetAttribute("SeasonQuests"), seasonA.daily.ids[1], 1, true) ~= nil, "défis répliqués au client")
-- un défi avance avec les actions du joueur et donne ses étoiles une seule fois
local quest = Season.QuestById[seasonA.daily.ids[1]]
local stars0 = seasonA.stars
local DataService = load("server/Services/DataService")
DataService.bumpStat(alice, quest.stat, quest.target - 1)
eq(seasonA.stars, stars0, "défi pas encore terminé")
DataService.bumpStat(alice, quest.stat, 1)
check(seasonA.daily.done[quest.id] == true, "défi terminé")
check(seasonA.stars >= stars0 + quest.stars, "étoiles du défi données")
local afterQuest = seasonA.stars
DataService.bumpStat(alice, quest.stat, quest.target)
check(seasonA.stars - afterQuest < quest.stars, "un défi ne rapporte qu'une fois")
check(string.find(table.concat(notifications[alice.Name] or {}, "\n"), "Défi réussi", 1, true) ~= nil, "défi réussi annoncé")
-- les défis de Bob ne bougent pas avec les actions d'Alice
eq(bob.profile.Data.season.stars, 0, "les actions d'Alice ne comptent pas pour Bob")
-- temps de jeu : 2 étoiles par minute
local beforeMinute = seasonA.stars
SeasonService.tick(60)
check(seasonA.stars - beforeMinute >= Season.Current.starsPerMinute, "étoiles de temps de jeu")
eq(FakeWorkspace:GetAttribute("Season"), Season.Current.id, "attribut Season pendant la saison")
local world = RealWorkspace:FindFirstChild("World")
check(world and world:FindFirstChild("SeasonDecor") ~= nil, "décor de Noël posé sur la carte")
-- paliers et récompenses gratuites
SeasonService.addStars(alice, Season.Current.starsPerTier * 10)
check(Season.tierOf(seasonA.stars) >= 10, "palier 10 atteint")
check(string.find(lastNotification(alice), "Palier", 1, true) ~= nil or string.find(table.concat(notifications[alice.Name] or {}, "\n"), "Palier", 1, true) ~= nil, "palier annoncé")
local creditsBefore = plotA.base.credits
clock += 1
remotes.SeasonAction.fire(alice, "claimAll")
check(seasonA.claimedFree["1"] and seasonA.claimedFree["10"], "récompenses gratuites récupérées")
eq(seasonA.claimedPremium["1"], nil, "pas de récompense premium sans le passe")
check(plotA.base.credits > creditsBefore, "crédits du palier 1 reçus")
check(alice:GetAttribute("Cosmetic_titleExplorer") == true, "palier 10 : titre Explorateur d'hiver")
eq((SeasonService.titleOf(alice)), Season.Cosmetics.titleExplorer.text, "titre de saison porté")
eq(alice:GetAttribute("Equip_title"), "titleExplorer", "titre porté automatiquement")
clock += 1
remotes.SeasonAction.fire(alice, "claimAll")
check(string.find(lastNotification(alice), "Rien", 1, true) ~= nil, "rien de plus à récupérer")
-- sans base : les récompenses attendent
SeasonService.addStars(carl, Season.Current.starsPerTier)
clock += 1
remotes.SeasonAction.fire(carl, "claimAll")
eq(carl.profile.Data.season.claimedFree["1"], nil, "sans base : la récompense n'est pas perdue")
-- passe premium
local passProduct = Monetization.productByKey("SeasonPass")
check(SeasonService.grantProduct(passProduct, alice, plotA), "achat du passe premium")
eq(alice:GetAttribute("SeasonPremium"), true, "Alice est premium")
clock += 1
remotes.SeasonAction.fire(alice, "claimAll")
check(seasonA.claimedPremium["1"] and seasonA.claimedPremium["5"], "récompenses premium déjà atteintes récupérées")
eq(alice:GetAttribute("Cosmetic_snowTrail"), true, "traînée de flocons obtenue")
eq(alice:GetAttribute("Cosmetic_xmasTheme"), true, "thème de Noël obtenu")
eq(plotA.base.theme, "xmas", "thème de Noël appliqué à la base")
eq(alice:GetAttribute("Equip_trail"), "snowTrail", "traînée portée automatiquement")
-- porter / retirer
clock += 1
remotes.SeasonAction.fire(alice, "equip", "trail", "")
eq(alice:GetAttribute("Equip_trail"), "", "traînée retirée")
clock += 1
remotes.SeasonAction.fire(alice, "equip", "armorSkin", "santaArmor")
eq(alice:GetAttribute("Equip_armorSkin"), "", "on ne porte pas un objet qu'on n'a pas")
clock += 1
remotes.SeasonAction.fire(alice, "equip", "trail", "titleExplorer")
eq(alice:GetAttribute("Equip_trail"), "", "un objet ne va que dans son emplacement")
clock += 1
remotes.SeasonAction.fire(alice, "equip", "title", "")
eq((SeasonService.titleOf(alice)), nil, "titre de saison retiré")
-- passe déjà possédé : +5 paliers à la place
local premiumStars = seasonA.stars
SeasonService.grantProduct(passProduct, alice, plotA)
eq(seasonA.stars - premiumStars, Season.Current.tierSkip * Season.Current.starsPerTier, "passe en double : +5 paliers")
-- +5 paliers
local tiersProduct = Monetization.productByKey("SeasonTiers")
local beforeSkip = seasonA.stars
check(SeasonService.grantProduct(tiersProduct, alice, plotA), "achat de +5 paliers")
eq(seasonA.stars - beforeSkip, Season.Current.tierSkip * Season.Current.starsPerTier, "+5 paliers")
-- scientifique exclusif (palier 20 premium)
SeasonService.addStars(alice, Season.Current.starsPerTier * 15)
clock += 1
remotes.SeasonAction.fire(alice, "claimAll")
check(plotA.base.research.discovered.lutin == true, "palier 20 premium : Lutin Ingénieur recruté")
check(alice:GetAttribute("Cosmetic_santaArmor") == true and alice:GetAttribute("Cosmetic_sleighJetpack") == true, "skins d'armure et de jet pack obtenus")
-- passe terminé : +5 paliers devient des crédits
seasonA.stars = Season.maxStars()
local maxCredits = plotA.base.credits
SeasonService.grantProduct(tiersProduct, alice, plotA)
check(plotA.base.credits > maxCredits and seasonA.stars == Season.maxStars(), "passe terminé : crédits à la place")
clock += 1
remotes.SeasonAction.fire(alice, "claimAll")
check(plotA.base.research.discovered.santa == true, "palier 30 premium : Père Noël Quantique")
check(seasonA.claimedFree["30"] and seasonA.claimedPremium["30"], "tous les paliers récupérés")
eq(alice:GetAttribute("Cosmetic_workshopTheme"), true, "palier 30 gratuit : skin Atelier du Père Noël")
eq(plotA.base.theme, "workshop", "skin de l'atelier appliqué à la base")
check(plotA.slot.model:FindFirstChild("ThemeDecor") ~= nil, "décor de l'atelier posé sur la base")
-- le paquet des scientifiques exclusifs ne s'achète pas
local scientistsBefore = #plotA.base.research.scientists
local nextIdNoel = plotA.base.research.nextId
local creditsNoel = plotA.base.credits
local shopNoelX, shopNoelZ = Config.shopCenter()
local aliceCharacterNoel = alice.Character
alice.Character = makeCharacter(Vector3.new(shopNoelX, 3, shopNoelZ)) -- à la boutique, avec des crédits
clock += 1
remotes.RollScientist.fire(alice, "noel")
alice.Character = aliceCharacterNoel
check(#plotA.base.research.scientists == scientistsBefore and plotA.base.credits == creditsNoel and plotA.base.research.nextId == nextIdNoel, "pas d'achat de scientifique exclusif à la Boutique")
-- offrir le passe à un ami du serveur
clock += 1
remotes.SeasonAction.fire(bob, "giftTarget", alice.UserId)
eq(bob:GetAttribute("SeasonGiftTarget"), 0, "pas de cadeau à quelqu'un qui a déjà le passe")
clock += 1
remotes.SeasonAction.fire(bob, "giftTarget", bob.UserId)
eq(bob:GetAttribute("SeasonGiftTarget"), 0, "pas de cadeau à soi-même")
clock += 1
remotes.SeasonAction.fire(bob, "giftTarget", carl.UserId)
eq(bob:GetAttribute("SeasonGiftTarget"), carl.UserId, "cadeau pour Carl confirmé")
local giftProduct = Monetization.productByKey("SeasonGift")
check(SeasonService.grantProduct(giftProduct, bob, plotB), "achat du cadeau")
eq(carl:GetAttribute("SeasonPremium"), true, "Carl reçoit le passe premium")
eq(bob:GetAttribute("SeasonPremium"), false, "Bob ne reçoit pas le passe qu'il offre")
check(string.find(lastNotification(carl), "Bob", 1, true) ~= nil, "Carl sait que c'est Bob qui l'offre")
-- offrir à un ami qui quitte le serveur avant la fin de l'achat
local gina = makePlayer("Gina", 9)
SeasonService.setupPlayer(gina, gina.profile)
clock += 1
remotes.SeasonAction.fire(bob, "giftTarget", gina.UserId)
table.remove(playerList, table.find(playerList, gina))
SeasonService.clear(gina)
check(SeasonService.grantProduct(giftProduct, bob, plotB), "cadeau acheté après le départ de Gina")
eq(#giftPushed, 1, "cadeau mis de côté pour Gina")
table.insert(playerList, gina)
gina.profile.Data.season = nil
SeasonService.setupPlayer(gina, gina.profile)
advance(0.1)
eq(gina:GetAttribute("SeasonPremium"), true, "Gina reçoit le passe à sa connexion suivante")
-- calendrier des 12 jours de Noël
clock += 1
remotes.SeasonAction.fire(alice, "calendar")
check(string.find(lastNotification(alice), "24 décembre", 1, true) ~= nil, "calendrier pas encore ouvert")
seasonTime = Season.Calendar.startDay * 86400 + 7200 -- 24 décembre, 2 h
clock += 1
remotes.SeasonAction.fire(alice, "calendar")
eq(seasonA.calendar["1"], true, "jour 1 du calendrier ouvert")
clock += 1
remotes.SeasonAction.fire(alice, "calendar")
check(string.find(lastNotification(alice), "demain", 1, true) ~= nil, "un cadeau par jour")
clock += 1
remotes.SeasonAction.fire(carl, "calendar")
eq(carl.profile.Data.season.calendar["1"], nil, "sans base : le cadeau du jour attend")
-- nouveaux défis le lendemain
local oldDay = seasonA.daily.period
SeasonService.tick(1)
check(seasonA.daily.period ~= oldDay, "nouveaux défis chaque jour")
-- fin de saison
seasonTime = Season.Current.endsAt + 3600
local frozen = bob.profile.Data.season.stars
SeasonService.tick(120)
eq(bob.profile.Data.season.stars, frozen, "saison terminée : plus d'étoiles")
local progressFrozen = serde.encode("json", bob.profile.Data.season.daily.progress)
for _, stat in { "purchases", "meteors", "packs", "kills", "raids", "events", "eventWins", "captures", "gifts" } do
	DataService.bumpStat(bob, stat, 5)
end
eq(serde.encode("json", bob.profile.Data.season.daily.progress), progressFrozen, "saison terminée : les défis n'avancent plus")
eq(bob.profile.Data.season.stars, frozen, "saison terminée : pas d'étoiles de défi")
eq(FakeWorkspace:GetAttribute("Season"), "", "attribut Season retiré")
check(world == nil or world:FindFirstChild("SeasonDecor") == nil, "décor de Noël retiré")
check(not Events.isAvailable(Events.ById.delivery, EventService.seasonId()), "plus de Livraison du Père Noël après la saison")
SeasonService.addStars(bob, Season.Current.starsPerTier) -- (ajout direct, ex. achat en attente)
clock += 1
remotes.SeasonAction.fire(bob, "claimAll")
eq(bob.profile.Data.season.claimedFree["1"], true, "récompenses encore récupérables juste après la saison")
seasonTime = Season.Current.endsAt + Season.Current.claimGrace + 60
clock += 1
remotes.SeasonAction.fire(carl, "claimAll")
check(string.find(lastNotification(carl), "terminée", 1, true) ~= nil, "plus de récompenses une semaine après la saison")

-- Tutoriel des nouveaux joueurs -----------------------------------------------------------------------
section("Tutoriel")
do
	local Tutorial = load("shared/Tutorial")
	local refreshed = 0
	overrides["server/Services/ProductionService"] = {
		attach = function(plot)
			plot.production = {}
		end,
		detach = function(plot)
			plot.production = nil
		end,
		refresh = function()
			refreshed += 1
		end,
	}
	-- Lune n'a pas Model:PivotTo : le paquet du présentoir passe par l'enveloppe withPivot
	local RealPreviewModels = load("server/Services/PreviewModels")
	overrides["server/Services/PreviewModels"] = setmetatable({
		build = function(key)
			local model = RealPreviewModels.build(key)
			return if model then withPivot(model) else nil
		end,
	}, { __index = RealPreviewModels })
	local TutorialService = load("server/Services/TutorialService")
	-- les vraies pièces de Lune n'ont pas d'événements : on garde les fonctions branchées
	local handlers: { [any]: { [string]: (...any) -> () } } = {}
	TutorialService.connect = function(owner, eventName, callback)
		handlers[owner] = handlers[owner] or {}
		handlers[owner][eventName] = callback
	end
	local hubTeleports = 0
	FakePlotService.teleportToHub = function()
		hubTeleports += 1
	end
	TutorialService.init({
		PlotService = FakePlotService,
		RewardService = RewardService,
		ResearchService = ResearchService,
		PlayerService = FakePlayerService,
		TravelService = TravelService,
		notify = notify,
	})
	local function newcomer(name: string, userId: number)
		local player = makePlayer(name, userId)
		player.profile.Data.pendingRewards = {}
		RewardService.setupPlayer(player, player.profile)
		return player
	end
	local nina = newcomer("Nina", 9001)
	check(TutorialService.setupPlayer(nina, nina.profile), "nouveau joueur : le tutoriel commence")
	eq(nina:GetAttribute("TutorialStep"), "welcome", "première étape : accueil de NOVA")
	local session = TutorialService.session(nina)
	local station = RealWorkspace:FindFirstChild("Tutorial")
	station = station and station:FindFirstChild(nina:GetAttribute("TutorialStation"))
	check(station ~= nil, "station d'entraînement construite")
	local spawnPos = nina.Character.root.Position
	check(Vector3.new(spawnPos.X, 0, spawnPos.Z).Magnitude > 600, "le joueur est envoyé sur la station, loin de la carte")
	check(TravelService.blockReason(nina) ~= nil, "pas de téléportation pendant le tutoriel")
	check(TravelService.blockReason(alice) == nil or not string.find(TravelService.blockReason(alice) or "", "tutoriel"), "les autres joueurs ne sont pas bloqués")
	check(FakePlayerService.spawnOverride(nina) ~= nil, "réapparition sur la station")
	check(FakePlayerService.spawnOverride(alice) == nil, "réapparition normale pour les autres")

	local function pad(itemId: string)
		return session.pads[itemId]
	end
	local function touch(player, itemId: string)
		handlers[pad(itemId)].Touched(player.Character.root)
	end
	local function act(player, action)
		clock += 1
		remotes.Tutorial.fire(player, action)
	end
	local function visiblePads(): number
		local count = 0
		for _, p in session.pads do
			if p.Transparency == 0 then
				count += 1
			end
		end
		return count
	end

	-- un seul bouton visible, celui de l'étape
	eq(visiblePads(), 0, "pas de bouton pendant l'accueil")
	touch(nina, "drill_1")
	check(not session.owned.drill_1, "on ne construit pas pendant l'accueil")
	act(nina, "graduate")
	check(TutorialService.isInTutorial(nina), "pas de diplôme avant la fin")
	act(nina, "continue")
	eq(nina:GetAttribute("TutorialStep"), "drill_1", "après l'accueil : construire la foreuse")
	eq(visiblePads(), 1, "un seul bouton visible")
	touch(nina, "solar")
	check(not session.owned.solar, "pas d'achat hors de l'étape")
	touch(nina, "drill_1")
	check(session.owned.drill_1, "foreuse offerte construite")
	check(session.plot.slot.buildings:FindFirstChild("drill_1") ~= nil or #session.plot.slot.buildings:GetChildren() > 0, "le bâtiment apparaît sur la station")
	eq(nina:GetAttribute("TutorialStep"), "watch", "étape : regarder les cristaux")
	check(session.plot.multiplier == Tutorial.SpeedMultiplier, "crédits d'entraînement accélérés")

	-- les cristaux remplissent le coffre de la station (pas une vraie base)
	session.plot.addToVault(Tutorial.WatchVault + 10)
	TutorialService.tick(0.25)
	eq(nina:GetAttribute("TutorialStep"), "collect", "coffre assez rempli : le vider")
	eq(nina:GetAttribute("TutorialVault"), Tutorial.WatchVault + 10, "coffre de la station affiché")
	handlers[session.vaultInfo.collectPrompt].Triggered(bob)
	eq(session.vault, Tutorial.WatchVault + 10, "un autre joueur ne vide pas le coffre de la station")
	handlers[session.vaultInfo.collectPrompt].Triggered(nina)
	eq(nina:GetAttribute("TutorialCredits"), Tutorial.WatchVault + 10, "crédits d'entraînement dans le portefeuille")
	eq(nina:GetAttribute("TutorialStep"), "drill_2", "coffre vidé : deuxième foreuse")
	touch(nina, "drill_2")
	eq(nina:GetAttribute("TutorialStep"), "solar", "deuxième foreuse construite")
	touch(nina, "solar")
	check(not session.owned.solar, "pas assez de crédits : pas d'achat")
	check(string.find(lastNotification(nina), "coffre", 1, true) ~= nil, "NOVA rappelle de vider le coffre")
	session.plot.addToVault(Tutorial.cost("solar"))
	handlers[session.vaultInfo.collectPrompt].Triggered(nina)
	eq(nina:GetAttribute("TutorialStep"), "solar", "vider le coffre plus tard ne saute pas d'étape")
	touch(nina, "solar")
	eq(nina:GetAttribute("TutorialStep"), "raid", "panneaux construits : alerte au drone")

	-- le drone pillard vole le coffre jusqu'à ce qu'on le repousse
	local realDrone = session.drone
	check(realDrone ~= nil and realDrone.Parent ~= nil, "un drone pillard apparaît")
	session.plot.addToVault(200)
	session.drone = withPivot(realDrone)
	for _ = 1, 160 do
		TutorialService.tick(0.25)
	end
	check(session.vault < 200, "le drone arrivé au coffre vole des crédits")
	session.drone = realDrone
	local repel = realDrone:FindFirstChild("RepelPrompt", true)
	handlers[repel].Triggered(bob)
	check(session.drone ~= nil, "un autre joueur ne repousse pas le drone")
	handlers[repel].Triggered(nina)
	check(session.drone == nil and realDrone.Parent == nil, "drone repoussé et détruit")
	eq(nina:GetAttribute("TutorialStep"), "drill_3", "drone repoussé : foreuse à plasma")
	session.plot.addToVault(Tutorial.cost("drill_3"))
	handlers[session.vaultInfo.collectPrompt].Triggered(nina)
	touch(nina, "drill_3")
	eq(nina:GetAttribute("TutorialStep"), "pack", "étape : paquet de bienvenue")

	-- paquet de bienvenue : un scientifique Rare ou mieux
	local sentBefore = #sent
	handlers[session.packPrompt].Triggered(nina)
	local kind = Research.ScientistById[nina:GetAttribute("TutorialScientist")]
	check(kind ~= nil and Research.RarityRank[kind.rarity] >= Research.RarityRank.rare, "scientifique Rare ou mieux")
	check(#sent > sentBefore and sent[#sent].remote == "Effect" and sent[#sent].args[2] == "scientist", "animation d'ouverture du paquet")
	handlers[session.packPrompt].Triggered(nina)
	eq(nina:GetAttribute("TutorialScientist"), kind and kind.id, "un seul paquet de bienvenue")
	session.plot.addToVault(Tutorial.cost("scan_1"))
	handlers[session.vaultInfo.collectPrompt].Triggered(nina)
	touch(nina, "scan_1")
	eq(nina:GetAttribute("TutorialStep"), "graduate", "5e construction : diplôme")
	local owned = 0
	for _ in session.owned do
		owned += 1
	end
	eq(owned, 5, "5 constructions faites")

	-- diplôme : prime en attente pour la vraie base, station démontée
	local pendingBefore = #nina.profile.Data.pendingRewards
	local stationModel = session.model
	act(nina, "graduate")
	eq(nina:GetAttribute("TutorialStep"), "", "tutoriel terminé")
	check(not TutorialService.isInTutorial(nina), "plus de session de tutoriel")
	check(stationModel.Parent == nil, "station démontée")
	check(nina.profile.Data.tutorialDone == true and nina.profile.Data.tutorialGifted == true, "tutoriel retenu dans la sauvegarde")
	eq(#nina.profile.Data.pendingRewards, pendingBefore + 1, "prime de diplôme en attente")
	local prize = nina.profile.Data.pendingRewards[#nina.profile.Data.pendingRewards].reward
	eq(prize.credits, Tutorial.graduationCredits(), "prime : de quoi rebâtir les 5 constructions")
	eq(prize.scientist, kind and kind.id, "prime : le scientifique du paquet")
	eq(hubTeleports, 1, "sans base : arrivée à la station d'apparition")
	check(FakePlayerService.spawnOverride(nina) == nil, "réapparition normale après le tutoriel")
	check(not TutorialService.setupPlayer(nina, nina.profile), "pas de tutoriel à la connexion suivante")

	-- refaire le tutoriel depuis les réglages : pas de seconde prime
	act(nina, "restart")
	check(TutorialService.isInTutorial(nina), "tutoriel recommencé depuis les réglages")
	TutorialService.session(nina).step = "graduate"
	act(nina, "graduate")
	eq(#nina.profile.Data.pendingRewards, pendingBefore + 1, "pas de seconde prime de diplôme")
	nina:SetAttribute("Loot", 500)
	act(nina, "restart")
	check(not TutorialService.isInTutorial(nina), "pas de tutoriel avec un butin sur soi")
	nina:SetAttribute("Loot", 0)

	-- passer le tutoriel : pas de prime
	local omar = newcomer("Omar", 9002)
	local omarPending = #omar.profile.Data.pendingRewards
	check(TutorialService.setupPlayer(omar, omar.profile), "deuxième nouveau joueur")
	check(TutorialService.session(omar).index ~= nil, "station d'Omar")
	act(omar, "skip")
	check(not TutorialService.isInTutorial(omar) and omar.profile.Data.tutorialDone == true, "tutoriel passé")
	eq(#omar.profile.Data.pendingRewards, omarPending, "pas de prime en passant le tutoriel")

	-- les anciens joueurs sont dispensés ; un départ libère la station
	alice.profile.Data.stats.purchases = math.max(alice.profile.Data.stats.purchases or 0, 12)
	check(not TutorialService.setupPlayer(alice, alice.profile), "ancien joueur : pas de tutoriel")
	eq(alice:GetAttribute("TutorialStep"), "", "ancien joueur : pas d'étape de tutoriel")
	local leo = newcomer("Leo", 9003)
	TutorialService.setupPlayer(leo, leo.profile)
	local leoIndex = TutorialService.session(leo).index
	FakePlayers.PlayerRemoving:Connect(function() end)
	TutorialService.onAction(leo, "skip")
	local zoe = newcomer("Zoe", 9004)
	TutorialService.setupPlayer(zoe, zoe.profile)
	eq(TutorialService.session(zoe).index, leoIndex, "la station libérée est réutilisée")
	TutorialService.onAction(zoe, "skip")
	check(refreshed > 0, "la production de la station suit les constructions")
end

print(string.format("\n%d vérifications réussies, %d échecs", passed, failed))
if failed > 0 then
	process.exit(1)
end
