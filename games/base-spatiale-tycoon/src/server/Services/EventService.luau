--[[
	EventService — événements de l'Arène toutes les 30 minutes (règles : shared/Events.luau).

	Phases : idle → announce (60 s) → running (3 min) → results (8 s) → idle.
	Pendant « running » :
	  - les joueurs actifs qui ont une base (les participants) sont dans l'Arène, fermée par un dôme
	    d'énergie ; un joueur inactif depuis Events.idleLimit n'est pas emmené, mais rejoint son
	    équipe dès qu'il revient (s'il reste assez de temps) ;
	  - tout le monde a le même équipement d'Arène (CombatService.loadoutOverride), sans bottes
	    lunaires (PlayerService.equalMovement), et la Vengeance est en pause ;
	  - un participant éliminé réapparaît dans l'Arène (PlayerService.spawnOverride), sauf à la Pluie
	    de météores quand il n'a plus de vie : il rentre dans sa base ;
	  - pas de pillage (RaidService.blockReason), pas de téléportation (TravelService.blockReason),
	    et le drapeau de l'Arène est figé (ArenaService.paused) ;
	  - les points passent par addPoints : ×1,5 pour une équipe seule face à un duo, ×2 à la fin.
	À la fin : l'équipe au meilleur score devient championne jusqu'au prochain événement
	(bonus de revenus Events.championBonus + titre au-dessus de la tête), et tous les participants
	reçoivent des crédits. En défi solo (une seule équipe), il faut atteindre un score cible pour une
	récompense plus petite, sans titre ni bonus.

	État répliqué sur Workspace.World.Arena :
	  EventPhase, EventId, EventStartsAt, EventEndsAt, EventNextAt (heure serveur), EventScores
	  ("plotId:score,..."), EventInfo (porteur du drapeau d'or...), EventSolo (score cible, 0 en duel),
	  EventRush (points doublés), EventResult (texte des résultats), EventMVP / EventMVPScore,
	  ChampionEventId, ChampionNames.
	Les champions sont des JOUEURS (UserId) : ils gardent leur statut s'ils changent de base.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Events = require(Shared.Events)
local Format = require(Shared.Format)
local Net = require(Shared.Net)

local CombatService = require(script.Parent.CombatService)
local DataService = require(script.Parent.DataService)
local RateLimiter = require(script.Parent.RateLimiter)
local WeaponService = require(script.Parent.WeaponService)

local EventService = {}

local TICK = 0.2
local GOLD = Color3.fromRGB(255, 200, 60)
local DOME_COLOR = Color3.fromRGB(90, 200, 255)

local BaseService
local PlotService
local ArenaService
local RaidService
local PlayerService
local notify: (player: Player, text: string, kind: string?) -> ()
local arena: any

local rng = Random.new()

local phase = "idle"
local current: Events.Event? = nil
local lastId: string? = nil
local nextAt = 0
local startsAt = 0
local endsAt = 0
local resultsEnd = 0
local participants: { [Player]: any } = {} -- joueur -> base pour laquelle il joue
local scores: { [any]: number } = {} -- base -> points
local champions: { [number]: boolean } = {} -- UserId -> champion du dernier événement
local championEvent: Events.Event? = nil
local dome: Model? = nil
local props: Folder? = nil -- objets de l'événement en cours (drapeau, cristaux, zone)
local lastScores = ""
local kit: CombatService.Loadout? = nil -- équipement d'Arène du mini-jeu en cours
local soloTarget: number? = nil -- défi solo en cours : score à atteindre
local hasDuo = false -- au moins une équipe de deux joueurs affronte d'autres équipes
local rushAnnounced = false
local playerPoints: { [Player]: number } = {} -- points personnels (meilleur joueur)
local lives: { [Player]: number } = {} -- vies restantes (survie)
local out: { [Player]: boolean } = {} -- éliminés pour de bon (survie)
local lastActive: { [Player]: number } = {} -- dernière activité (heure serveur)
local lastSpot: { [Player]: Vector3 } = {}

-- état propre à chaque événement
local flag: { model: Model?, carrier: Player?, position: Vector3, cooldownUntil: number, weld: WeldConstraint?, offsets: { [BasePart]: CFrame } } = {
	position = Vector3.zero,
	cooldownUntil = 0,
	offsets = {},
}
local crystals: { { part: BasePart, value: number, readyAt: number } } = {}
local nextCrystal = 0
local zone: { part: BasePart?, center: Vector3, moveAt: number } = { center = Vector3.zero, moveAt = 0 }
-- Livraison du Père Noël
local gifts: { { part: BasePart, value: number, readyAt: number } } = {} -- cadeaux au sol
local carriers: { [Player]: { value: number, part: BasePart?, position: Vector3 } } = {} -- joueur -> cadeau porté
local chimneys: { [any]: Vector3 } = {} -- base -> position de sa cheminée
local nextGift = 0
-- Pluie de météores
local meteors: { { part: BasePart, position: Vector3, impactAt: number } } = {}
local nextMeteor = 0
-- Course au jet pack
local rings: { { model: Model, center: Vector3, value: number } } = {}

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function teamLabel(plot: any): string
	local name = plot.slot.model:GetAttribute("TeamName")
	return if typeof(name) == "string" and name ~= "" then name else "Base " .. plot.id
end

local function setAttr(name: string, value: any)
	arena.model:SetAttribute(name, value)
end

function EventService.phase(): string
	return phase
end

function EventService.current(): Events.Event?
	return current
end

function EventService.isParticipant(player: Player): boolean
	return phase == "running" and participants[player] ~= nil and not out[player]
end

-- Encore dans l'Arène avec l'équipement d'Arène (jusqu'au retour dans les bases).
local function inEvent(player: Player): boolean
	return (phase == "running" or phase == "results") and participants[player] ~= nil and not out[player]
end

-- Activité : le client prévient quand le joueur touche au jeu (Activity), et un déplacement compte aussi.
function EventService.markActive(player: Player)
	lastActive[player] = clock()
end

function EventService.isActive(player: Player): boolean
	local seen = lastActive[player]
	return seen ~= nil and clock() - seen <= Events.idleLimit
end

local function trackActivity()
	local now = clock()
	for player in lastActive do
		if player.Parent ~= Players then
			lastActive[player] = nil
			lastSpot[player] = nil
		end
	end
	for _, player in Players:GetPlayers() do
		if not lastActive[player] then
			lastActive[player] = now -- arriver sur le serveur compte comme une activité
		end
		local root = CombatService.rootOf(player)
		if root then
			local spot = root.Position
			local previous = lastSpot[player]
			-- un pas compte ; un grand saut d'un coup est une téléportation du serveur, pas une activité
			local moved = if previous then (spot - previous).Magnitude else 0
			if moved > 1 and moved < 40 then
				lastActive[player] = now
			end
			lastSpot[player] = spot
		end
	end
end

function EventService.scoreOf(plot: any): number
	return scores[plot] or 0
end

-- État interne utile aux tests (position du drapeau d'or, centre de la zone, cristaux).
function EventService.debugState(): { flagPosition: Vector3, flagCarrier: Player?, zoneCenter: Vector3, crystals: number, gifts: { Vector3 }, carriers: { [Player]: number }, chimneys: { [any]: Vector3 }, meteors: { Vector3 }, rings: { Vector3 }, lives: { [Player]: number }, out: { [Player]: boolean }, points: { [Player]: number }, hasDuo: boolean, soloTarget: number? }
	local carrying = {}
	for player, gift in carriers do
		carrying[player] = gift.value
	end
	local giftPositions = {}
	for _, gift in gifts do
		table.insert(giftPositions, gift.part.CFrame.Position)
	end
	local meteorSpots = {}
	for _, meteor in meteors do
		table.insert(meteorSpots, meteor.position)
	end
	local ringCenters = {}
	for _, ring in rings do
		table.insert(ringCenters, ring.center)
	end
	return {
		flagPosition = flag.position,
		flagCarrier = flag.carrier,
		zoneCenter = zone.center,
		crystals = #crystals,
		gifts = giftPositions,
		carriers = carrying,
		chimneys = chimneys,
		meteors = meteorSpots,
		rings = ringCenters,
		lives = lives,
		out = out,
		points = playerPoints,
		hasDuo = hasDuo,
		soloTarget = soloTarget,
	}
end

-- Saison en cours (attribut Season de Workspace, tenu par SeasonService) : active les événements de saison.
function EventService.seasonId(): string?
	local season = Workspace:GetAttribute("Season")
	return if typeof(season) == "string" and season ~= "" then season else nil
end

function EventService.isChampion(player: Player): boolean
	return champions[player.UserId] == true
end

-- Équipes qui peuvent participer (base active, au moins un membre connecté et actif).
local function activeTeams(): { any }
	local list = {}
	for _, plot in PlotService.getPlots() do
		if plot.base and plot.status == "active" and #plot.members > 0 then
			for _, member in plot.members do
				if EventService.isActive(member) then
					table.insert(list, plot)
					break
				end
			end
		end
	end
	return list
end

-- Joueurs d'une équipe dans le mini-jeu.
local function teamSize(plot: any): number
	local count = 0
	for _, team in participants do
		if team == plot then
			count += 1
		end
	end
	return count
end

-- Y a-t-il au moins un duo face à d'autres équipes ? (bonus des joueurs seuls)
local function refreshTeams()
	local sizes: { [any]: number } = {}
	local teams = 0
	for _, plot in participants do
		if not sizes[plot] then
			teams += 1
		end
		sizes[plot] = (sizes[plot] or 0) + 1
	end
	hasDuo = false
	if teams >= 2 then
		for _, size in sizes do
			if size >= 2 then
				hasDuo = true
			end
		end
	end
end

-- Ajoute des points à une équipe (et au joueur qui les marque) : renvoie les points gagnés.
local function addPoints(plot: any, amount: number, player: Player?): number
	local event = current
	if not event or not plot then
		return 0
	end
	local gained = amount * Events.pointsMultiplier(event, teamSize(plot), hasDuo, endsAt - clock())
	scores[plot] = (scores[plot] or 0) + gained
	if player then
		playerPoints[player] = (playerPoints[player] or 0) + gained
	end
	return gained
end

-- Position d'apparition d'un participant dans l'Arène (du côté de sa base).
function EventService.spawnCFrame(player: Player): CFrame?
	local plot = participants[player]
	if not plot then
		return nil
	end
	local origin = plot.slot.origin.Position
	local angle = math.deg(math.atan2(origin.Z, origin.X))
	local slot = if plot.members[2] == player then 2 else 1
	local x, z = Events.spawnPoint(angle, slot, Config.Arena.radius)
	local position = Vector3.new(x, 4, z)
	return CFrame.lookAt(position, Vector3.new(0, 4, 0))
end

local function shield(player: Player)
	local character = player.Character
	if character then
		local field = Instance.new("ForceField")
		field.Visible = true
		field.Parent = character
		task.delay(Events.startShield, function()
			field:Destroy()
		end)
	end
end

local function placeInArena(player: Player)
	local cf = EventService.spawnCFrame(player)
	local character = player.Character
	if cf and character then
		character:PivotTo(cf)
	end
end

-- Dôme d'énergie --------------------------------------------------------------------------------------

local function buildDome()
	local model = Instance.new("Model")
	model.Name = "EventDome"
	local radius = Config.Arena.radius + 3
	local count = 40
	local height = 44
	local width = 2 * math.pi * radius / count + 0.6
	for i = 1, count do
		local angle = (i - 0.5) / count * math.pi * 2
		local position = Vector3.new(math.cos(angle) * radius, height / 2, math.sin(angle) * radius)
		local panel = Instance.new("Part")
		panel.Name = "Wall"
		panel.Anchored = true
		panel.CanCollide = true
		panel.CanQuery = false -- les tirs traversent
		panel.CanTouch = false
		panel.CastShadow = false
		panel.Size = Vector3.new(width, height, 1.5)
		panel.CFrame = CFrame.lookAt(position, Vector3.new(0, height / 2, 0))
		panel.Material = Enum.Material.ForceField
		panel.Color = DOME_COLOR
		panel.Transparency = 0.35
		panel.Parent = model
	end
	model.Parent = arena.model.Parent
	return model
end

-- Drapeau d'or ------------------------------------------------------------------------------------------

local function buildGoldFlag(parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "GoldFlag"
	local function piece(name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = offset
		p.Color = color
		p.Material = material
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.Parent = model
		return p
	end
	local pole = piece("Pole", Vector3.new(0.35, 7, 0.35), CFrame.new(0, 3.5, 0), Color3.fromRGB(220, 220, 230), Enum.Material.Metal)
	local cloth = piece("Cloth", Vector3.new(3, 2, 0.15), CFrame.new(1.6, 5.8, 0), GOLD, Enum.Material.Foil)
	local tip = piece("Tip", Vector3.new(0.6, 0.6, 0.6), CFrame.new(0, 7.2, 0), GOLD, Enum.Material.Neon)
	tip.Shape = Enum.PartType.Ball
	-- soudures internes (une seule fois) : le drapeau se déplace d'un bloc quand il est porté
	for _, p in { cloth, tip } do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = pole
		weld.Part1 = p
		weld.Parent = p
	end
	local light = Instance.new("PointLight")
	light.Color = GOLD
	light.Range = 14
	light.Brightness = 1.5
	light.Parent = cloth
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(180, 30)
	gui.StudsOffset = Vector3.new(0, 5, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 200
	gui.LightInfluence = 0
	gui.Adornee = pole
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.TextColor3 = GOLD
	label.Text = "Drapeau d'or"
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Parent = label
	gui.Parent = pole
	model.PrimaryPart = pole
	model.Parent = parent
	flag.offsets = {}
	for _, p in { pole, cloth, tip } do
		flag.offsets[p] = p.CFrame -- position relative au pied du drapeau (origine)
	end
	return model
end

-- Place le drapeau (pied du mât) à `cf`.
local function placeFlag(cf: CFrame)
	for p, offset in flag.offsets do
		p.CFrame = cf * offset
	end
end

local function clampToArena(position: Vector3): Vector3
	local flat = Vector3.new(position.X, 0, position.Z)
	local limit = Config.Arena.radius - 6
	if flat.Magnitude > limit then
		flat = flat.Unit * limit
	end
	return Vector3.new(flat.X, 0.6, flat.Z)
end

local function dropFlag(position: Vector3)
	local model = flag.model
	if flag.weld then
		flag.weld:Destroy()
		flag.weld = nil
	end
	if flag.carrier then
		local character = flag.carrier.Character
		local highlight = character and typeof(character) == "Instance" and character:FindFirstChild("GoldFlagGlow")
		if highlight then
			highlight:Destroy()
		end
	end
	flag.carrier = nil
	flag.position = clampToArena(position)
	flag.cooldownUntil = clock() + Events.GoldFlag.dropCooldown
	if model and model.Parent then
		for _, child in model:GetChildren() do
			if child:IsA("BasePart") then
				child.Anchored = true
			end
		end
		placeFlag(CFrame.new(flag.position))
	end
	setAttr("EventInfo", "")
end

local function pickUpFlag(player: Player, root: BasePart)
	local model = flag.model
	if not model then
		return
	end
	flag.carrier = player
	placeFlag(root.CFrame * CFrame.new(0.6, -2.8, 1.1))
	local pole = model.PrimaryPart :: BasePart
	if typeof(root) == "Instance" then
		-- porté dans le dos du joueur
		for _, child in model:GetChildren() do
			if child:IsA("BasePart") then
				child.Anchored = false
			end
		end
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = pole
		weld.Parent = pole
		flag.weld = weld
	end
	local character = player.Character
	if character and typeof(character) == "Instance" then
		local glow = Instance.new("Highlight")
		glow.Name = "GoldFlagGlow"
		glow.FillColor = GOLD
		glow.OutlineColor = GOLD
		glow.FillTransparency = 0.75
		glow.Parent = character
	end
	setAttr("EventInfo", player.DisplayName .. " a le drapeau d'or")
	for other in participants do
		notify(other, player.DisplayName .. " prend le drapeau d'or.", if participants[other] == participants[player] then "success" else "info")
	end
end

local function tickGoldFlag(dt: number)
	local carrier = flag.carrier
	if carrier then
		local plot = participants[carrier]
		local root, humanoid = CombatService.rootOf(carrier)
		if not plot or not root or not humanoid or humanoid.Health <= 0 or carrier.Parent ~= Players then
			dropFlag(if root then root.Position else flag.position)
			return
		end
		flag.position = root.Position
		addPoints(plot, dt * Events.GoldFlag.pointsPerSecond, carrier)
		return
	end
	if clock() < flag.cooldownUntil then
		return
	end
	local best: Player? = nil
	local bestRoot: BasePart? = nil
	local bestDistance = Events.GoldFlag.pickupRadius
	for player in participants do
		local root, humanoid = CombatService.rootOf(player)
		if root and humanoid and humanoid.Health > 0 then
			local offset = root.Position - flag.position
			local flat = Vector3.new(offset.X, 0, offset.Z).Magnitude
			if flat <= bestDistance and math.abs(offset.Y) < 10 then
				best, bestRoot, bestDistance = player, root, flat
			end
		end
	end
	if best and bestRoot then
		pickUpFlag(best, bestRoot)
	end
end

-- Pluie de cristaux ------------------------------------------------------------------------------------

local function randomArenaPoint(radius: number): Vector3
	local angle = rng:NextNumber() * math.pi * 2
	local distance = math.sqrt(rng:NextNumber()) * radius
	return Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
end

local function spawnCrystal()
	local big = rng:NextNumber() < Events.Crystals.bigChance
	local ground = randomArenaPoint(Events.Crystals.spawnRadius)
	-- pas dans le cercle du drapeau central
	if ground.Magnitude < Config.Arena.captureRadius then
		ground = ground.Unit * (Config.Arena.captureRadius + 2)
		if ground ~= ground then
			ground = Vector3.new(Config.Arena.captureRadius + 2, 0, 0)
		end
	end
	local part = Instance.new("Part")
	part.Name = if big then "BigCrystal" else "Crystal"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Size = if big then Vector3.new(2.2, 4, 2.2) else Vector3.new(1.4, 2.6, 1.4)
	part.Material = Enum.Material.Glass
	part.Transparency = 0.15
	part.Color = if big then GOLD else Color3.fromRGB(110, 230, 255)
	part.CFrame = CFrame.new(ground + Vector3.new(0, part.Size.Y / 2 + 0.6, 0)) * CFrame.Angles(0, rng:NextNumber() * math.pi, math.rad(12))
	local light = Instance.new("PointLight")
	light.Color = part.Color
	light.Range = if big then 12 else 7
	light.Parent = part
	part.Parent = props
	table.insert(crystals, { part = part, value = if big then Events.Crystals.bigValue else 1, readyAt = clock() + 0.6 })
	Net.get("Effect"):FireAllClients("crystalFall", part.CFrame.Position, part.Color)
end

local function tickCrystals()
	local time = clock()
	if time >= nextCrystal and #crystals < Events.Crystals.maxActive then
		nextCrystal = time + Events.Crystals.every
		spawnCrystal()
	end
	for index = #crystals, 1, -1 do
		local crystal = crystals[index]
		if time < crystal.readyAt then
			continue
		end
		local position = crystal.part.CFrame.Position
		for player, plot in participants do
			local root, humanoid = CombatService.rootOf(player)
			if root and humanoid and humanoid.Health > 0 and (root.Position - position).Magnitude <= Events.Crystals.pickupRadius then
				local gained = addPoints(plot, crystal.value, player)
				crystal.part:Destroy()
				table.remove(crystals, index)
				Net.get("Effect"):FireClient(player, "crystalPicked", position, gained)
				break
			end
		end
	end
end

-- Zone mouvante ------------------------------------------------------------------------------------------

local function moveZone()
	zone.center = randomArenaPoint(Events.Zone.spawnRadius)
	zone.moveAt = clock() + Events.Zone.moveEvery
	if zone.part then
		zone.part.CFrame = CFrame.new(zone.center + Vector3.new(0, 6, 0)) * CFrame.Angles(0, 0, math.rad(90))
	end
	setAttr("EventInfo", "La zone a bougé")
end

local function tickZone(dt: number)
	if clock() >= zone.moveAt then
		moveZone()
	end
	local inside: { [any]: { Player } } = {}
	local teams = 0
	for player, plot in participants do
		local root, humanoid = CombatService.rootOf(player)
		if root and humanoid and humanoid.Health > 0 then
			local offset = root.Position - zone.center
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= Events.Zone.radius and offset.Y < 14 then
				if not inside[plot] then
					teams += 1
					inside[plot] = {}
				end
				table.insert(inside[plot], player)
			end
		end
	end
	local part = zone.part
	if teams == 1 then
		local plot, players = next(inside)
		local gained = addPoints(plot, dt * Events.Zone.pointsPerSecond)
		for _, player in players do
			playerPoints[player] = (playerPoints[player] or 0) + gained
		end
		if part then
			part.Color = plot.slot.color
		end
	elseif part then
		part.Color = if teams > 1 then Color3.fromRGB(255, 70, 70) else Color3.fromRGB(235, 235, 240)
	end
end


-- Livraison du Père Noël ---------------------------------------------------------------------------------

local GIFT_RED = Color3.fromRGB(200, 40, 50)
local GIFT_GREEN = Color3.fromRGB(40, 150, 80)

local function giftPart(value: number): Part
	local part = Instance.new("Part")
	part.Name = if value > 1 then "GoldGift" else "Gift"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.Size = if value > 1 then Vector3.new(2.4, 2.4, 2.4) else Vector3.new(1.8, 1.8, 1.8)
	part.Material = if value > 1 then Enum.Material.Foil else Enum.Material.SmoothPlastic
	part.Color = if value > 1 then GOLD else (if rng:NextNumber() < 0.5 then GIFT_RED else GIFT_GREEN)
	-- ruban
	local ribbon = Instance.new("SelectionBox")
	ribbon.Name = "Ribbon"
	ribbon.Adornee = part
	ribbon.LineThickness = 0.08
	ribbon.Color3 = if value > 1 then GIFT_RED else GOLD
	ribbon.Parent = part
	local light = Instance.new("PointLight")
	light.Color = part.Color
	light.Range = if value > 1 then 10 else 6
	light.Brightness = 0.8
	light.Parent = part
	return part
end

-- Cheminée d'une équipe, au bord de l'Arène du côté de sa base.
local function buildChimney(parent: Instance, plot: any): Vector3
	local origin = plot.slot.origin.Position
	local angle = math.atan2(origin.Z, origin.X)
	local distance = Config.Arena.radius - Events.Delivery.chimneyDistance
	local position = Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
	local model = Instance.new("Model")
	model.Name = "Chimney_" .. plot.id
	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanQuery = false
		p.CanTouch = false
		p.Size = size
		p.CFrame = CFrame.new(position + offset)
		p.Color = color
		p.Material = material
		p.Parent = model
		return p
	end
	piece("Stack", Vector3.new(4, 6, 4), Vector3.new(0, 3, 0), Color3.fromRGB(150, 60, 50), Enum.Material.Brick)
	piece("Snow", Vector3.new(4.6, 0.6, 4.6), Vector3.new(0, 6.3, 0), Color3.fromRGB(240, 244, 250), Enum.Material.Snow)
	-- anneau de livraison aux couleurs de l'équipe
	local ring = Instance.new("Part")
	ring.Name = "DeliveryRing"
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.2, Events.Delivery.deliverRadius * 2, Events.Delivery.deliverRadius * 2)
	ring.CFrame = CFrame.new(position + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = plot.slot.color
	ring.Material = Enum.Material.ForceField
	ring.Transparency = 0.3
	ring.Parent = model
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(200, 40)
	gui.StudsOffset = Vector3.new(0, 9, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 160
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.TextColor3 = plot.slot.color
	label.Text = "🎁 " .. teamLabel(plot)
	label.Parent = gui
	gui.Parent = model.PrimaryPart or model:FindFirstChild("Stack")
	model.Parent = parent
	return position
end

local function spawnGift(position: Vector3?, value: number?, delay: number?)
	local giftValue = value or (if rng:NextNumber() < Events.Delivery.goldChance then Events.Delivery.goldValue else 1)
	local ground = position or randomArenaPoint(Events.Delivery.spawnRadius)
	if not position and ground.Magnitude < Config.Arena.captureRadius then
		ground = Vector3.new(Config.Arena.captureRadius + 2, 0, 0)
	end
	local part = giftPart(giftValue)
	part.CFrame = CFrame.new(Vector3.new(ground.X, part.Size.Y / 2 + 0.6, ground.Z)) * CFrame.Angles(0, rng:NextNumber() * math.pi, 0)
	part.Parent = props
	table.insert(gifts, { part = part, value = giftValue, readyAt = clock() + (delay or 0.6) })
	if not position then
		Net.get("Effect"):FireAllClients("crystalFall", part.CFrame.Position, part.Color)
	end
end

local function stopCarrying(player: Player): { value: number, part: BasePart?, position: Vector3 }?
	local gift = carriers[player]
	if not gift then
		return nil
	end
	carriers[player] = nil
	if gift.part then
		gift.part:Destroy()
	end
	player:SetAttribute("CarryingGift", 0)
	return gift
end

local function carry(player: Player, value: number)
	local visual: BasePart? = nil
	local root = CombatService.rootOf(player)
	if root and typeof(root) == "Instance" and root:IsA("BasePart") then
		-- le cadeau flotte au-dessus de la tête du porteur (tout le monde voit qui le porte)
		local part = giftPart(value)
		part.Anchored = false
		part.Size *= 0.8
		part.CFrame = root.CFrame * CFrame.new(0, 4.2, 0)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = part
		weld.Parent = part
		part.Parent = props
		visual = part
	end
	carriers[player] = { value = value, part = visual, position = if root then root.Position else Vector3.zero }
	player:SetAttribute("CarryingGift", value)
end

-- Un porteur éliminé (ou qui quitte l'Arène) lâche son cadeau là où il était : n'importe qui peut le ramasser.
local function dropGift(player: Player, position: Vector3?)
	local gift = stopCarrying(player)
	if gift then
		local ground = clampToArena(position or gift.position)
		spawnGift(Vector3.new(ground.X, 0, ground.Z), gift.value, Events.Delivery.dropDelay)
	end
end

local function tickDelivery()
	local time = clock()
	if time >= nextGift and #gifts < Events.Delivery.maxActive then
		nextGift = time + Events.Delivery.every
		spawnGift()
	end
	-- ramassage
	for index = #gifts, 1, -1 do
		local gift = gifts[index]
		if time < gift.readyAt then
			continue
		end
		local position = gift.part.CFrame.Position
		for player in participants do
			if carriers[player] then
				continue
			end
			local root, humanoid = CombatService.rootOf(player)
			if root and humanoid and humanoid.Health > 0 and (root.Position - position).Magnitude <= Events.Delivery.pickupRadius then
				gift.part:Destroy()
				table.remove(gifts, index)
				carry(player, gift.value)
				notify(player, "Cadeau pris. Porte-le à ta cheminée.", "success")
				break
			end
		end
	end
	-- livraison
	for player, gift in carriers do
		local plot = participants[player]
		local root, humanoid = CombatService.rootOf(player)
		if not plot or player.Parent ~= Players or not root or not humanoid or humanoid.Health <= 0 then
			dropGift(player, if root then root.Position else nil)
			continue
		end
		gift.position = root.Position
		local chimney = chimneys[plot]
		if chimney then
			local offset = root.Position - chimney
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= Events.Delivery.deliverRadius then
				stopCarrying(player)
				local gained = addPoints(plot, gift.value, player)
				DataService.bumpStat(player, "gifts", gift.value)
				Net.get("Effect"):FireClient(player, "crystalPicked", chimney + Vector3.new(0, 6, 0), gained)
				for member in participants do
					if participants[member] == plot and member ~= player then
						notify(member, player.DisplayName .. " livre un cadeau (+" .. gift.value .. ").", "success")
					end
				end
			end
		end
	end
end

-- Pluie de météores ------------------------------------------------------------------------------------

local METEOR_RED = Color3.fromRGB(235, 80, 60)

-- Équipes encore en jeu (au moins un joueur pas éliminé pour de bon).
local function teamsInPlay(): { [any]: boolean }
	local list: { [any]: boolean } = {}
	for player, plot in participants do
		if not out[player] then
			list[plot] = true
		end
	end
	return list
end

local function spawnMeteor()
	local target: Vector3? = nil
	if rng:NextNumber() < Events.Meteors.aimedChance then
		-- vise un joueur encore en jeu, là où il se tient : il faut bouger
		local alive = {}
		for player in participants do
			if not out[player] then
				local root, humanoid = CombatService.rootOf(player)
				if root and humanoid and humanoid.Health > 0 then
					table.insert(alive, root.Position)
				end
			end
		end
		if #alive > 0 then
			target = alive[rng:NextInteger(1, #alive)]
		end
	end
	local ground = clampToArena(target or randomArenaPoint(Events.Meteors.spawnRadius))
	local radius = Events.Meteors.radius
	local part = Instance.new("Part")
	part.Name = "MeteorWarning"
	part.Shape = Enum.PartType.Cylinder
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = Vector3.new(0.12, radius * 2, radius * 2)
	part.CFrame = CFrame.new(ground.X, 0.68, ground.Z) * CFrame.Angles(0, 0, math.rad(90))
	part.Material = Enum.Material.SmoothPlastic
	part.Color = METEOR_RED
	part.Transparency = 0.35
	part.Parent = props
	local impactAt = clock() + Events.Meteors.warnTime
	table.insert(meteors, { part = part, position = Vector3.new(ground.X, 0.6, ground.Z), impactAt = impactAt })
	Net.get("Effect"):FireAllClients("arenaMeteor", Vector3.new(ground.X, 0.6, ground.Z), Events.Meteors.warnTime)
end

local function tickMeteors(dt: number)
	local time = clock()
	if time >= nextMeteor then
		nextMeteor = time + Events.meteorInterval(1 - (endsAt - time) / Events.duration)
		spawnMeteor()
	end
	for index = #meteors, 1, -1 do
		local meteor = meteors[index]
		if time >= meteor.impactAt then
			table.remove(meteors, index)
			meteor.part:Destroy()
			for player in participants do
				if not out[player] then
					local root, humanoid = CombatService.rootOf(player)
					if root and humanoid and humanoid.Health > 0 then
						local offset = root.Position - meteor.position
						if Vector3.new(offset.X, 0, offset.Z).Magnitude <= Events.Meteors.radius and offset.Y < 12 then
							humanoid:TakeDamage(humanoid.MaxHealth * 2) -- le bouclier de départ protège
						end
					end
				end
			end
		end
	end
	-- chaque seconde en jeu rapporte un point à l'équipe (et au joueur encore debout)
	local inPlay = teamsInPlay()
	for plot in inPlay do
		addPoints(plot, dt)
	end
	for player in participants do
		if not out[player] then
			local _, humanoid = CombatService.rootOf(player)
			if humanoid and humanoid.Health > 0 then
				playerPoints[player] = (playerPoints[player] or 0) + dt
			end
		end
	end
	-- fin anticipée : il ne reste qu'une équipe (ou plus personne en défi solo)
	local remaining, total = 0, 0
	for _ in inPlay do
		remaining += 1
	end
	for _ in scores do
		total += 1
	end
	if remaining == 0 or (total >= 2 and remaining <= 1) then
		endsAt = math.min(endsAt, time)
		setAttr("EventEndsAt", endsAt)
	end
end

-- Course au jet pack ----------------------------------------------------------------------------------

local RING_BLUE = Color3.fromRGB(110, 205, 255)

local function spawnRing()
	local config = Events.Rings
	local center = Vector3.zero
	for _ = 1, 8 do
		local ground = randomArenaPoint(config.spawnRadius)
		center = Vector3.new(ground.X, config.minHeight + rng:NextNumber() * (config.maxHeight - config.minHeight), ground.Z)
		local clear = center.Magnitude > 0 and Vector3.new(center.X, 0, center.Z).Magnitude > Config.Arena.captureRadius
		for _, ring in rings do
			if (ring.center - center).Magnitude < config.radius * 4 then
				clear = false
			end
		end
		if clear then
			break
		end
	end
	local gold = rng:NextNumber() < config.goldChance
	local color = if gold then GOLD else RING_BLUE
	local model = Instance.new("Model")
	model.Name = if gold then "GoldRing" else "Ring"
	local frame = CFrame.new(center) * CFrame.Angles(0, rng:NextNumber() * math.pi, 0)
	local segments = 14
	local radius = config.radius
	local length = 2 * math.pi * radius / segments + 0.25
	for i = 1, segments do
		local angle = (i - 0.5) / segments * math.pi * 2
		local offset = Vector3.new(math.cos(angle) * radius, math.sin(angle) * radius, 0)
		local tangent = Vector3.new(-math.sin(angle), math.cos(angle), 0)
		local segment = Instance.new("Part")
		segment.Name = "Segment"
		segment.Anchored = true
		segment.CanCollide = false
		segment.CanQuery = false
		segment.CanTouch = false
		segment.CastShadow = false
		segment.Shape = Enum.PartType.Cylinder
		segment.Size = Vector3.new(length, 0.55, 0.55)
		-- le cylindre est couché le long de son axe X : on l'oriente selon la tangente de l'anneau
		segment.CFrame = frame * CFrame.lookAt(offset, offset + tangent, Vector3.new(0, 0, 1)) * CFrame.Angles(0, math.rad(90), 0)
		segment.Material = Enum.Material.Neon
		segment.Color = color
		segment.Transparency = 0.25
		segment.Parent = model
	end
	local disc = Instance.new("Part")
	disc.Name = "Portal"
	disc.Shape = Enum.PartType.Cylinder
	disc.Anchored = true
	disc.CanCollide = false
	disc.CanQuery = false
	disc.CanTouch = false
	disc.CastShadow = false
	disc.Size = Vector3.new(0.15, radius * 2 - 0.4, radius * 2 - 0.4)
	disc.CFrame = frame * CFrame.Angles(0, math.rad(90), 0)
	disc.Material = Enum.Material.ForceField
	disc.Color = color
	disc.Transparency = 0.45
	disc.Parent = model
	model.PrimaryPart = disc
	model.Parent = props
	table.insert(rings, { model = model, center = center, value = if gold then config.goldValue else 1 })
end

local function tickRings()
	for index = #rings, 1, -1 do
		local ring = rings[index]
		for player, plot in participants do
			local root, humanoid = CombatService.rootOf(player)
			if root and humanoid and humanoid.Health > 0 and (root.Position - ring.center).Magnitude <= Events.Rings.radius then
				local gained = addPoints(plot, ring.value, player)
				ring.model:Destroy()
				table.remove(rings, index)
				Net.get("Effect"):FireClient(player, "crystalPicked", ring.center, gained)
				break
			end
		end
	end
	while #rings < Events.Rings.maxActive do
		spawnRing()
	end
end

-- Préparation / nettoyage de chaque événement ----------------------------------------------------------

local function setupProps(event: Events.Event)
	local folder = Instance.new("Folder")
	folder.Name = "EventProps"
	folder.Parent = arena.model.Parent
	props = folder
	if event.id == "goldflag" then
		flag.model = buildGoldFlag(folder)
		flag.carrier = nil
		flag.cooldownUntil = 0
		dropFlag(Vector3.new(Config.Arena.captureRadius + 4, 0, 0))
		flag.cooldownUntil = 0
	elseif event.id == "crystals" then
		crystals = {}
		nextCrystal = 0
	elseif event.id == "zone" then
		local part = Instance.new("Part")
		part.Name = "Zone"
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(12, Events.Zone.radius * 2, Events.Zone.radius * 2)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Material = Enum.Material.ForceField
		part.Transparency = 0.2
		part.Color = Color3.fromRGB(235, 235, 240)
		part.Parent = folder
		zone.part = part
		moveZone()
	elseif event.id == "delivery" then
		gifts = {}
		carriers = {}
		chimneys = {}
		nextGift = 0
		local built: { [any]: boolean } = {}
		for _, plot in participants do
			if not built[plot] then
				built[plot] = true
				chimneys[plot] = buildChimney(folder, plot)
			end
		end
	elseif event.id == "meteors" then
		meteors = {}
		nextMeteor = clock() + Events.startShield -- premier météore à la fin du bouclier de départ
	elseif event.id == "rings" then
		rings = {}
		tickRings()
	end
end

local function clearProps()
	if flag.carrier then
		dropFlag(flag.position)
	end
	flag.model = nil
	crystals = {}
	zone.part = nil
	for player in carriers do
		stopCarrying(player)
	end
	gifts = {}
	carriers = {}
	chimneys = {}
	meteors = {}
	rings = {}
	if props then
		props:Destroy()
		props = nil
	end
	setAttr("EventInfo", "")
end

-- Champions ------------------------------------------------------------------------------------------------

-- Met à jour le bonus des bases (une base est championne si un de ses membres l'est).
function EventService.refreshChampions()
	for _, plot in PlotService.getPlots() do
		local isChampion = false
		for _, member in plot.members do
			if champions[member.UserId] then
				isChampion = true
			end
		end
		isChampion = isChampion and plot.base ~= nil and plot.status == "active"
		if (plot.champion == true) ~= isChampion then
			plot.champion = isChampion
			BaseService.refreshStats(plot)
		end
	end
end

-- Titre des champions (pour TitleService).
function EventService.titleOf(player: Player): (string?, Color3?)
	if champions[player.UserId] and championEvent then
		return championEvent.title, GOLD
	end
	return nil, nil
end

-- Déroulé ----------------------------------------------------------------------------------------------

local function publishScores()
	local byId = {}
	for plot, score in scores do
		byId[plot.id] = math.floor(score)
	end
	local text = Events.encodeScores(byId)
	if text ~= lastScores then
		lastScores = text
		setAttr("EventScores", text)
	end
end

local function setPhase(name: string)
	phase = name
	setAttr("EventPhase", name)
	setAttr("EventId", if current then current.id else "")
	setAttr("EventStartsAt", startsAt)
	setAttr("EventEndsAt", endsAt)
	setAttr("EventNextAt", nextAt)
end

local function scheduleNext()
	nextAt = Events.nextStart(clock())
	if nextAt - clock() < Events.warning + 5 then
		nextAt += Events.interval -- trop proche : on saute ce créneau
	end
end

-- Règles du mini-jeu pour un joueur ------------------------------------------------------------------

-- Équipement d'Arène : les armes du mini-jeu, sans armure, jet pack si le mini-jeu en donne un.
local function loadoutFor(event: Events.Event): CombatService.Loadout
	local weapons: { [string]: boolean } = {}
	for _, id in event.weapons do
		weapons[id] = true
	end
	return { weapons = weapons, armor = false, jetpack = event.jetpack == true }
end

local function refreshGear(player: Player)
	local ok, err = pcall(WeaponService.syncPlayer, player)
	if not ok then
		warn("[EventService] " .. tostring(err))
	end
	if PlayerService and PlayerService.applyMovement then
		pcall(PlayerService.applyMovement, player)
	end
end

-- Équipement d'Arène, déplacements égaux et Vengeance en pause.
local function equip(player: Player)
	CombatService.setRevengePaused(player, true)
	player:SetAttribute("JetpackCeiling", if current and current.jetpack then Events.Rings.ceiling else nil)
	refreshGear(player)
end

-- Retour à l'équipement de la base (après le changement de phase ou une sortie du mini-jeu).
local function unequip(player: Player)
	CombatService.setRevengePaused(player, false)
	player:SetAttribute("JetpackCeiling", nil)
	refreshGear(player)
end

-- Fait entrer un joueur dans le mini-jeu, pour son équipe.
local function enter(player: Player, plot: any)
	participants[player] = plot
	scores[plot] = scores[plot] or 0
	RaidService.returnLoot(player, "événement de l'Arène")
	DataService.bumpStat(player, "events")
end

local function resetAttributes()
	setAttr("EventSolo", 0)
	setAttr("EventRush", false)
	setAttr("EventResult", "")
	setAttr("EventMVP", "")
	setAttr("EventMVPScore", 0)
end

-- Annonce un événement (dans `delay` secondes). `eventId` optionnel (sinon tirage).
-- Avec une seule équipe active, le tirage se fait parmi les mini-jeux jouables en défi solo.
function EventService.announce(eventId: string?, delay: number?)
	if phase ~= "idle" then
		return false
	end
	local expectSolo = #activeTeams() == 1
	current = if eventId and Events.ById[eventId]
		then Events.ById[eventId]
		else Events.pick(lastId, rng:NextNumber(), EventService.seasonId(), expectSolo)
	local event = current :: Events.Event
	local target = if expectSolo and event.soloTarget then event.soloTarget else 0
	startsAt = clock() + (delay or Events.warning)
	endsAt = startsAt + Events.duration
	nextAt = startsAt
	resetAttributes()
	setAttr("EventSolo", target)
	setPhase("announce")
	local seconds = math.floor(startsAt - clock() + 0.5)
	for _, player in Players:GetPlayers() do
		if target > 0 then
			notify(player, "Défi solo dans " .. seconds .. " s : " .. event.name .. ".", "info")
		else
			notify(player, event.name .. " dans " .. seconds .. " s, à l'Arène.", "info")
		end
	end
	Net.get("Effect"):FireAllClients("eventAnnounce", event.id, startsAt, target)
	return true
end

local function start()
	local event = current :: Events.Event
	local teams = activeTeams()
	soloTarget = nil
	local cancel = #teams == 0
	if not cancel and #teams < Events.minTeams then
		if #teams == 1 and event.soloTarget then
			soloTarget = event.soloTarget -- défi solo
		elseif not RunService:IsStudio() then
			cancel = true -- (dans Roblox Studio, un duel se teste aussi avec une seule équipe)
		end
	end
	if cancel then
		for _, player in Players:GetPlayers() do
			notify(player, event.name .. " annulé, pas assez d'équipes.", "info")
		end
		current = nil
		resetAttributes()
		scheduleNext()
		setPhase("idle")
		return
	end
	participants = {}
	scores = {}
	lastScores = ""
	playerPoints = {}
	lives = {}
	out = {}
	rushAnnounced = false
	kit = loadoutFor(event)
	for _, player in Players:GetPlayers() do
		local plot = CombatService.teamOf(player)
		if plot and plot.base and EventService.isActive(player) then
			enter(player, plot)
		end
	end
	refreshTeams()
	if event.survival then
		for player, plot in participants do
			lives[player] = Events.livesFor(teamSize(plot), hasDuo)
		end
	end
	-- les spectateurs restés dans l'Arène en sortent avant la fermeture du dôme
	for _, player in Players:GetPlayers() do
		local root = CombatService.rootOf(player)
		if not participants[player] and root and Vector3.new(root.Position.X, 0, root.Position.Z).Magnitude < Config.Arena.radius + 6 then
			PlotService.teleportToHub(player)
		end
	end
	dome = buildDome()
	ArenaService.paused = true
	endsAt = clock() + Events.duration
	setupProps(event)
	setAttr("EventSolo", soloTarget or 0)
	setAttr("EventRush", false)
	setPhase("running")
	publishScores()
	for player, plot in participants do
		equip(player)
		placeInArena(player)
		shield(player)
		notify(player, event.name .. ". " .. event.description, "success")
		if soloTarget then
			notify(player, "Défi solo : atteins " .. soloTarget .. " " .. event.scoreUnit .. ".", "info")
		elseif hasDuo and teamSize(plot) == 1 then
			notify(player, if event.survival then "Seul face à un duo : tu as 2 vies." else "Seul face à un duo : tes points comptent ×1,5.", "info")
		end
	end
	for _, player in Players:GetPlayers() do
		if not participants[player] then
			if CombatService.teamOf(player) and not event.survival then
				notify(player, event.name .. " a commencé. Bouge pour rejoindre l'Arène.", "info")
			else
				notify(player, event.name .. " a commencé. Prends une base pour jouer au prochain.", "info")
			end
		end
	end
	Net.get("Effect"):FireAllClients("eventStart", event.id, endsAt, soloTarget or 0)
end

-- Meilleur joueur du mini-jeu (nom affiché, points arrondis).
local function bestPlayer(): (string?, number)
	local byName: { [string]: number } = {}
	for player, points in playerPoints do
		if player.Parent == Players and participants[player] then
			byName[player.DisplayName] = math.floor(points)
		end
	end
	return Events.mvp(byName)
end

local function finish()
	local event = current :: Events.Event
	-- les points des équipes qui ne sont plus là ne comptent pas ; scores arrondis comme à l'écran
	-- (en survie, le classement garde les fractions de seconde : le dernier debout gagne)
	local raw: { [any]: number } = {}
	for plot, score in scores do
		if plot.base and plot.status == "active" then
			raw[plot] = score
			scores[plot] = math.floor(score)
		else
			scores[plot] = nil
		end
	end
	publishScores()
	local byId = {}
	for plot, score in scores do
		byId[plot.id] = math.floor(score)
	end
	local encoded = Events.encodeScores(byId)
	local mvpName, mvpScore = bestPlayer()
	setAttr("EventMVP", mvpName or "")
	setAttr("EventMVPScore", mvpScore)

	-- Défi solo : score cible, récompense plus petite, pas de champion
	local target = soloTarget
	if target then
		local plot = next(scores)
		local score = if plot then scores[plot] else 0
		local success = score >= target
		if plot then
			local minutes = if success then Events.SoloReward.minutes else Events.participationMinutes
			local minimum = if success then Events.SoloReward.minimum else Events.participationMinimum
			local amount = math.max(minimum, math.floor((plot.incomePerSec or 0) * minutes * 60))
			plot.base.credits += amount
			BaseService.refreshStats(plot)
			for _, member in plot.members do
				if success then
					notify(member, "Défi réussi. +" .. Format.credits(amount) .. ".", "success")
				else
					notify(member, "Défi raté (" .. score .. "/" .. target .. "). Participation : +" .. Format.credits(amount) .. ".", "info")
				end
			end
		end
		setAttr("EventResult", (if success then "Défi réussi · " else "Défi raté · ") .. score .. " / " .. target)
		Net.get("Effect"):FireAllClients("eventEnd", event.id, "", encoded, {
			solo = target,
			score = score,
			success = success,
			mvp = mvpName,
			mvpScore = mvpScore,
		})
		clearProps()
		resultsEnd = clock() + Events.resultsTime
		setPhase("results")
		return
	end

	local winners = Events.winners(if event.survival then raw else scores)
	champions = {}
	championEvent = if #winners > 0 then event else nil
	local names = {}
	local isWinner: { [any]: boolean } = {}
	for _, plot in winners do
		isWinner[plot] = true
		table.insert(names, teamLabel(plot))
		-- le titre va aux joueurs qui ont joué (pas à un coéquipier resté absent)
		for member, team in participants do
			if team == plot and member.Parent == Players then
				champions[member.UserId] = true
				DataService.bumpStat(member, "eventWins")
			end
		end
	end
	-- récompenses
	for plot in scores do
		local minutes = if isWinner[plot] then Events.winnerMinutes else Events.participationMinutes
		local minimum = if isWinner[plot] then Events.winnerMinimum else Events.participationMinimum
		local amount = math.max(minimum, math.floor((plot.incomePerSec or 0) * minutes * 60))
		plot.base.credits += amount
		BaseService.refreshStats(plot)
		for _, member in plot.members do
			if isWinner[plot] then
				notify(member, "Gagné. +" .. Format.credits(amount) .. " et +" .. math.floor((Events.championBonus - 1) * 100 + 0.5) .. " % jusqu'au prochain.", "success")
			else
				notify(member, "Participation : +" .. Format.credits(amount) .. ".", "info")
			end
		end
	end
	local winnerText = if #names > 0 then table.concat(names, " & ") else ""
	setAttr("ChampionEventId", if championEvent then event.id else "")
	setAttr("ChampionNames", winnerText)
	setAttr("EventResult", if #names == 0 then "Aucun gagnant" else winnerText .. " " .. (if #names > 1 then "gagnent" else "gagne"))
	EventService.refreshChampions()
	for _, player in Players:GetPlayers() do
		if #names == 0 then
			notify(player, event.name .. " fini, personne n'a marqué.", "info")
		elseif not participants[player] then
			notify(player, winnerText .. " " .. (if #names > 1 then "gagnent" else "gagne") .. " " .. event.name .. ".", "info")
		end
	end
	Net.get("Effect"):FireAllClients("eventEnd", event.id, winnerText, encoded, { mvp = mvpName, mvpScore = mvpScore })
	clearProps()
	resultsEnd = clock() + Events.resultsTime
	setPhase("results")
end

local function cleanup()
	if dome then
		dome:Destroy()
		dome = nil
	end
	ArenaService.paused = false
	local leaving = participants
	participants = {}
	scores = {}
	playerPoints = {}
	lives = {}
	out = {}
	kit = nil
	soloTarget = nil
	hasDuo = false
	rushAnnounced = false
	lastId = if current then current.id else lastId
	current = nil
	scheduleNext()
	setAttr("EventSolo", 0)
	setAttr("EventRush", false)
	setPhase("idle")
	for player in leaving do
		if player.Parent == Players then
			unequip(player)
			local plot = PlotService.getPlot(player)
			if plot and plot.status == "active" then
				PlotService.teleportToPlot(player, plot)
			else
				PlotService.teleportToHub(player)
			end
		end
	end
end

-- Garde les participants dans l'Arène, suit les changements d'équipe et fait entrer les retardataires.
local function tickParticipants()
	local changed = false
	for player, plot in participants do
		local team = CombatService.teamOf(player)
		if player.Parent ~= Players or not team then
			participants[player] = nil
			lives[player] = nil
			out[player] = nil
			changed = true
			if player.Parent == Players then
				unequip(player)
				PlotService.teleportToHub(player)
			end
			continue
		end
		if team ~= plot then
			participants[player] = team
			scores[team] = scores[team] or 0
			changed = true
		end
		if out[player] then
			continue -- éliminé pour de bon : il regarde la fin depuis sa base
		end
		local root, humanoid = CombatService.rootOf(player)
		if root and humanoid and humanoid.Health > 0 then
			local flat = Vector3.new(root.Position.X, 0, root.Position.Z).Magnitude
			if flat > Config.Arena.radius + 2 or root.Position.Y < -20 then
				placeInArena(player)
			end
		end
	end
	-- un joueur qui revient (ou qui arrive) rejoint son équipe, s'il reste assez de temps
	local event = current
	if event and not event.survival and endsAt - clock() >= Events.lateJoinMinimum then
		for _, player in Players:GetPlayers() do
			if not participants[player] and EventService.isActive(player) then
				local team = CombatService.teamOf(player)
				-- (en défi solo, seule l'équipe du défi peut entrer)
				if team and team.base and (scores[team] ~= nil or not soloTarget) then
					enter(player, team)
					changed = true
					equip(player)
					placeInArena(player)
					shield(player)
					notify(player, "Tu rejoins " .. event.name .. ". " .. event.description, "success")
				end
			end
		end
	end
	if changed then
		refreshTeams()
	end
end

function EventService.step(dt: number)
	local time = clock()
	trackActivity()
	if phase == "idle" then
		if time >= nextAt - Events.warning then
			EventService.announce(nil, math.max(1, nextAt - time))
		end
	elseif phase == "announce" then
		if time >= startsAt then
			start()
		end
	elseif phase == "running" then
		tickParticipants()
		local event = current :: Events.Event
		if event.id == "goldflag" then
			tickGoldFlag(dt)
		elseif event.id == "crystals" then
			tickCrystals()
		elseif event.id == "zone" then
			tickZone(dt)
		elseif event.id == "delivery" then
			tickDelivery()
		elseif event.id == "meteors" then
			tickMeteors(dt)
		elseif event.id == "rings" then
			tickRings()
		end
		-- dernières secondes : points doublés
		if not rushAnnounced and Events.isRush(event, endsAt - time) then
			rushAnnounced = true
			setAttr("EventRush", true)
			for player in participants do
				notify(player, "Dernières secondes : points ×2.", "info")
			end
			Net.get("Effect"):FireAllClients("eventRush", event.id)
		end
		publishScores()
		if time >= endsAt then
			finish()
		end
	elseif phase == "results" then
		if time >= resultsEnd then
			cleanup()
		end
	end
end

-- Éliminations : points de la Mêlée, objets lâchés, vies de la Pluie de météores.
local function onDeath(victim: Player, killer: Player?)
	if phase ~= "running" or not current then
		return
	end
	if current.id == "melee" and killer and participants[killer] and participants[victim] and participants[killer] ~= participants[victim] then
		addPoints(participants[killer], Events.Melee.pointsPerKill, killer)
		publishScores()
	end
	if current.id == "delivery" and carriers[victim] then
		local root = CombatService.rootOf(victim)
		dropGift(victim, if root then root.Position else nil)
		for player in participants do
			notify(player, victim.DisplayName .. " a lâché son cadeau.", "info")
		end
	end
	if current.id == "goldflag" and flag.carrier == victim then
		local root = CombatService.rootOf(victim)
		dropFlag(if root then root.Position else flag.position)
		for player in participants do
			notify(player, victim.DisplayName .. " a lâché le drapeau d'or.", "info")
		end
	end
	if current.survival and participants[victim] and not out[victim] then
		lives[victim] = (lives[victim] or 1) - 1
		if lives[victim] <= 0 then
			out[victim] = true -- il réapparaît dans sa base (spawnOverride ne le renvoie plus dans l'Arène)
			notify(victim, "Touché. Tu es éliminé, regarde la fin depuis ta base.", "error")
			for player in participants do
				if player ~= victim and not out[player] then
					notify(player, victim.DisplayName .. " est éliminé.", "info")
				end
			end
		else
			notify(victim, "Touché. Il te reste " .. lives[victim] .. " vie.", "info")
		end
	end
end
EventService.onDeath = onDeath

function EventService.init(deps: { BaseService: any, PlotService: any, ArenaService: any, RaidService: any, PlayerService: any, TravelService: any, TitleService: any, notify: any, arena: any })
	BaseService = deps.BaseService
	PlotService = deps.PlotService
	ArenaService = deps.ArenaService
	RaidService = deps.RaidService
	PlayerService = deps.PlayerService
	notify = deps.notify
	arena = deps.arena

	-- règles des autres services pendant un événement
	deps.PlayerService.spawnOverride = function(player: Player): CFrame?
		if EventService.isParticipant(player) then
			task.defer(shield, player)
			return EventService.spawnCFrame(player)
		end
		return nil
	end
	RaidService.blockReason = function(): string?
		return if phase == "running" then "Pas de pillage pendant un événement." else nil
	end
	deps.TravelService.blockReason = function(player: Player): string?
		return if EventService.isParticipant(player) then "Tu ne peux pas quitter l'Arène maintenant." else nil
	end
	-- équité : le même équipement et les mêmes déplacements pour tous dans l'Arène
	CombatService.loadoutOverride = function(player: Player): CombatService.Loadout?
		return if kit and inEvent(player) then kit else nil
	end
	deps.PlayerService.equalMovement = function(player: Player): boolean
		return inEvent(player)
	end
	-- activité des joueurs (les absents ne sont pas emmenés dans l'Arène)
	Net.get("Activity").OnServerEvent:Connect(function(player)
		if RateLimiter.allow(player, "Activity", 4) then
			EventService.markActive(player)
		end
	end)
	deps.TitleService.addProvider(EventService.titleOf)
	CombatService.onDeath(onDeath)
	PlotService.onPlayerPlotChanged(function()
		task.defer(EventService.refreshChampions)
	end)

	Net.get("EventAdmin").OnServerEvent:Connect(function(player, action, eventId)
		if not RateLimiter.allow(player, "EventAdmin", 2) or player:GetAttribute("IsAdmin") ~= true then
			return
		end
		if action == "start" then
			if EventService.announce(if typeof(eventId) == "string" then eventId else nil, 10) then
				notify(player, "Événement lancé dans 10 s.", "success")
			else
				notify(player, "Un événement est déjà en cours.", "error")
			end
		end
	end)

	scheduleNext()
	resetAttributes()
	setPhase("idle")
	setAttr("EventScores", "")
	setAttr("EventInfo", "")
	setAttr("ChampionEventId", "")
	setAttr("ChampionNames", "")
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(EventService.step, TICK)
			if not ok then
				warn("[EventService] " .. tostring(err))
			end
		end
	end)
end

return EventService
