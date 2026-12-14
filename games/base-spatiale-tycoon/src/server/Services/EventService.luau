--[[
	EventService — événements de l'Arène toutes les 30 minutes (règles : shared/Events.luau).

	Phases : idle → announce (60 s) → running (3 min) → results (8 s) → idle.
	Pendant « running » :
	  - les joueurs qui ont une base (les participants) sont dans l'Arène, fermée par un dôme d'énergie ;
	  - un participant éliminé réapparaît dans l'Arène (PlayerService.spawnOverride) ;
	  - pas de pillage (RaidService.blockReason), pas de téléportation (TravelService.blockReason),
	    et le drapeau de l'Arène est figé (ArenaService.paused).
	À la fin : l'équipe au meilleur score devient championne jusqu'au prochain événement
	(bonus de revenus Events.championBonus + titre au-dessus de la tête), et tous les participants
	reçoivent des crédits.

	État répliqué sur Workspace.World.Arena :
	  EventPhase, EventId, EventStartsAt, EventEndsAt, EventNextAt (heure serveur), EventScores
	  ("plotId:score,..."), EventInfo (porteur du drapeau d'or...), ChampionEventId, ChampionNames.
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

local EventService = {}

local TICK = 0.2
local GOLD = Color3.fromRGB(255, 200, 60)
local DOME_COLOR = Color3.fromRGB(90, 200, 255)

local BaseService
local PlotService
local ArenaService
local RaidService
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

-- état propre à chaque événement
local flag: { model: Model?, carrier: Player?, position: Vector3, cooldownUntil: number, weld: WeldConstraint?, offsets: { [BasePart]: CFrame } } = {
	position = Vector3.zero,
	cooldownUntil = 0,
	offsets = {},
}
local crystals: { { part: BasePart, value: number, readyAt: number } } = {}
local nextCrystal = 0
local zone: { part: BasePart?, center: Vector3, moveAt: number } = { center = Vector3.zero, moveAt = 0 }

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
	return phase == "running" and participants[player] ~= nil
end

function EventService.scoreOf(plot: any): number
	return scores[plot] or 0
end

-- État interne utile aux tests (position du drapeau d'or, centre de la zone, cristaux).
function EventService.debugState(): { flagPosition: Vector3, flagCarrier: Player?, zoneCenter: Vector3, crystals: number }
	return { flagPosition = flag.position, flagCarrier = flag.carrier, zoneCenter = zone.center, crystals = #crystals }
end

function EventService.isChampion(player: Player): boolean
	return champions[player.UserId] == true
end

-- Équipes qui peuvent participer (base active, au moins un membre connecté).
local function activeTeams(): { any }
	local list = {}
	for _, plot in PlotService.getPlots() do
		if plot.base and plot.status == "active" and #plot.members > 0 then
			table.insert(list, plot)
		end
	end
	return list
end

local function minTeams(): number
	return if RunService:IsStudio() then 1 else Events.minTeams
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
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = GOLD
	label.Text = "🏴 DRAPEAU D'OR"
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
	setAttr("EventInfo", "🏴 " .. player.DisplayName .. " porte le drapeau d'or")
	for other in participants do
		notify(other, "🏴 " .. player.DisplayName .. " (" .. teamLabel(participants[player]) .. ") a pris le drapeau d'or !", if participants[other] == participants[player] then "success" else "info")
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
		scores[plot] = (scores[plot] or 0) + dt * Events.GoldFlag.pointsPerSecond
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
				scores[plot] = (scores[plot] or 0) + crystal.value
				crystal.part:Destroy()
				table.remove(crystals, index)
				Net.get("Effect"):FireClient(player, "crystalPicked", position, crystal.value)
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
	setAttr("EventInfo", "🎯 La zone s'est déplacée !")
end

local function tickZone(dt: number)
	if clock() >= zone.moveAt then
		moveZone()
	end
	local inside: { [any]: boolean } = {}
	local teams = 0
	for player, plot in participants do
		local root, humanoid = CombatService.rootOf(player)
		if root and humanoid and humanoid.Health > 0 then
			local offset = root.Position - zone.center
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= Events.Zone.radius and offset.Y < 14 then
				if not inside[plot] then
					teams += 1
				end
				inside[plot] = true
			end
		end
	end
	local part = zone.part
	if teams == 1 then
		local plot = next(inside)
		scores[plot] = (scores[plot] or 0) + dt * Events.Zone.pointsPerSecond
		if part then
			part.Color = plot.slot.color
		end
	elseif part then
		part.Color = if teams > 1 then Color3.fromRGB(255, 70, 70) else Color3.fromRGB(235, 235, 240)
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
	end
end

local function clearProps()
	if flag.carrier then
		dropFlag(flag.position)
	end
	flag.model = nil
	crystals = {}
	zone.part = nil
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

-- Annonce un événement (dans `delay` secondes). `eventId` optionnel (sinon tirage).
function EventService.announce(eventId: string?, delay: number?)
	if phase ~= "idle" then
		return false
	end
	current = if eventId and Events.ById[eventId] then Events.ById[eventId] else Events.pick(lastId, rng:NextNumber())
	local event = current :: Events.Event
	startsAt = clock() + (delay or Events.warning)
	endsAt = startsAt + Events.duration
	nextAt = startsAt
	setPhase("announce")
	local seconds = math.floor(startsAt - clock() + 0.5)
	for _, player in Players:GetPlayers() do
		notify(player, "📣 Dans " .. seconds .. " s : " .. event.icon .. " " .. event.name .. " dans l'Arène ! Toutes les équipes y seront téléportées.", "info")
	end
	Net.get("Effect"):FireAllClients("eventAnnounce", event.id, startsAt)
	return true
end

local function start()
	local event = current :: Events.Event
	local teams = activeTeams()
	if #teams < minTeams() then
		for _, player in Players:GetPlayers() do
			notify(player, "⏭️ " .. event.name .. " annulé : il faut au moins " .. minTeams() .. " équipes connectées.", "info")
		end
		current = nil
		scheduleNext()
		setPhase("idle")
		return
	end
	participants = {}
	scores = {}
	lastScores = ""
	for _, player in Players:GetPlayers() do
		local plot = CombatService.teamOf(player)
		if plot then
			participants[player] = plot
			scores[plot] = 0
			RaidService.returnLoot(player, "événement de l'Arène")
			local profile = DataService.getProfile(player)
			if profile then
				profile.Data.stats.events = (profile.Data.stats.events or 0) + 1
			end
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
	setupProps(event)
	endsAt = clock() + Events.duration
	setPhase("running")
	publishScores()
	for player in participants do
		placeInArena(player)
		shield(player)
		notify(player, event.icon .. " " .. event.name .. " ! " .. event.description, "success")
	end
	for _, player in Players:GetPlayers() do
		if not participants[player] then
			notify(player, event.icon .. " " .. event.name .. " a commencé ! Revendique une base pour participer au prochain événement.", "info")
		end
	end
	Net.get("Effect"):FireAllClients("eventStart", event.id, endsAt)
end

local function finish()
	local event = current :: Events.Event
	-- les points des équipes qui ne sont plus là ne comptent pas ; scores arrondis comme à l'écran
	for plot, score in scores do
		if plot.base and plot.status == "active" then
			scores[plot] = math.floor(score)
		else
			scores[plot] = nil
		end
	end
	publishScores()
	local winners = Events.winners(scores)
	champions = {}
	championEvent = if #winners > 0 then event else nil
	local names = {}
	local isWinner: { [any]: boolean } = {}
	for _, plot in winners do
		isWinner[plot] = true
		table.insert(names, teamLabel(plot))
		for _, member in plot.members do
			champions[member.UserId] = true
			local profile = DataService.getProfile(member)
			if profile then
				profile.Data.stats.eventWins = (profile.Data.stats.eventWins or 0) + 1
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
				notify(member, "🏆 Victoire ! +" .. Format.credits(amount) .. ", +" .. math.floor((Events.championBonus - 1) * 100 + 0.5) .. " % de revenus et le titre « " .. event.title .. " » jusqu'au prochain événement !", "success")
			else
				notify(member, "Merci d'avoir participé : +" .. Format.credits(amount) .. " pour ta base.", "info")
			end
		end
	end
	local winnerText = if #names > 0 then table.concat(names, " & ") else ""
	setAttr("ChampionEventId", if championEvent then event.id else "")
	setAttr("ChampionNames", winnerText)
	EventService.refreshChampions()
	for _, player in Players:GetPlayers() do
		if #names == 0 then
			notify(player, event.icon .. " " .. event.name .. " terminé : personne n'a marqué de point.", "info")
		elseif not participants[player] then
			notify(player, "🏆 " .. winnerText .. " " .. (if #names > 1 then "remportent" else "remporte") .. " « " .. event.name .. " » !", "info")
		end
	end
	Net.get("Effect"):FireAllClients("eventEnd", event.id, winnerText, Events.encodeScores((function()
		local byId = {}
		for plot, score in scores do
			byId[plot.id] = math.floor(score)
		end
		return byId
	end)()))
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
	for player in participants do
		if player.Parent == Players then
			local plot = PlotService.getPlot(player)
			if plot and plot.status == "active" then
				PlotService.teleportToPlot(player, plot)
			else
				PlotService.teleportToHub(player)
			end
		end
	end
	participants = {}
	scores = {}
	lastId = if current then current.id else lastId
	current = nil
	scheduleNext()
	setPhase("idle")
end

-- Garde les participants dans l'Arène et suit les changements d'équipe.
local function tickParticipants()
	for player, plot in participants do
		local team = CombatService.teamOf(player)
		if player.Parent ~= Players or not team then
			participants[player] = nil
			if player.Parent == Players then
				PlotService.teleportToHub(player)
			end
			continue
		end
		if team ~= plot then
			participants[player] = team
			scores[team] = scores[team] or 0
		end
		local root, humanoid = CombatService.rootOf(player)
		if root and humanoid and humanoid.Health > 0 then
			local flat = Vector3.new(root.Position.X, 0, root.Position.Z).Magnitude
			if flat > Config.Arena.radius + 2 or root.Position.Y < -20 then
				placeInArena(player)
			end
		end
	end
end

function EventService.step(dt: number)
	local time = clock()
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

-- Mêlée : une élimination entre deux équipes rapporte un point au tueur.
local function onDeath(victim: Player, killer: Player?)
	if phase ~= "running" or not current then
		return
	end
	if current.id == "melee" and killer and participants[killer] and participants[victim] and participants[killer] ~= participants[victim] then
		local plot = participants[killer]
		scores[plot] = (scores[plot] or 0) + Events.Melee.pointsPerKill
		publishScores()
	end
	if current.id == "goldflag" and flag.carrier == victim then
		local root = CombatService.rootOf(victim)
		dropFlag(if root then root.Position else flag.position)
		for player in participants do
			notify(player, "🏴 " .. victim.DisplayName .. " a lâché le drapeau d'or !", "info")
		end
	end
end
EventService.onDeath = onDeath

function EventService.init(deps: { BaseService: any, PlotService: any, ArenaService: any, RaidService: any, PlayerService: any, TravelService: any, TitleService: any, notify: any, arena: any })
	BaseService = deps.BaseService
	PlotService = deps.PlotService
	ArenaService = deps.ArenaService
	RaidService = deps.RaidService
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
		return if phase == "running" then "Pas de pillage pendant un événement de l'Arène !" else nil
	end
	deps.TravelService.blockReason = function(player: Player): string?
		return if EventService.isParticipant(player) then "Impossible de quitter l'Arène pendant l'événement !" else nil
	end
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
