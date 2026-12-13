--[[
	PackOpening — animation d'ouverture d'un paquet de scientifiques (pour celui qui l'ouvre).

	Déroulé : le paquet tombe au centre de l'écran, tremble pendant que sa lueur « monte » de rareté
	en rareté (Commun -> Rare -> ... jusqu'à la vraie rareté), se déchire, puis la carte se retourne.
	Chaque rareté a sa mise en scène (voir `Styles`) :
	  Commun     : courte, sobre, lueur grise.
	  Rare       : plus de tremblement, onde bleue et étincelles.
	  Épique     : rayons violets qui tournent derrière la carte, bannière « ÉPIQUE ! ».
	  Légendaire : flash doré, confettis, reflet qui passe sur la carte.
	  Mythique   : long suspense, écran qui tremble, ondes arc-en-ciel, pluie d'étoiles.

	Un clic (ou un toucher) passe l'animation ; un second clic ferme la carte.
	Plusieurs paquets ouverts à la suite sont joués l'un après l'autre, en version accélérée.
	Les coéquipiers voient seulement la petite carte de recrutement (Effects.revealScientist).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Research = require(Shared.Research)

local PackOpening = {}

export type Style = {
	shake: number, -- durée du tremblement (s)
	angle: number, -- amplitude du tremblement (degrés)
	sparkles: number,
	rings: number,
	rays: number,
	confetti: number,
	stars: number,
	flash: number, -- 0 = pas de flash, 1 = flash blanc complet
	banner: boolean,
	shimmer: boolean,
	rainbow: boolean,
	screenShake: boolean,
	hold: number, -- durée d'affichage de la carte avant fermeture automatique
}

PackOpening.Styles = {
	common = { shake = 0.45, angle = 4, sparkles = 0, rings = 0, rays = 0, confetti = 0, stars = 0, flash = 0, banner = false, shimmer = false, rainbow = false, screenShake = false, hold = 2.4 },
	rare = { shake = 0.8, angle = 6, sparkles = 14, rings = 1, rays = 0, confetti = 0, stars = 0, flash = 0.25, banner = false, shimmer = false, rainbow = false, screenShake = false, hold = 2.8 },
	epic = { shake = 1.1, angle = 8, sparkles = 20, rings = 1, rays = 10, confetti = 0, stars = 0, flash = 0.45, banner = true, shimmer = false, rainbow = false, screenShake = false, hold = 3.2 },
	legendary = { shake = 1.5, angle = 11, sparkles = 28, rings = 2, rays = 14, confetti = 40, stars = 0, flash = 0.8, banner = true, shimmer = true, rainbow = false, screenShake = false, hold = 3.8 },
	mythic = { shake = 2.1, angle = 14, sparkles = 36, rings = 4, rays = 18, confetti = 60, stars = 14, flash = 1, banner = true, shimmer = true, rainbow = true, screenShake = true, hold = 4.5 },
} :: { [string]: Style }

local player = Players.LocalPlayer
local random = Random.new()

local WHITE = Color3.new(1, 1, 1)
local DARK = Color3.fromRGB(14, 18, 34)
local RAINBOW = {
	Color3.fromRGB(255, 70, 120),
	Color3.fromRGB(255, 170, 50),
	Color3.fromRGB(255, 235, 80),
	Color3.fromRGB(90, 230, 120),
	Color3.fromRGB(70, 170, 255),
	Color3.fromRGB(175, 95, 255),
}

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

local function frame(props: { [string]: any }, parent: Instance?): Frame
	props.BorderSizePixel = 0
	if props.AnchorPoint == nil then
		props.AnchorPoint = Vector2.new(0.5, 0.5)
	end
	return make("Frame", props, parent)
end

local function round(parent: Instance, radius: UDim?)
	make("UICorner", { CornerRadius = radius or UDim.new(0, 14) }, parent)
end

local function label(text: string, props: { [string]: any }, parent: Instance?): TextLabel
	props.Text = text
	props.BackgroundTransparency = 1
	props.TextScaled = true
	props.Font = props.Font or Enum.Font.GothamBlack
	props.TextColor3 = props.TextColor3 or WHITE
	if props.AnchorPoint == nil then
		props.AnchorPoint = Vector2.new(0.5, 0.5)
	end
	return make("TextLabel", props, parent)
end

-- Scène : tous les éléments de l'animation, créés d'avance -----------------------------------------------

export type Scene = {
	screen: ScreenGui,
	stage: Frame,
	dim: Frame,
	glow: Frame,
	glowStroke: UIStroke,
	pack: Frame,
	packTop: Frame,
	packBottom: Frame,
	rays: Frame,
	effects: Frame,
	card: Frame,
	cardBack: Frame,
	cardFace: Frame,
	shine: UIGradient?,
	banner: TextLabel,
	newBadge: Frame?,
	hint: TextLabel,
	flash: Frame,
	style: Style,
	rarityColor: Color3,
	rank: number,
	skipped: boolean,
	revealed: boolean,
	closed: boolean,
	tweens: { Tween },
	raysSpinning: boolean,
	play: (name: string, volume: number?) -> (),
}

local function tween(scene: Scene, instance: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?, repeatCount: number?, reverses: boolean?): Tween
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out, repeatCount or 0, reverses or false)
	local t = TweenService:Create(instance, info, goal)
	t:Play()
	table.insert(scene.tweens, t)
	return t
end

-- Attente interrompue par un clic (« passer »).
local function pause(scene: Scene, seconds: number)
	local deadline = os.clock() + seconds
	while not scene.skipped and not scene.closed and os.clock() < deadline do
		if task.wait(0.03) == nil then
			return -- environnement de test : le temps ne s'écoule pas
		end
	end
end

local function buildPack(stage: Frame, pack: Research.Pack, glowColor: Color3): (Frame, Frame, Frame, UIStroke)
	local color = rgb(pack.color)
	local root = frame({ Name = "Pack", Size = UDim2.fromOffset(200, 280), Position = UDim2.fromOffset(0, -700), BackgroundTransparency = 1 }, stage)
	-- haut du paquet (la languette qui se déchire)
	local top = frame({ Name = "Top", Size = UDim2.fromOffset(200, 60), Position = UDim2.fromOffset(100, 30), BackgroundColor3 = color:Lerp(DARK, 0.35), ZIndex = 2 }, root)
	round(top, UDim.new(0, 10))
	for i = 0, 9 do
		-- dents de la soudure
		frame({ Size = UDim2.fromOffset(13, 13), Position = UDim2.fromOffset(10 + i * 20, 60), Rotation = 45, BackgroundColor3 = color:Lerp(DARK, 0.35) }, top)
	end
	label("DÉCHIRER ICI ✂", { Size = UDim2.fromOffset(170, 18), Position = UDim2.fromOffset(100, 28), TextColor3 = Color3.fromRGB(235, 240, 255), Font = Enum.Font.GothamBold }, top)
	-- corps du paquet
	local bottom = frame({ Name = "Bottom", Size = UDim2.fromOffset(200, 222), Position = UDim2.fromOffset(100, 169), BackgroundColor3 = color }, root)
	round(bottom, UDim.new(0, 14))
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(color:Lerp(WHITE, 0.25), color:Lerp(DARK, 0.4)),
	}, bottom)
	-- bandes métallisées
	for i, offset in { -40, 30 } do
		local stripe = frame({ Size = UDim2.fromOffset(300, 16 + i * 6), Position = UDim2.fromOffset(100 + offset, 110), Rotation = -28, BackgroundColor3 = WHITE, BackgroundTransparency = 0.82 }, bottom)
		stripe.ZIndex = 2
	end
	bottom.ClipsDescendants = true
	label("🧪", { Size = UDim2.fromOffset(70, 70), Position = UDim2.fromOffset(100, 70), ZIndex = 3 }, bottom)
	label(string.upper(pack.name), { Size = UDim2.fromOffset(180, 34), Position = UDim2.fromOffset(100, 140), ZIndex = 3 }, bottom)
	label("5 scientifiques à découvrir", { Size = UDim2.fromOffset(170, 16), Position = UDim2.fromOffset(100, 172), ZIndex = 3, Font = Enum.Font.GothamBold, TextColor3 = Color3.fromRGB(230, 235, 250) }, bottom)
	local stroke = make("UIStroke", { Color = glowColor, Thickness = 4, Transparency = 0.1 }, bottom)
	return root, top, bottom, stroke
end

local function buildCard(scene: Scene, stage: Frame, kind: Research.ScientistType, pack: Research.Pack, isNew: boolean)
	local rarity = Research.RarityById[kind.rarity]
	local color = scene.rarityColor
	local card = frame({ Name = "Card", Size = UDim2.fromOffset(0, 330), Position = UDim2.fromOffset(0, 10), BackgroundTransparency = 1, Visible = false }, stage)
	-- dos de la carte : couleurs du paquet
	local back = frame({ Name = "Back", Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = rgb(pack.color) }, card)
	round(back, UDim.new(0, 18))
	make("UIStroke", { Color = WHITE, Thickness = 4, Transparency = 0.3 }, back)
	label("?", { Size = UDim2.fromScale(0.6, 0.45), Position = UDim2.fromScale(0.5, 0.5) }, back)
	-- face de la carte
	local face = frame({ Name = "Face", Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = DARK, Visible = false }, card)
	round(face, UDim.new(0, 18))
	make("UIStroke", { Color = color, Thickness = 5 }, face)
	make("UIGradient", { Rotation = 90, Color = ColorSequence.new(color:Lerp(DARK, 0.55), DARK) }, face)
	local portrait = frame({ Size = UDim2.fromScale(0.82, 0.42), Position = UDim2.fromScale(0.5, 0.27), BackgroundColor3 = color:Lerp(DARK, 0.7) }, face)
	round(portrait, UDim.new(0, 12))
	make("UIStroke", { Color = color, Thickness = 2, Transparency = 0.4 }, portrait)
	label("👩‍🔬", { Size = UDim2.fromScale(0.7, 0.8), Position = UDim2.fromScale(0.5, 0.5) }, portrait)
	local stars = string.rep("★", Research.RarityRank[kind.rarity] or 1)
	label(stars, { Size = UDim2.fromScale(0.6, 0.07), Position = UDim2.fromScale(0.5, 0.54), TextColor3 = color }, face)
	label(kind.name, { Name = "ScientistName", Size = UDim2.fromScale(0.9, 0.1), Position = UDim2.fromScale(0.5, 0.64), TextColor3 = color }, face)
	label(kind.title, { Size = UDim2.fromScale(0.86, 0.06), Position = UDim2.fromScale(0.5, 0.73), Font = Enum.Font.GothamBold, TextColor3 = Color3.fromRGB(205, 212, 235) }, face)
	label(string.upper(rarity.name) .. " · " .. rarity.chance .. " %", { Size = UDim2.fromScale(0.8, 0.07), Position = UDim2.fromScale(0.5, 0.83), TextColor3 = color }, face)
	label(Research.speedText(kind.speed) .. " PR/s", { Size = UDim2.fromScale(0.6, 0.065), Position = UDim2.fromScale(0.5, 0.92), Font = Enum.Font.GothamBold, TextColor3 = Color3.fromRGB(225, 230, 245) }, face)
	if scene.style.shimmer then
		-- reflet qui balaie la carte (Légendaire et Mythique)
		local shine = frame({ Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = WHITE, BackgroundTransparency = 0, ZIndex = 5 }, face)
		round(shine, UDim.new(0, 18))
		scene.shine = make("UIGradient", {
			Rotation = 25,
			Offset = Vector2.new(-1, 0),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.42, 1),
				NumberSequenceKeypoint.new(0.5, 0.55),
				NumberSequenceKeypoint.new(0.58, 1),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, shine)
	end
	if isNew then
		local badge = frame({ Name = "NewBadge", Size = UDim2.fromOffset(120, 30), Position = UDim2.new(1, -18, 0, 14), Rotation = 14, BackgroundColor3 = Color3.fromRGB(255, 90, 90), Visible = false, ZIndex = 6 }, card)
		round(badge, UDim.new(0, 8))
		label("NOUVEAU !", { Size = UDim2.fromScale(0.86, 0.75), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 7 }, badge)
		scene.newBadge = badge
	end
	scene.card = card
	scene.cardBack = back
	scene.cardFace = face
end

function PackOpening.build(parent: Instance, kindId: string, isNew: boolean, play: ((string, number?) -> ())?): Scene?
	local kind = Research.ScientistById[kindId]
	if not kind then
		return nil
	end
	local rarity = Research.RarityById[kind.rarity]
	local pack = Research.PackById[kind.pack]
	local style = PackOpening.Styles[kind.rarity] or PackOpening.Styles.common
	local screen = make("ScreenGui", { Name = "PackOpening", DisplayOrder = 60, IgnoreGuiInset = true, ResetOnSpawn = false })
	local dim = frame({ Name = "Dim", Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1 }, screen)
	local stage = frame({ Name = "Stage", Size = UDim2.fromOffset(0, 0), Position = UDim2.fromScale(0.5, 0.5), BackgroundTransparency = 1 }, screen)
	-- petit écran (téléphone) : tout est réduit
	local camera = Workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	make("UIScale", { Scale = math.clamp(math.min(viewport.Y / 760, viewport.X / 700), 0.55, 1.25) }, stage)

	local scene: Scene = {
		screen = screen,
		stage = stage,
		dim = dim,
		style = style,
		rarityColor = rgb(rarity.color),
		rank = Research.RarityRank[kind.rarity] or 1,
		skipped = false,
		revealed = false,
		closed = false,
		tweens = {},
		raysSpinning = false,
		play = play or function() end,
	} :: any

	-- rayons tournants (Épique et mieux), derrière tout le reste
	local rays = frame({ Name = "Rays", Size = UDim2.fromOffset(0, 0), Position = UDim2.fromOffset(0, 10), BackgroundTransparency = 1, Visible = false }, stage)
	for i = 1, style.rays do
		local ray = frame({
			Size = UDim2.fromOffset(1100, if i % 2 == 0 then 26 else 14),
			Position = UDim2.fromOffset(0, 0),
			Rotation = (i - 1) * 180 / style.rays,
			BackgroundColor3 = if style.rainbow then RAINBOW[(i - 1) % #RAINBOW + 1] else scene.rarityColor,
			BackgroundTransparency = 0.55,
		}, rays)
		make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.4, 0.2),
				NumberSequenceKeypoint.new(0.5, 0.6),
				NumberSequenceKeypoint.new(0.6, 0.2),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, ray)
	end
	scene.rays = rays

	-- lueur ronde derrière le paquet
	local glow = frame({ Name = "Glow", Size = UDim2.fromOffset(360, 360), Position = UDim2.fromOffset(0, 0), BackgroundColor3 = rgb(Research.Rarities[1].color), BackgroundTransparency = 1 }, stage)
	round(glow, UDim.new(0.5, 0))
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, glow)
	scene.glow = glow

	scene.pack, scene.packTop, scene.packBottom, scene.glowStroke = buildPack(stage, pack, rgb(Research.Rarities[1].color))
	scene.effects = frame({ Name = "Effects", Size = UDim2.fromOffset(0, 0), Position = UDim2.fromOffset(0, 0), BackgroundTransparency = 1 }, stage)
	buildCard(scene, stage, kind, pack, isNew)

	scene.banner = label(string.upper(rarity.name) .. " !", {
		Name = "Banner",
		Size = UDim2.fromOffset(520, 70),
		Position = UDim2.fromOffset(0, -215),
		TextColor3 = scene.rarityColor,
		TextTransparency = 1,
		Visible = false,
		ZIndex = 8,
	}, stage)
	make("UIStroke", { Color = DARK, Thickness = 3, Transparency = 0.2 }, scene.banner)
	scene.hint = label("Touche l'écran pour continuer", {
		Name = "Hint",
		Size = UDim2.fromOffset(360, 24),
		Position = UDim2.fromOffset(0, 205),
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.fromRGB(200, 210, 235),
		Visible = false,
	}, stage)
	scene.flash = frame({ Name = "Flash", Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = WHITE, BackgroundTransparency = 1, ZIndex = 20 }, screen)

	-- un clic passe l'animation, le suivant ferme la carte
	local catcher = make("TextButton", {
		Name = "Catcher",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 30,
	}, screen)
	catcher.Activated:Connect(function()
		if scene.revealed then
			PackOpening.close(scene)
		else
			scene.skipped = true
			for _, t in scene.tweens do
				t:Cancel()
			end
		end
	end)
	screen.Parent = parent
	return scene
