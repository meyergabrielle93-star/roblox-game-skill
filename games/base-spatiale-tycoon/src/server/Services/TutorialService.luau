--[[
	TutorialService — le tutoriel des nouveaux joueurs, sur une STATION D'ENTRAÎNEMENT privée.

	Chaque nouveau joueur reçoit sa propre station, en orbite loin de la carte (voir shared/Tutorial.luau) :
	même tapis, même coffre-fort, mêmes machines et mêmes prix que dans sa future base, mais des crédits
	d'entraînement qui tombent 5 fois plus vite. NOVA (l'IA de la station) le guide étape par étape.

	À la 5e construction : diplôme. La station est démontée, le joueur arrive à la station d'apparition
	de la vraie carte, et sa PRIME DE DIPLÔME (de quoi reconstruire ses 5 constructions + son scientifique)
	l'attend dans la première base qu'il revendique (récompense en attente, voir RewardService).

	Client -> serveur (remote "Tutorial") :
	  "continue"  passer le message d'accueil
	  "skip"      passer le tutoriel (sans prime)
	  "graduate"  atterrir sur la planète après le diplôme
	  "restart"   refaire le tutoriel (depuis les réglages, sans nouvelle prime)
	Attributs du joueur : TutorialStep ("" hors tutoriel), TutorialCredits, TutorialVault,
	TutorialStation (nom du modèle de la station), TutorialScientist (scientifique du paquet).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Format = require(Shared.Format)
local Items = require(Shared.Items)
local Net = require(Shared.Net)
local Research = require(Shared.Research)
local Tutorial = require(Shared.Tutorial)

local DataService = require(script.Parent.DataService)
local ModelLibrary = require(script.Parent.ModelLibrary)
local PreviewModels = require(script.Parent.PreviewModels)
local ProductionService = require(script.Parent.ProductionService)
local RateLimiter = require(script.Parent.RateLimiter)
local WorldBuilder = require(script.Parent.WorldBuilder)

local TutorialService = {}

local STATION_COLOR = Color3.fromRGB(120, 170, 255)
local AFFORDABLE = Color3.fromRGB(80, 205, 125)
local TOO_EXPENSIVE = Color3.fromRGB(175, 75, 70)

type Session = {
	player: Player,
	index: number,
	origin: CFrame,
	model: Model,
	plot: any, -- « base » minimale pour ProductionService (tapis, foreuses, coffre)
	step: string,
	wallet: number,
	vault: number,
	owned: { [string]: boolean },
	pads: { [string]: BasePart },
	vaultInfo: ModelLibrary.Vault,
	packPrompt: ProximityPrompt,
	drone: Model?,
	scientist: string?,
	lastWarning: number,
}

-- Branche un événement Roblox (remplaçable par les tests, où les vraies pièces n'ont pas d'événements).
function TutorialService.connect(owner: Instance, eventName: string, callback: (...any) -> ())
	((owner :: any)[eventName] :: RBXScriptSignal):Connect(callback)
end

local sessions: { [Player]: Session } = {}
local usedStations: { [number]: Player } = {}
local folder: Folder
local deps: { PlotService: any, RewardService: any, ResearchService: any, notify: (Player, string, string?) -> () }

local function notify(player: Player, text: string, kind: string?)
	if deps and deps.notify then
		deps.notify(player, text, kind)
	end
end

-- Construction de la station ----------------------------------------------------------------------------

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

local function billboard(parent: Instance, text: string, size: Vector2, offset: number, color: Color3?): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(size.X, size.Y)
	gui.StudsOffsetWorldSpace = Vector3.new(0, offset, 0)
	gui.MaxDistance = 120
	gui.LightInfluence = 0
	gui.Parent = parent
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.TextColor3 = color or Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.2
	label.TextStrokeColor3 = Color3.fromRGB(47, 38, 84)
	label.Text = text
	label.Parent = gui
	return label
end

-- Plateforme vitrée en orbite : sol, garde-corps, coque, panneau, NOVA, présentoir du paquet.
function TutorialService.buildStation(parent: Instance, origin: CFrame, name: string): (Model, { [string]: any })
	local s = Tutorial.Stations
	local f = s.floor
	local model = Instance.new("Model")
	model.Name = name
	local static = Instance.new("Folder")
	static.Name = "Static"
	static.Parent = model
	local padsFolder = Instance.new("Folder")
	padsFolder.Name = "Pads"
	padsFolder.Parent = model
	local buildings = Instance.new("Folder")
	buildings.Name = "Buildings"
	buildings.Parent = model
	local drops = Instance.new("Folder")
	drops.Name = "Drops"
	drops.Parent = model

	local width, depth = f.x2 - f.x1, f.z2 - f.z1
	local cx, cz = (f.x1 + f.x2) / 2, (f.z1 + f.z2) / 2
	local floor = part(static, {
		Name = "Floor",
		Size = Vector3.new(width, 1, depth),
		CFrame = origin * CFrame.new(cx, -0.5, cz),
		Color = Color3.fromRGB(150, 158, 176),
		Material = Enum.Material.DiamondPlate,
	})
	model.PrimaryPart = floor
	-- coque sous la plateforme et anneau lumineux
	part(static, {
		Name = "Hull",
		Size = Vector3.new(width - 10, 6, depth - 10),
		CFrame = origin * CFrame.new(cx, -4, cz),
		Color = Color3.fromRGB(96, 104, 122),
		Material = Enum.Material.Metal,
	})
	part(static, {
		Name = "HullGlow",
		Size = Vector3.new(width - 8, 0.6, depth - 8),
		CFrame = origin * CFrame.new(cx, -1.3, cz),
		Color = STATION_COLOR,
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	-- garde-corps vitrés (hauts : impossible de tomber par-dessus)
	local railHeight = 9
	for _, info in {
		{ x = cx, z = f.z1, sx = width, sz = 1 },
		{ x = cx, z = f.z2, sx = width, sz = 1 },
		{ x = f.x1, z = cz, sx = 1, sz = depth },
		{ x = f.x2, z = cz, sx = 1, sz = depth },
	} do
		part(static, {
			Name = "Glass",
			Size = Vector3.new(info.sx, railHeight, info.sz),
			CFrame = origin * CFrame.new(info.x, railHeight / 2, info.z),
			Color = Color3.fromRGB(200, 225, 255),
			Material = Enum.Material.Glass,
			Transparency = 0.7,
		})
		part(static, {
			Name = "Rail",
			Size = Vector3.new(info.sx + 0.4, 0.6, info.sz + 0.4),
			CFrame = origin * CFrame.new(info.x, railHeight + 0.3, info.z),
			Color = Color3.fromRGB(120, 128, 146),
			Material = Enum.Material.Metal,
		})
	end
	-- panneau de la station
	local sign = part(static, {
		Name = "Sign",
		Size = Vector3.new(1, 1, 1),
		Transparency = 1,
		CanCollide = false,
		CFrame = origin * CFrame.new(0, 16, f.z1 + 4),
	})
	billboard(sign, "STATION D'ENTRAÎNEMENT", Vector2.new(420, 60), 0, Color3.fromRGB(255, 209, 220))

	-- ligne de production, coffre (rapproché de l'entrée) et boutons d'achat des 5 constructions
	ModelLibrary.buildLine(static, origin, 1, STATION_COLOR)
	local vault = ModelLibrary.buildVault(static, Tutorial.vaultOrigin(origin), STATION_COLOR)
	vault.raidPrompt.Enabled = false
	vault.collectPrompt.Enabled = true
	local pads = {}
	for _, itemId in Tutorial.Items do
		local item = Items.ById[itemId]
		local pad = WorldBuilder.createPad(padsFolder, origin, item)
		pads[itemId] = pad
	end

	-- NOVA : hologramme de l'IA de la station
	local nova = Instance.new("Model")
	nova.Name = "Nova"
	local novaPos = s.nova
	local pedestal = part(nova, {
		Name = "Pedestal",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.2, 5, 5),
		CFrame = origin * CFrame.new(novaPos.x, 0.6, novaPos.z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(90, 96, 116),
		Material = Enum.Material.Metal,
	})
	nova.PrimaryPart = pedestal
	local head = part(nova, {
		Name = "Head",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(3, 3, 3),
		CFrame = origin * CFrame.new(novaPos.x, 5, novaPos.z),
		Color = Color3.fromRGB(150, 210, 255),
		Material = Enum.Material.Neon,
		Transparency = 0.35,
		CanCollide = false,
	})
	part(nova, {
		Name = "Beam",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3.2, 1.6, 1.6),
		CFrame = origin * CFrame.new(novaPos.x, 2.6, novaPos.z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(150, 210, 255),
		Material = Enum.Material.Neon,
		Transparency = 0.6,
		CanCollide = false,
	})
	billboard(head, "NOVA", Vector2.new(120, 32), 2.6, Color3.fromRGB(150, 210, 255))
	nova.Parent = static

	-- présentoir du paquet de bienvenue
	local stand = Instance.new("Model")
	stand.Name = "WelcomePack"
	local packPos = s.pack
	local column = part(stand, {
		Name = "Column",
		Size = Vector3.new(3, 3.4, 3),
		CFrame = origin * CFrame.new(packPos.x, 1.7, packPos.z),
		Color = Color3.fromRGB(110, 116, 134),
		Material = Enum.Material.Metal,
	})
	stand.PrimaryPart = column
	local packModel = PreviewModels.build("pack_lab")
	if packModel then
		packModel.Name = "Pack"
		packModel:PivotTo(origin * CFrame.new(packPos.x, 5, packPos.z) * CFrame.Angles(0, math.pi, 0))
		packModel.Parent = stand
	end
	local packPrompt = Instance.new("ProximityPrompt")
	packPrompt.Name = "PackPrompt"
	packPrompt.ActionText = "Ouvrir le paquet"
	packPrompt.ObjectText = "Paquet de bienvenue"
	packPrompt.KeyboardKeyCode = Enum.KeyCode.E
	packPrompt.MaxActivationDistance = 12
	packPrompt.RequiresLineOfSight = false
	packPrompt.Enabled = false
	packPrompt.Parent = column
	billboard(column, "🎁 Paquet de bienvenue", Vector2.new(220, 30), 6.5)
	stand.Parent = static

	model.Parent = parent
	return model, {
		pads = pads,
		vault = vault,
		packPrompt = packPrompt,
		buildings = buildings,
		drops = drops,
	}
end

-- Session --------------------------------------------------------------------------------------------

local function publish(session: Session)
	local player = session.player
	player:SetAttribute("TutorialStep", session.step)
	player:SetAttribute("TutorialCredits", math.floor(session.wallet))
	player:SetAttribute("TutorialVault", math.floor(session.vault))
	player:SetAttribute("TutorialScientist", session.scientist or "")
	session.vaultInfo.label.Text = if session.vault > 0 then Format.credits(math.floor(session.vault)) else "COFFRE"
	-- seul le bouton de l'étape en cours est visible (vert s'il est payable, rouge sinon)
	local current = Tutorial.StepById[session.step]
	for itemId, pad in session.pads do
		local visible = current ~= nil and current.item == itemId and not session.owned[itemId]
		pad.Transparency = if visible then 0 else 1
		pad.CanCollide = visible
		pad.CanTouch = visible
		pad:SetAttribute("State", if visible then "available" elseif session.owned[itemId] then "owned" else "hidden")
		local gui = pad:FindFirstChild("PadLabel")
		if gui and gui:IsA("BillboardGui") then
			gui.Enabled = visible
			local costLabel = gui:FindFirstChild("CostLabel")
			if costLabel and costLabel:IsA("TextLabel") then
				costLabel.Text = Format.cost(Tutorial.cost(itemId))
			end
		end
		local affordable = session.wallet >= Tutorial.cost(itemId)
		pad.Color = if affordable then AFFORDABLE else TOO_EXPENSIVE
		pad.Material = if affordable then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end
	session.packPrompt.Enabled = session.step == "pack"
end

local function spawnDrone(session: Session)
	local o = session.origin
	local f = Tutorial.Stations.floor
	local drone = Instance.new("Model")
	drone.Name = "RaidDrone"
	local body = part(drone, {
		Name = "Body",
		Size = Vector3.new(3.4, 1.4, 3.4),
		CFrame = o * CFrame.new(f.x1 + 10, 9, f.z2 - 8),
		Color = Color3.fromRGB(60, 62, 72),
		Material = Enum.Material.Metal,
		CanCollide = false,
	})
	drone.PrimaryPart = body
	part(drone, {
		Name = "Eye",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.2, 1.2, 1.2),
		CFrame = body.CFrame * CFrame.new(0, -0.3, -1.6),
		Color = Color3.fromRGB(255, 60, 70),
		Material = Enum.Material.Neon,
		CanCollide = false,
	})
	for _, offset in { Vector3.new(2.4, 0.6, 2.4), Vector3.new(-2.4, 0.6, 2.4), Vector3.new(2.4, 0.6, -2.4), Vector3.new(-2.4, 0.6, -2.4) } do
		part(drone, {
			Name = "Rotor",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.2, 2.6, 2.6),
			CFrame = body.CFrame * CFrame.new(offset) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(200, 205, 215),
			Transparency = 0.4,
			CanCollide = false,
		})
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RepelPrompt"
	prompt.ActionText = "Repousser le drone"
	prompt.ObjectText = "Drone pillard"
	prompt.HoldDuration = Tutorial.Drone.holdDuration
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.MaxActivationDistance = 16
	prompt.RequiresLineOfSight = false
	prompt.Parent = body
	billboard(body, "⚠ DRONE PILLARD", Vector2.new(200, 30), 3, Color3.fromRGB(255, 120, 120))
	drone.Parent = session.model
	session.drone = drone
	TutorialService.connect(prompt, "Triggered", function(who)
		if who == session.player and sessions[who] == session and session.drone == drone then
			TutorialService.repelDrone(session)
		end
	end)
end

local function enterStep(session: Session, step: string)
	session.step = step
	if step == "raid" then
		spawnDrone(session)
	end
	publish(session)
end

-- Passe à l'étape suivante.
function TutorialService.advance(session: Session)
	local nextStep = Tutorial.nextStep(session.step)
	if nextStep then
		enterStep(session, nextStep)
	end
end

function TutorialService.repelDrone(session: Session)
	local drone = session.drone
	if not drone then
		return
	end
	session.drone = nil
	local body = drone.PrimaryPart
	if body then
		local explosion = Instance.new("Explosion")
		explosion.BlastPressure = 0
		explosion.BlastRadius = 0
		explosion.DestroyJointRadiusPercent = 0
		explosion.Position = body.CFrame.Position
		explosion.Parent = session.model
	end
	drone:Destroy()
	if session.step == "raid" then
		TutorialService.advance(session)
	end
end

function TutorialService.addToVault(session: Session, amount: number)
	session.vault += amount
end

-- Vider le coffre de la station.
function TutorialService.collect(session: Session)
	if session.vault <= 0 then
		return
	end
	session.wallet += session.vault
	session.vault = 0
	if session.step == "watch" or session.step == "collect" then
		enterStep(session, "drill_2") -- coffre vidé : on enchaîne (même s'il a devancé NOVA)
	else
		publish(session)
	end
end

-- Acheter la construction de l'étape en cours.
function TutorialService.purchase(session: Session, itemId: string): boolean
	local step = Tutorial.StepById[session.step]
	if not step or step.item ~= itemId or session.owned[itemId] then
		return false
	end
	local cost = Tutorial.cost(itemId)
	if session.wallet < cost then
		if os.clock() - session.lastWarning > 3 then
			session.lastWarning = os.clock()
			notify(session.player, "Pas assez de crédits d'entraînement : vide ton coffre-fort !", "error")
		end
		return false
	end
	session.wallet -= cost
	session.owned[itemId] = true
	local item = Items.ById[itemId]
	ModelLibrary.buildItem(session.plot.slot.buildings, session.origin, item, STATION_COLOR)
	session.plot.base.owned[itemId] = true
	ProductionService.refresh(session.plot)
	TutorialService.advance(session)
	return true
end

-- Ouvrir le paquet de bienvenue : un scientifique Rare ou mieux, qui attendra dans la vraie base.
function TutorialService.openPack(session: Session): string?
	if session.step ~= "pack" then
		return nil
	end
	local pack = Research.PackById.lab
	local kind = if deps and deps.ResearchService then deps.ResearchService.rollAtLeast(pack, "rare") else Research.rollAtLeast(pack, "rare", math.random())
	session.scientist = kind.id
	local player = session.player
	Net.get("Effect"):FireClient(player, "scientist", kind.id, player.DisplayName, true, player.UserId)
	TutorialService.advance(session)
	return kind.id
end

-- Démarre le tutoriel d'un joueur sur une station libre.
function TutorialService.start(player: Player): Session?
	if sessions[player] then
		return sessions[player]
	end
	local index = nil
	for i = 1, Tutorial.Stations.count do
		if not usedStations[i] then
			index = i
			break
		end
	end
	if not index then
		return nil -- toutes les stations sont prises (n'arrive pas avec 10 joueurs par serveur)
	end
	usedStations[index] = player
	local origin = Tutorial.stationOrigin(index)
	local model, parts = TutorialService.buildStation(folder, origin, "Station_" .. player.UserId)
	local session: Session
	local plot = {
		slot = { origin = origin, model = model, buildings = parts.buildings, drops = parts.drops },
		base = { owned = {} },
		status = "active",
		multiplier = Tutorial.SpeedMultiplier,
		members = { player },
		addToVault = function(amount: number)
			TutorialService.addToVault(session, amount)
		end,
	}
	session = {
		player = player,
		index = index,
		origin = origin,
		model = model,
		plot = plot,
		step = Tutorial.first(),
		wallet = 0,
		vault = 0,
		owned = {},
		pads = parts.pads,
		vaultInfo = parts.vault,
		packPrompt = parts.packPrompt,
		drone = nil,
		scientist = nil,
		lastWarning = 0,
	}
	sessions[player] = session
	ProductionService.attach(plot)
	player:SetAttribute("TutorialStation", model.Name)

	for itemId, pad in session.pads do
		TutorialService.connect(pad, "Touched", function(hit)
			local character = player.Character
			if character and hit:IsDescendantOf(character) and sessions[player] == session then
				TutorialService.purchase(session, itemId)
			end
		end)
	end
	TutorialService.connect(parts.vault.collectPrompt, "Triggered", function(who)
		if who == player and sessions[player] == session then
			TutorialService.collect(session)
		end
	end)
	TutorialService.connect(parts.packPrompt, "Triggered", function(who)
		if who == player and sessions[player] == session then
			TutorialService.openPack(session)
		end
	end)
	publish(session)
	-- déjà apparu : direction la station
	local character = player.Character
	if character then
		character:PivotTo(Tutorial.spawnCFrame(origin))
	end
	return session
end

local function cleanup(session: Session)
	ProductionService.detach(session.plot)
	session.model:Destroy()
	usedStations[session.index] = nil
	sessions[session.player] = nil
	local player = session.player
	player:SetAttribute("TutorialStep", "")
	player:SetAttribute("TutorialStation", "")
	player:SetAttribute("TutorialCredits", 0)
	player:SetAttribute("TutorialVault", 0)
end

-- Fin du tutoriel : diplôme (graduated) ou tutoriel passé. Le joueur atterrit sur la planète.
function TutorialService.finish(player: Player, graduated: boolean)
	local session = sessions[player]
	if not session then
		return
	end
	if graduated and session.step ~= "graduate" then
		return -- pas encore fini
	end
	local profile = DataService.getProfile(player)
	if profile and profile.Data then
		profile.Data.tutorialDone = true
		if graduated and not profile.Data.tutorialGifted and deps and deps.RewardService then
			profile.Data.tutorialGifted = true
			deps.RewardService.addPending(player, {
				credits = Tutorial.graduationCredits(),
				scientist = session.scientist,
			}, "🎓 Prime de diplôme")
		end
	end
	cleanup(session)
	local plotService = deps and deps.PlotService
	local plot = plotService and plotService.getPlot(player)
	if plot and plot.status == "active" then
		plotService.teleportToPlot(player, plot)
	elseif plotService then
		plotService.teleportToHub(player)
	end
	if graduated then
		if plot then
			notify(player, "🎓 Diplôme obtenu ! Ta prime de diplôme arrive dans ta base.", "success")
		else
			notify(player, "🎓 Diplôme obtenu ! Revendique une base libre (cercle vert) : ta prime de diplôme t'y attend.", "success")
		end
	else
		notify(player, "Bienvenue sur la planète ! Choisis une base libre (cercle vert) pour commencer.", "info")
	end
end

function TutorialService.isInTutorial(player: Player): boolean
	return sessions[player] ~= nil
end

function TutorialService.session(player: Player): Session?
	return sessions[player]
end

-- Point d'apparition (après une chute ou une réapparition) : sur la station.
function TutorialService.spawnCFrame(player: Player): CFrame?
	local session = sessions[player]
	return if session then Tutorial.spawnCFrame(session.origin) else nil
end

-- Démarre le tutoriel si c'est un nouveau joueur. Renvoie true si le tutoriel a commencé.
function TutorialService.setupPlayer(player: Player, profile: any): boolean
	player:SetAttribute("TutorialStep", "")
	if not profile or not profile.Data then
		return false
	end
	if Tutorial.isNewPlayer(profile.Data) then
		return TutorialService.start(player) ~= nil
	end
	return false
end

-- Refaire le tutoriel (depuis les réglages) : sans nouvelle prime, pas avec un butin sur soi.
function TutorialService.restart(player: Player): boolean
	if sessions[player] then
		return false
	end
	local loot = player:GetAttribute("Loot")
	local research = player:GetAttribute("LootResearch")
	if (typeof(loot) == "number" and loot > 0) or (typeof(research) == "number" and research > 0) then
		notify(player, "Rapporte d'abord ton butin à ta base !", "error")
		return false
	end
	return TutorialService.start(player) ~= nil
end

function TutorialService.onAction(player: Player, action: unknown)
	local session = sessions[player]
	if action == "continue" then
		if session and session.step == "welcome" then
			TutorialService.advance(session)
		end
	elseif action == "skip" then
		TutorialService.finish(player, false)
	elseif action == "graduate" then
		TutorialService.finish(player, true)
	elseif action == "restart" then
		TutorialService.restart(player)
	end
end

-- Toutes les 0,25 s : drone pillard, étape « regarde », chute de la plateforme.
function TutorialService.tick(dt: number)
	for player, session in sessions do
		if session.step == "watch" and session.vault >= Tutorial.WatchVault then
			TutorialService.advance(session)
		end
		local drone = session.drone
		if drone and drone.PrimaryPart then
			local target = (Tutorial.vaultOrigin(session.origin) * CFrame.new(Items.Layout.Vault.x, 9, Items.Layout.Vault.z - 6)).Position
			local position = drone.PrimaryPart.CFrame.Position
			local offset = target - position
			if offset.Magnitude > 1 then
				local stepLength = math.min(offset.Magnitude, Tutorial.Drone.speed * dt)
				local nextPosition = position + offset.Unit * stepLength
				drone:PivotTo(CFrame.lookAt(nextPosition, nextPosition + offset.Unit))
			elseif session.vault > 0 then
				-- arrivé au coffre : il vole une partie des crédits chaque seconde
				session.vault = math.max(0, session.vault - session.vault * Tutorial.Drone.stealPerSecond * dt - dt)
				publish(session)
			end
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and root.Position.Y < session.origin.Position.Y - Tutorial.Stations.fallDepth then
			character:PivotTo(Tutorial.spawnCFrame(session.origin))
		end
	end
	-- crédits d'entraînement à jour pour l'interface
	for _, session in sessions do
		local shown = session.player:GetAttribute("TutorialVault")
		if shown ~= math.floor(session.vault) then
			publish(session)
		end
	end
end

function TutorialService.init(dependencies: { PlotService: any, RewardService: any, ResearchService: any, PlayerService: any, TravelService: any, notify: any })
	deps = dependencies
	folder = Instance.new("Folder")
	folder.Name = "Tutorial"
	folder.Parent = Workspace

	-- réapparition sur la station pendant le tutoriel (avant les autres règles, ex. événements de l'Arène)
	local PlayerService = dependencies.PlayerService
	if PlayerService then
		local previous = PlayerService.spawnOverride
		PlayerService.spawnOverride = function(player: Player): CFrame?
			local cf = TutorialService.spawnCFrame(player)
			if cf then
				return cf
			end
			return if previous then previous(player) else nil
		end
	end
	-- pas de téléportation rapide pendant le tutoriel
	local TravelService = dependencies.TravelService
	if TravelService then
		local previous = TravelService.blockReason
		TravelService.blockReason = function(player: Player): string?
			if sessions[player] then
				return "Termine (ou passe) le tutoriel d'abord !"
			end
			return if previous then previous(player) else nil
		end
	end

	Net.get("Tutorial").OnServerEvent:Connect(function(player, action)
		if RateLimiter.allow(player, "Tutorial", 0.3) then
			TutorialService.onAction(player, action)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		local session = sessions[player]
		if session then
			cleanup(session)
		end
	end)
	task.spawn(function()
		while true do
			local dt = task.wait(0.25) or 0.25
			local ok, err = pcall(TutorialService.tick, dt)
			if not ok then
				warn("[TutorialService] " .. tostring(err))
			end
		end
	end)
end

return TutorialService