end

-- Effets ponctuels ----------------------------------------------------------------------------------------

local function ring(scene: Scene, color: Color3, delay: number)
	task.delay(delay, function()
		if scene.closed then
			return
		end
		local r = frame({ Size = UDim2.fromOffset(60, 60), Position = UDim2.fromOffset(0, 10), BackgroundTransparency = 1 }, scene.effects)
		round(r, UDim.new(0.5, 0))
		local stroke = make("UIStroke", { Color = color, Thickness = 6 }, r)
		tween(scene, r, 0.9, { Size = UDim2.fromOffset(760, 760) })
		tween(scene, stroke, 0.9, { Transparency = 1, Thickness = 1 })
	end)
end

local function sparkles(scene: Scene, count: number)
	for i = 1, count do
		local angle = random:NextNumber(0, math.pi * 2)
		local distance = random:NextNumber(180, 420)
		local size = random:NextInteger(6, 14)
		local color = if scene.style.rainbow then RAINBOW[i % #RAINBOW + 1] else scene.rarityColor:Lerp(WHITE, random:NextNumber(0, 0.5))
		local s = frame({ Size = UDim2.fromOffset(size, size), Position = UDim2.fromOffset(0, 10), Rotation = 45, BackgroundColor3 = color }, scene.effects)
		tween(scene, s, random:NextNumber(0.6, 1.1), {
			Position = UDim2.fromOffset(math.cos(angle) * distance, 10 + math.sin(angle) * distance),
			BackgroundTransparency = 1,
			Rotation = 45 + random:NextNumber(-180, 180),
		})
	end
end

local function confetti(scene: Scene, count: number)
	local palette = if scene.style.rainbow then RAINBOW else { scene.rarityColor, WHITE, scene.rarityColor:Lerp(WHITE, 0.4), Color3.fromRGB(255, 230, 140) }
	for i = 1, count do
		local x = random:NextNumber(-520, 520)
		local piece = frame({
			Size = UDim2.fromOffset(random:NextInteger(6, 10), random:NextInteger(12, 18)),
			Position = UDim2.fromOffset(x, random:NextNumber(-520, -420)),
			Rotation = random:NextNumber(0, 360),
			BackgroundColor3 = palette[i % #palette + 1],
		}, scene.effects)
		tween(scene, piece, random:NextNumber(1.6, 2.6), {
			Position = UDim2.fromOffset(x + random:NextNumber(-90, 90), random:NextNumber(380, 520)),
			Rotation = random:NextNumber(-540, 540),
		}, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
	end
end

local function starRain(scene: Scene, count: number)
	for i = 1, count do
		local angle = (i / count) * math.pi * 2
		local star = label("✦", {
			Size = UDim2.fromOffset(34, 34),
			Position = UDim2.fromOffset(0, 10),
			TextColor3 = RAINBOW[i % #RAINBOW + 1],
		}, scene.effects)
		tween(scene, star, 1.3, {
			Position = UDim2.fromOffset(math.cos(angle) * 520, 10 + math.sin(angle) * 360),
			Rotation = 360,
			TextTransparency = 1,
		})
	end
end

local function shakeScreen(scene: Scene, seconds: number, strength: number)
	local steps = math.max(1, math.floor(seconds / 0.04))
	for i = 1, steps do
		if scene.skipped or scene.closed then
			break
		end
		local fade = 1 - i / steps
		scene.stage.Position = UDim2.new(0.5, random:NextNumber(-strength, strength) * fade, 0.5, random:NextNumber(-strength, strength) * fade)
		pause(scene, 0.04)
	end
	scene.stage.Position = UDim2.fromScale(0.5, 0.5)
end

-- Déroulé ---------------------------------------------------------------------------------------------------

local queue: { { kind: string, isNew: boolean } } = {}
local running = false

local function spinRays(scene: Scene)
	if scene.style.rays > 0 and not scene.raysSpinning then
		scene.raysSpinning = true
		scene.rays.Visible = true
		tween(scene, scene.rays, if scene.style.rainbow then 5 else 8, { Rotation = 360 }, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1)
	end
end

-- État final (aussi utilisé quand on passe l'animation) : paquet ouvert, carte retournée.
local function showCard(scene: Scene)
	if scene.skipped then
		-- animation passée : on retire les effets figés en plein vol
		scene.effects:ClearAllChildren()
		scene.flash.BackgroundTransparency = 1
		scene.skipped = false
		scene.tweens = {}
	end
	scene.pack.Visible = false
	scene.glow.BackgroundTransparency = 1
	scene.dim.BackgroundTransparency = 0.3
	scene.card.Size = UDim2.fromOffset(240, 330)
	scene.card.Visible = true
	scene.cardBack.Visible = false
	scene.cardFace.Visible = true
	spinRays(scene)
	if scene.style.banner then
		scene.banner.Visible = true
		scene.banner.TextTransparency = 0
	end
	if scene.newBadge then
		scene.newBadge.Visible = true
	end
	scene.hint.Visible = true
	scene.revealed = true
end

function PackOpening.close(scene: Scene)
	if scene.closed then
		return
	end
	scene.closed = true
	scene.skipped = true
	tween(scene, scene.dim, 0.25, { BackgroundTransparency = 1 })
	tween(scene, scene.card, 0.25, { Size = UDim2.fromOffset(0, 330) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	scene.banner.Visible = false
	scene.hint.Visible = false
	scene.rays.Visible = false
	task.delay(0.3, function()
		scene.screen:Destroy()
	end)
end

-- Joue l'animation complète. `fast` : d'autres paquets attendent, la carte reste moins longtemps.
function PackOpening.run(scene: Scene, fast: boolean?)
	local style = scene.style
	local speed = if fast then 0.5 else 1
	-- 1. le paquet tombe au centre
	tween(scene, scene.dim, 0.25, { BackgroundTransparency = 0.3 })
	tween(scene, scene.pack, 0.5, { Position = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Back)
	tween(scene, scene.glow, 0.5, { BackgroundTransparency = 0.25 })
	pause(scene, 0.55)

	-- 2. il tremble et sa lueur monte de rareté en rareté jusqu'à la vraie
	if not scene.skipped then
		local shake = style.shake * speed
		local steps = math.max(2, math.floor(shake / 0.07))
		local level = 1
		for i = 1, steps do
			if scene.skipped then
				break
			end
			local progress = i / steps
			local wanted = math.min(scene.rank, 1 + math.floor(progress * scene.rank))
			if wanted > level then
				level = wanted
				local color = rgb(Research.Rarities[level].color)
				scene.glowStroke.Color = color
				scene.glow.BackgroundColor3 = color
				ring(scene, color, 0)
				scene.play("Purchase", 0.35 + level * 0.08)
			end
			if style.rainbow and level >= scene.rank then
				scene.glowStroke.Color = RAINBOW[i % #RAINBOW + 1]
			end
			local side = if i % 2 == 0 then 1 else -1
			scene.pack.Rotation = side * style.angle * (0.4 + progress * 0.6)
			scene.pack.Position = UDim2.fromOffset(random:NextNumber(-3, 3) * progress * scene.rank, random:NextNumber(-3, 3) * progress * scene.rank)
			scene.glow.Size = UDim2.fromOffset(360 + progress * 90 + (i % 2) * 14, 360 + progress * 90 + (i % 2) * 14)
			pause(scene, 0.07)
		end
		scene.pack.Rotation = 0
		scene.pack.Position = UDim2.fromOffset(0, 0)
		scene.glowStroke.Color = scene.rarityColor
	end

	-- 3. déchirure : le haut s'envole, le bas tombe, explosion de lumière
	if not scene.skipped then
		scene.play("PackOpen", 0.8)
		tween(scene, scene.packTop, 0.45, { Position = UDim2.fromOffset(160, -320), Rotation = -35, BackgroundTransparency = 1 })
		tween(scene, scene.packBottom, 0.45, { Position = UDim2.fromOffset(100, 620), BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tween(scene, scene.glow, 0.45, { Size = UDim2.fromOffset(700, 700), BackgroundTransparency = 0.1 })
		if style.flash > 0 then
			scene.flash.BackgroundColor3 = if style.flash >= 1 then WHITE else scene.rarityColor:Lerp(WHITE, 0.6)
			scene.flash.BackgroundTransparency = 1 - style.flash * 0.85
			tween(scene, scene.flash, 0.9, { BackgroundTransparency = 1 })
		end
		for i = 1, style.rings do
			ring(scene, if style.rainbow then RAINBOW[i % #RAINBOW + 1] else scene.rarityColor, (i - 1) * 0.18)
		end
		sparkles(scene, style.sparkles)
		if style.confetti > 0 then
			confetti(scene, style.confetti)
		end
		if style.stars > 0 then
			starRain(scene, style.stars)
		end
		spinRays(scene)
		scene.play(if scene.rank >= 3 then "RareScientist" else "Purchase", 0.6 + scene.rank * 0.08)
		if style.screenShake then
			shakeScreen(scene, 0.6, 16)
		else
			pause(scene, 0.25)
		end
	end

	-- 4. la carte apparaît face cachée, puis se retourne
	if not scene.skipped then
		tween(scene, scene.glow, 0.4, { Size = UDim2.fromOffset(460, 460), BackgroundTransparency = 0.45 })
		scene.card.Visible = true
		tween(scene, scene.card, 0.35, { Size = UDim2.fromOffset(240, 330) }, Enum.EasingStyle.Back)
		pause(scene, 0.35 + 0.15 * (scene.rank - 1) * speed)
	end
	if not scene.skipped then
		tween(scene, scene.card, 0.14, { Size = UDim2.fromOffset(0, 330) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		pause(scene, 0.15)
		scene.cardBack.Visible = false
		scene.cardFace.Visible = true
		tween(scene, scene.card, 0.18, { Size = UDim2.fromOffset(240, 330) }, Enum.EasingStyle.Back)
		pause(scene, 0.2)
	end
	if scene.closed then
		return
	end
	showCard(scene)
	if style.banner then
		local scale = make("UIScale", { Scale = 0.3 }, scene.banner)
		tween(scene, scale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	if scene.shine then
		scene.shine.Offset = Vector2.new(-1, 0)
		tween(scene, scene.shine, 1.4, { Offset = Vector2.new(1, 0) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1)
	end
	if style.rainbow then
		-- ondes arc-en-ciel qui continuent derrière la carte
		for i = 1, 6 do
			ring(scene, RAINBOW[i], 0.4 + i * 0.35)
		end
	end
	tween(scene, scene.hint, 0.8, { TextTransparency = 0.5 }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

	-- 5. fermeture automatique
	local hold = style.hold * speed
	local deadline = os.clock() + hold
	local shownAt = os.clock()
	while not scene.closed and os.clock() < deadline do
		if #queue > 0 and os.clock() - shownAt > 1.2 then
			break -- d'autres paquets attendent
		end
		if task.wait(0.1) == nil then
			break -- environnement de test
		end
	end
	PackOpening.close(scene)
end

-- File d'attente : un paquet après l'autre -------------------------------------------------------------------

function PackOpening.play(kindId: string, isNew: boolean, playSound: ((string, number?) -> ())?)
	table.insert(queue, { kind = kindId, isNew = isNew })
	if running then
		return
	end
	running = true
	task.spawn(function()
		while #queue > 0 do
			local entry = table.remove(queue, 1) :: { kind: string, isNew: boolean }
			local gui = player:FindFirstChild("PlayerGui")
			local scene = gui and PackOpening.build(gui, entry.kind, entry.isNew, playSound)
			if scene then
				PackOpening.run(scene, #queue > 0)
				task.wait(0.3)
			end
		end
		running = false
	end)
end

return PackOpening
