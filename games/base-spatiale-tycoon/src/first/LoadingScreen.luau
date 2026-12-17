--[[
	LoadingScreen — écran de chargement du jeu (remplace celui de Roblox).

	Placé dans ReplicatedFirst : il s'affiche dès les premières secondes, avant tout le reste.
	Il ne dépend d'aucun autre module du jeu (ReplicatedStorage n'est peut-être pas encore arrivé).

	Style « Crépuscule » : un paysage de la planète au coucher du soleil, le titre et la liste
	des vraies étapes du chargement à gauche, une astuce en bas à droite.
	  connexion -> planète -> 5 bases -> interface -> textures et sons -> personnage
	Chaque étape se coche (« OK ») quand elle est finie, puis l'écran disparaît en fondu.

	Textures et sons : une fois le monde et l'interface arrivés, l'écran demande à Roblox de
	télécharger toutes les images, textures, maillages et sons du jeu (ContentProvider:PreloadAsync)
	et reste affiché tant qu'il en reste. Le joueur arrive donc sur une carte déjà texturée,
	sans sons manquants. Le bouton « Passer » permet toujours d'entrer sans attendre.

	Image de fond : mettre l'identifiant de l'image importée dans BackgroundImage
	(fichier assets/loading-background.png). Sans image, un crépuscule dessiné avec des cadres
	s'affiche à la place (et reste visible le temps que l'image se télécharge). Un bouton « Passer » apparaît au bout de quelques secondes,
	et l'écran se ferme de toute façon après TIMEOUT secondes.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local LoadingScreen = {}

LoadingScreen.MIN_TIME = 8 -- l'écran reste au moins ce temps (le temps de lire deux astuces)
LoadingScreen.SKIP_AFTER = 3 -- le bouton « Passer » apparaît après ce délai
LoadingScreen.TIMEOUT = 120 -- fermeture forcée (connexion très lente)
LoadingScreen.TIP_INTERVAL = 4.5
local ROW = 36 -- hauteur d'une ligne de la liste des étapes
-- Image du paysage (ex. "rbxassetid://123456789"). Vide = paysage dessiné.
LoadingScreen.BackgroundImage = "rbxassetid://105322147957023"

LoadingScreen.Tips = {
	"Vide ton coffre souvent, sinon on te le pille.",
	"Un butin se ramène à pied.",
	"Le drapeau de l'Arène donne +15 % de revenus.",
	"Les scientifiques rares cherchent plus vite.",
	"Un pillage vole aussi un peu de recherche.",
	"En duo, +20 % de revenus.",
	"Tes tours défendent la base même sans toi.",
	"Le saut hyperespace donne +50 % pour toujours.",
	"Événement dans l'Arène toutes les 30 min.",
	"7 jours de connexion d'affilée : un paquet Prix Nobel.",
	"Un ami invité, un paquet Ingénieur.",
}

-- Saison de Noël (mêmes dates que shared/Season.luau : ce module ne peut pas le charger).
LoadingScreen.Christmas = { startsAt = 1796083200, endsAt = 1800057600 }
LoadingScreen.ChristmasTips = {
	"Les défis de saison donnent des étoiles.",
	"Nouvel événement : la Livraison du Père Noël.",
	"Un cadeau par jour du 24 décembre au 4 janvier.",
	"Le passe de saison peut s'offrir.",
}

function LoadingScreen.isChristmas(time: number): boolean
	return time >= LoadingScreen.Christmas.startsAt and time < LoadingScreen.Christmas.endsAt
end

-- Astuces affichées : celles de Noël d'abord pendant la saison.
function LoadingScreen.tipsFor(time: number): { string }
	if not LoadingScreen.isChristmas(time) then
		return LoadingScreen.Tips
	end
	local list = table.clone(LoadingScreen.ChristmasTips)
	for _, tip in LoadingScreen.Tips do
		table.insert(list, tip)
	end
	return list
end

local WARM = Color3.fromRGB(255, 217, 181)
local WHITE = Color3.fromRGB(242, 238, 234)
local MUTED = Color3.fromRGB(196, 190, 200)
local SHADE = Color3.fromRGB(8, 6, 16)

-- polices : Michroma (titres, techniques) et Titillium Web (texte courant)
local function face(family: string, weight: Enum.FontWeight?, style: Enum.FontStyle?): Font?
	local ok, result = pcall(Font.new, "rbxasset://fonts/families/" .. family .. ".json", weight or Enum.FontWeight.Regular, style or Enum.FontStyle.Normal)
	return if ok then result else nil
end
local HEAD = face("Michroma")
local BODY = face("TitilliumWeb")
local BODY_SEMI = face("TitilliumWeb", Enum.FontWeight.SemiBold)
local TIP = face("TitilliumWeb", Enum.FontWeight.Light, Enum.FontStyle.Italic)

export type Screen = {
	gui: ScreenGui,
	setProgress: (self: Screen, alpha: number) -> (),
	setStatus: (self: Screen, text: string) -> (),
	setStage: (self: Screen, done: number, current: number) -> (),
	showTip: (self: Screen, index: number) -> (),
	showSkip: (self: Screen, onSkip: () -> ()) -> (),
	close: (self: Screen) -> (),
	closed: boolean,
}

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

local function round(parent: Instance, radius: UDim)
	make("UICorner", { CornerRadius = radius }, parent)
end

-- « TYCOON » -> « T Y C O O N » (espacement des lettres façon générique de film)
function LoadingScreen.spaced(text: string): string
	local letters = {}
	for _, code in utf8.codes(text) do
		table.insert(letters, utf8.char(code))
	end
	return table.concat(letters, " ")
end

-- texte fin, taille fixe (l'UIScale du bloc s'occupe des petits écrans)
local function text(parent: Instance, font: Font?, size: number, props: { [string]: any }): TextLabel
	local base: { [string]: any } = {
		BackgroundTransparency = 1,
		TextColor3 = WHITE,
		TextScaled = false,
		TextSize = size,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	}
	if font then
		base.FontFace = font
	else
		base.Font = Enum.Font.Gotham
	end
	for key, value in props do
		base[key] = value
	end
	return make("TextLabel", base, parent)
end

-- crépuscule dessiné : ciel, soleil couchant, étoiles, crêtes et lumières de la colonie
local function drawDusk(scene: Frame): { Frame }
	local sky = make("Frame", {
		Name = "Sky",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, scene)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(12, 11, 28)),
			ColorSequenceKeypoint.new(0.38, Color3.fromRGB(40, 30, 66)),
			ColorSequenceKeypoint.new(0.58, Color3.fromRGB(122, 70, 92)),
			ColorSequenceKeypoint.new(0.68, Color3.fromRGB(222, 136, 104)),
			ColorSequenceKeypoint.new(0.74, Color3.fromRGB(246, 186, 140)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(246, 186, 140)),
		}),
	}, sky)

	local rng = Random.new(7)
	local stars = {}
	for _ = 1, 70 do
		local size = rng:NextInteger(1, 2)
		local star = make("Frame", {
			Size = UDim2.fromOffset(size, size),
			Position = UDim2.fromScale(rng:NextNumber(), rng:NextNumber() * 0.42),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BackgroundTransparency = rng:NextNumber(0.25, 0.8),
			BorderSizePixel = 0,
		}, sky)
		round(star, UDim.new(0.5, 0))
		table.insert(stars, star)
	end

	-- petite lune et halo du soleil couché
	local moon = make("Frame", {
		Name = "Moon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.78, 0.2),
		Size = UDim2.fromScale(0.026, 0.026),
		BackgroundColor3 = Color3.fromRGB(236, 226, 220),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, sky)
	make("UIAspectRatioConstraint", { AspectRatio = 1 }, moon)
	round(moon, UDim.new(0.5, 0))
	-- lueur du soleil couché, en bande sur toute la largeur (pas de bord visible)
	local glow = make("Frame", {
		Name = "SunGlow",
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromScale(1, 0.3),
		BackgroundColor3 = Color3.fromRGB(255, 200, 150),
		BorderSizePixel = 0,
	}, sky)
	make("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.65, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, glow)

	-- trois crêtes, de la plus lointaine (brumeuse) à la plus proche (sombre)
	local layers = {
		{ base = 0.71, height = 0.06, color = Color3.fromRGB(150, 92, 100), haze = 0.25, count = 9 },
		{ base = 0.77, height = 0.08, color = Color3.fromRGB(70, 42, 60), haze = 0, count = 8 },
		{ base = 0.88, height = 0.1, color = Color3.fromRGB(22, 14, 26), haze = 0, count = 7 },
	}
	for index, layer in layers do
		local ridge = make("Frame", { Name = "Ridge" .. index, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, sky)
		make("Frame", {
			Name = "Ground",
			Position = UDim2.fromScale(0, layer.base),
			Size = UDim2.fromScale(1, 1 - layer.base),
			BackgroundColor3 = layer.color,
			BackgroundTransparency = layer.haze,
			BorderSizePixel = 0,
		}, ridge)
		-- dunes : ellipses larges et plates qui se chevauchent
		for k = 0, layer.count do
			local hill = make("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(k / layer.count + rng:NextNumber(-0.04, 0.04), layer.base + 0.004),
				Size = UDim2.fromScale(rng:NextNumber(0.35, 0.6), layer.height * rng:NextNumber(0.5, 1.2)),
				BackgroundColor3 = layer.color,
				BackgroundTransparency = layer.haze,
				BorderSizePixel = 0,
			}, ridge)
			round(hill, UDim.new(0.5, 0))
		end
		if index == 2 then
			-- la colonie au loin : quelques dômes éclairés, coupés à l'horizon (demi-sphères)
			local colony = make("Frame", {
				Name = "Colony",
				Size = UDim2.fromScale(1, layer.base - 0.028),
				BackgroundTransparency = 1,
				ClipsDescendants = true,
			}, ridge)
			for d, dome in { { 0.655, 0.028 }, { 0.678, 0.02 }, { 0.7, 0.026 }, { 0.722, 0.016 } } do
				local shell = make("Frame", {
					Name = "Dome" .. d,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(dome[1], 1),
					Size = UDim2.fromScale(dome[2], dome[2] * 1.6 / (layer.base - 0.028)),
					BackgroundColor3 = Color3.fromRGB(150, 120, 140),
					BorderSizePixel = 0,
				}, colony)
				round(shell, UDim.new(0.5, 0))
				make("UIGradient", {
					Rotation = 90,
					Color = ColorSequence.new(Color3.fromRGB(235, 200, 200), Color3.fromRGB(90, 62, 82)),
				}, shell)
				local light = make("Frame", {
					Name = "ColonyLight",
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(dome[1] + dome[2] * 0.15, layer.base - 0.034),
					Size = UDim2.fromOffset(3, 3),
					BackgroundColor3 = Color3.fromRGB(255, 214, 150),
					BorderSizePixel = 0,
				}, ridge)
				round(light, UDim.new(0.5, 0))
			end
			make("Frame", {
				Name = "Mast",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.fromScale(0.69, layer.base - 0.042),
				Size = UDim2.new(0, 1, 0.04, 0),
				BackgroundColor3 = Color3.fromRGB(60, 40, 56),
				BorderSizePixel = 0,
			}, ridge)
			local beacon = make("Frame", {
				Name = "Beacon",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.69, layer.base - 0.082),
				Size = UDim2.fromOffset(4, 4),
				BackgroundColor3 = Color3.fromRGB(255, 110, 90),
				BorderSizePixel = 0,
			}, ridge)
			round(beacon, UDim.new(0.5, 0))
		end
	end
	return stars
end

-- Construit l'écran dans `parent` (le PlayerGui du joueur).
function LoadingScreen.create(parent: Instance): Screen
	local christmas = LoadingScreen.isChristmas(os.time())
	local gui: ScreenGui = make("ScreenGui", {
		Name = "LoadingScreen",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 1000,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})

	-- paysage (zoom très lent, façon plan de cinéma)
	local backdrop = make("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(10, 8, 20),
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, gui)
	local scene = make("Frame", {
		Name = "Scene",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.02, 1.02),
		BackgroundTransparency = 1,
	}, backdrop)
	local stars = drawDusk(scene)
	if LoadingScreen.BackgroundImage ~= "" then
		make("ImageLabel", {
			Name = "Background",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = LoadingScreen.BackgroundImage,
			ScaleType = Enum.ScaleType.Crop,
		}, scene)
	end

	-- voile sombre à gauche (lisibilité du texte) et en bas (astuce)
	local shade = make("Frame", {
		Name = "Shade",
		Size = UDim2.new(0.5, 260, 1, 0),
		BackgroundColor3 = SHADE,
		BorderSizePixel = 0,
	}, gui)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3),
			NumberSequenceKeypoint.new(0.55, 0.62),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, shade)
	local floor = make("Frame", {
		Name = "FloorShade",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0.3),
		BackgroundColor3 = SHADE,
		BorderSizePixel = 0,
	}, gui)
	make("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new(1, 0.45),
	}, floor)

	-- les blocs de texte sont dessinés pour un écran 1280 x 720, puis mis à l'échelle
	local scales = {}
	local function block(name: string, props: { [string]: any }): Frame
		local frame = make("Frame", { Name = name, BackgroundTransparency = 1 }, gui)
		for key, value in props do
			frame[key] = value
		end
		table.insert(scales, make("UIScale", {}, frame))
		return frame
	end
	local function rescale()
		local size = gui.AbsoluteSize
		if typeof(size) == "Vector2" and size.X > 0 and size.Y > 0 then
			local value = math.clamp(math.min(size.X / 1280, size.Y / 720), 0.55, 1.5)
			for _, s in scales do
				s.Scale = value
			end
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)

	-- colonne de gauche : titre, étapes, progression
	local panel = block("Panel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 64, 0.5, -10),
		Size = UDim2.fromOffset(400, 182 + ROW * #LoadingScreen.Stages + 26 + 28),
	})
	text(panel, HEAD, 10, {
		Name = "Eyebrow",
		Text = LoadingScreen.spaced(if christmas then "COLONIE · NOËL" else "COLONIE · SECTEUR 5"),
		TextColor3 = WARM,
		TextTransparency = 0.25,
		Size = UDim2.new(1, 0, 0, 14),
	})
	text(panel, HEAD, 36, { Name = "Title", Text = "BASE", Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 0, 44) })
	text(panel, HEAD, 36, { Name = "Title2", Text = "SPATIALE", Position = UDim2.fromOffset(0, 70), Size = UDim2.new(1, 0, 0, 44) })
	text(panel, HEAD, 12, {
		Name = "Subtitle",
		Text = LoadingScreen.spaced("TYCOON"),
		TextColor3 = WHITE,
		TextTransparency = 0.35,
		Position = UDim2.fromOffset(2, 122),
		Size = UDim2.new(1, 0, 0, 16),
	})
	make("Frame", {
		Name = "Rule",
		Position = UDim2.fromOffset(2, 156),
		Size = UDim2.fromOffset(44, 2),
		BackgroundColor3 = WARM,
		BorderSizePixel = 0,
	}, panel)

	local steps = make("Frame", {
		Name = "Steps",
		Position = UDim2.fromOffset(0, 182),
		Size = UDim2.fromOffset(400, ROW * #LoadingScreen.Stages),
		BackgroundTransparency = 1,
	}, panel)
	type Row = { dot: Frame, halo: Frame, ring: UIStroke, label: TextLabel, state: TextLabel }
	local rows: { Row } = {}
	for index, stage in LoadingScreen.Stages do
		local row = make("Frame", {
			Name = "Step" .. index,
			Position = UDim2.fromOffset(0, (index - 1) * ROW),
			Size = UDim2.fromOffset(400, ROW),
			BackgroundTransparency = 1,
		}, steps)
		local halo = make("Frame", {
			Name = "Halo",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(6, ROW / 2),
			Size = UDim2.fromOffset(18, 18),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, row)
		round(halo, UDim.new(0.5, 0))
		local dot = make("Frame", {
			Name = "Dot",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(6, ROW / 2),
			Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, row)
		round(dot, UDim.new(0.5, 0))
		local ring = make("UIStroke", { Color = WHITE, Thickness = 1, Transparency = 0.5 }, dot)
		local label = text(row, BODY, 15, {
			Name = "Label",
			Text = stage.label,
			TextColor3 = MUTED,
			TextTransparency = 0.35,
			Position = UDim2.fromOffset(26, 0),
			Size = UDim2.new(1, -96, 1, 0),
		})
		local state = text(row, HEAD, 10, {
			Name = "State",
			Text = "",
			TextColor3 = WARM,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0, 70, 1, 0),
		})
		make("Frame", {
			Name = "Line",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.9,
			BorderSizePixel = 0,
		}, row)
		table.insert(rows, { dot = dot, halo = halo, ring = ring, label = label, state = state })
	end

	local barY = 182 + ROW * #LoadingScreen.Stages + 26
	local bar = make("Frame", {
		Name = "Bar",
		Position = UDim2.fromOffset(0, barY),
		Size = UDim2.fromOffset(400, 2),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
	}, panel)
	local fill = make("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, bar)
	make("UIGradient", { Color = ColorSequence.new(Color3.fromRGB(230, 140, 100), WARM) }, fill)
	local barGlow = make("Frame", {
		Name = "Glow",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 8),
		BackgroundColor3 = WARM,
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
	}, fill)
	round(barGlow, UDim.new(0.5, 0))
	local status = text(panel, BODY, 13, {
		Name = "Status",
		Text = "",
		TextColor3 = MUTED,
		TextTransparency = 0.2,
		Position = UDim2.fromOffset(0, barY + 10),
		Size = UDim2.new(1, -70, 0, 18),
	})
	local percent = text(panel, HEAD, 10, {
		Name = "Percent",
		Text = "0 %",
		TextColor3 = WHITE,
		TextTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, barY + 10),
		Size = UDim2.fromOffset(70, 18),
	})

	-- astuce en bas à droite
	local tipBlock = block("TipBlock", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -64, 1, -44),
		Size = UDim2.fromOffset(440, 76),
	})
	text(tipBlock, HEAD, 9, {
		Name = "Caption",
		Text = LoadingScreen.spaced("ASTUCE"),
		TextColor3 = WARM,
		TextTransparency = 0.3,
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(1, 0, 0, 14),
	})
	local tip = text(tipBlock, TIP, 17, {
		Name = "Tip",
		Text = "",
		TextColor3 = WHITE,
		TextTransparency = 0.25,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 54),
	})

	-- bouton « Passer », discret, en bas à gauche
	local skipBlock = block("SkipBlock", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 64, 1, -44),
		Size = UDim2.fromOffset(130, 34),
	})
	local skip = make("TextButton", {
		Name = "Skip",
		Text = LoadingScreen.spaced("PASSER") .. "   ›",
		FontFace = BODY_SEMI,
		TextSize = 12,
		TextColor3 = WHITE,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = SHADE,
		BackgroundTransparency = 0.6,
		AutoButtonColor = true,
		Visible = false,
	}, skipBlock)
	round(skip, UDim.new(0, 4))
	make("UIStroke", {
		Color = WHITE,
		Thickness = 1,
		Transparency = 0.7,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, skip)

	gui.Parent = parent
	rescale()

	local screen = { gui = gui, closed = false } :: any

	function screen:setProgress(alpha: number)
		local a = math.clamp(alpha, 0, 1)
		fill.Size = UDim2.fromScale(a, 1)
		percent.Text = math.floor(a * 100 + 0.5) .. " %"
	end

	function screen:setStatus(value: string)
		status.Text = value
	end

	-- `done` étapes finies (cochées « OK »), `current` = avancement de l'étape en cours (0 à 1)
	function screen:setStage(done: number, current: number)
		for index, row in rows do
			if index <= done then
				row.dot.BackgroundColor3 = WARM
				row.dot.BackgroundTransparency = 0
				row.ring.Transparency = 1
				row.halo.BackgroundColor3 = WARM
				row.halo.BackgroundTransparency = 0.82
				row.label.TextColor3 = WHITE
				row.label.TextTransparency = 0.2
				row.state.Text = "OK"
				row.state.TextColor3 = WARM
			elseif index == done + 1 then
				row.dot.BackgroundColor3 = WHITE
				row.dot.BackgroundTransparency = 0
				row.ring.Transparency = 1
				row.halo.BackgroundColor3 = WHITE
				row.halo.BackgroundTransparency = 0.72
				row.label.TextColor3 = WHITE
				row.label.TextTransparency = 0
				row.state.Text = math.floor(math.clamp(current, 0, 0.99) * 100) .. " %"
				row.state.TextColor3 = WHITE
			else
				row.dot.BackgroundTransparency = 1
				row.ring.Transparency = 0.5
				row.halo.BackgroundTransparency = 1
				row.label.TextColor3 = MUTED
				row.label.TextTransparency = 0.35
				row.state.Text = ""
			end
		end
	end

	function screen:showTip(index: number)
		local tips = LoadingScreen.tipsFor(os.time())
		tip.Text = tips[(index - 1) % #tips + 1]
		tip.TextTransparency = 1
		TweenService:Create(tip, TweenInfo.new(0.6), { TextTransparency = 0.25 }):Play()
	end

	function screen:showSkip(onSkip: () -> ())
		skip.Visible = true
		skip.Activated:Connect(onSkip)
	end

	function screen:close()
		if screen.closed then
			return
		end
		screen.closed = true
		local info = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		for _, d in gui:GetDescendants() do
			if d:IsA("Frame") then
				TweenService:Create(d, info, { BackgroundTransparency = 1 }):Play()
			elseif d:IsA("TextLabel") or d:IsA("TextButton") then
				TweenService:Create(d, info, { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
			elseif d:IsA("ImageLabel") then
				TweenService:Create(d, info, { ImageTransparency = 1 }):Play()
			elseif d:IsA("UIStroke") then
				TweenService:Create(d, info, { Transparency = 1 }):Play()
			end
		end
		task.delay(0.8, function()
			gui:Destroy()
		end)
	end

	screen:setStage(0, 0)

	-- zoom lent du paysage
	TweenService:Create(scene, TweenInfo.new(40, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(1.12, 1.12),
		Position = UDim2.fromScale(0.47, 0.49),
	}):Play()

	-- scintillement des étoiles
	task.spawn(function()
		while not screen.closed do
			local star = stars[math.random(1, #stars)]
			TweenService:Create(star, TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0, true), {
				BackgroundTransparency = 0.92,
			}):Play()
			task.wait(0.2)
		end
	end)

	return screen :: Screen
end

-- Téléchargement des textures, images, maillages et sons.
-- ContentProvider : laisser nil (service de Roblox) ; les tests en mettent un faux.
LoadingScreen.ContentProvider = nil :: any
-- Catalogue des sons : laisser nil (lu dans ReplicatedStorage.Shared.Sounds) ; les tests le fournissent.
LoadingScreen.SoundsModule = nil :: any
LoadingScreen.Preload = { started = false, finished = false, done = 0, total = 0 }

-- Identifiants de tous les sons du jeu (bruitages et musiques), lus dans Shared/Sounds une fois
-- ReplicatedStorage arrivé. Ces sons ne sont créés qu'au moment de les jouer : sans ça ils ne
-- seraient pas téléchargés pendant le chargement.
function LoadingScreen.soundIds(): { string }
	local ids = {}
	local ok, sounds = pcall(function(): any
		if LoadingScreen.SoundsModule then
			return LoadingScreen.SoundsModule
		end
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local module = shared and shared:FindFirstChild("Sounds")
		return if module and module:IsA("ModuleScript") then (require :: any)(module) else nil
	end)
	if not ok or type(sounds) ~= "table" then
		return ids
	end
	local seen = {}
	for _, group in { sounds.Effects, sounds.Music } do
		if type(group) ~= "table" then
			continue
		end
		for _, entry in group do
			local id = type(entry) == "table" and entry.id
			if type(id) == "string" and id ~= "" and not seen[id] then
				seen[id] = true
				table.insert(ids, id)
			end
		end
	end
	return ids
end

-- Tout ce qu'il faut télécharger : la carte, l'éclairage et le ciel, les textures (MaterialService),
-- l'interface, l'image de fond de cet écran et les sons.
function LoadingScreen.assetList(): { any }
	local list: { any } = {}
	for _, name in { "Workspace", "Lighting", "MaterialService", "SoundService", "ReplicatedStorage" } do
		local ok, service = pcall(function()
			return game:GetService(name :: any)
		end)
		if ok and service then
			table.insert(list, service)
		end
	end
	local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
	if playerGui then
		table.insert(list, playerGui)
	end
	if LoadingScreen.BackgroundImage ~= "" then
		table.insert(list, LoadingScreen.BackgroundImage)
	end
	for _, id in LoadingScreen.soundIds() do
		local sound = Instance.new("Sound")
		sound.SoundId = id
		table.insert(list, sound)
	end
	return list
end

-- Télécharge tout (attend la fin). Les échecs comptent comme terminés : un fichier
-- introuvable ou une erreur ne doivent pas bloquer l'écran.
function LoadingScreen.preload()
	local state = LoadingScreen.Preload
	state.started = true
	local ok, err = pcall(function()
		local provider = LoadingScreen.ContentProvider or game:GetService("ContentProvider")
		local list = LoadingScreen.assetList()
		state.total = #list
		provider:PreloadAsync(list, function()
			state.done += 1
		end)
	end)
	if not ok then
		warn("[LoadingScreen] préchargement interrompu : " .. tostring(err))
	end
	state.finished = true
end

-- Lance le téléchargement en arrière-plan, une seule fois.
function LoadingScreen.startPreload()
	if LoadingScreen.Preload.started then
		return
	end
	LoadingScreen.Preload.started = true
	task.spawn(LoadingScreen.preload)
end

-- Avancement du téléchargement (0 à 1) : fichiers reçus / (reçus + encore dans la file d'attente).
function LoadingScreen.preloadProgress(): number
	local state = LoadingScreen.Preload
	if state.finished then
		return 1
	end
	if not state.started then
		return 0
	end
	local queued = 0
	pcall(function()
		local provider = LoadingScreen.ContentProvider or game:GetService("ContentProvider")
		queued = provider.RequestQueueSize
	end)
	if state.done + queued <= 0 then
		return 0
	end
	return math.clamp(state.done / (state.done + queued), 0, 1)
end

-- Étapes du chargement : nom affiché dans la liste et test « cette étape est terminée ».
-- progress (facultatif) : avancement réel de l'étape, sinon la barre avance en douceur.
LoadingScreen.Stages = {
	{
		label = "Connexion à la station",
		done = function(): boolean
			return game:IsLoaded()
		end,
	},
	{
		label = "Atterrissage sur la planète",
		done = function(): boolean
			local world = Workspace:FindFirstChild("World")
			return world ~= nil and world:FindFirstChild("Arena") ~= nil
		end,
	},
	{
		label = "Construction des cinq bases",
		done = function(): boolean
			local plots = Workspace:FindFirstChild("Plots")
			if not plots then
				return false
			end
			local ready = 0
			for _, plot in plots:GetChildren() do
				if plot:FindFirstChild("Static") then
					ready += 1
				end
			end
			return ready >= 5
		end,
	},
	{
		label = "Mise sous tension des écrans",
		done = function(): boolean
			local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
			return playerGui ~= nil and playerGui:FindFirstChild("BaseSpatialeUI") ~= nil
		end,
	},
	{
		label = "Chargement des textures et des sons",
		done = function(): boolean
			-- ne démarre qu'une fois la carte et l'interface arrivées (étapes précédentes)
			LoadingScreen.startPreload()
			return LoadingScreen.Preload.finished
		end,
		progress = function(): number
			return LoadingScreen.preloadProgress()
		end,
	},
	{
		label = "Arrivée de ton astronaute",
		done = function(): boolean
			local character = Players.LocalPlayer.Character
			return character ~= nil and character:FindFirstChild("HumanoidRootPart") ~= nil
		end,
	},
}

-- Nombre d'étapes terminées, dans l'ordre (une étape ne compte que si les précédentes le sont).
function LoadingScreen.completedStages(): number
	local count = 0
	for _, stage in LoadingScreen.Stages do
		local ok, done = pcall(stage.done)
		if not (ok and done) then
			break
		end
		count += 1
	end
	return count
end

-- Affiche l'écran et le ferme une fois tout chargé (appelé par le script de ReplicatedFirst).
function LoadingScreen.run()
	local player = Players.LocalPlayer
	local screen = LoadingScreen.create(player:WaitForChild("PlayerGui"))
	local started = os.clock()
	local shown = 0
	local tipIndex = if LoadingScreen.isChristmas(os.time()) then 1 else math.random(1, #LoadingScreen.Tips)
	local nextTip = 0
	local skipped = false
	local lastDone = -1
	local stageStart = 0
	screen:showTip(tipIndex)
	nextTip = LoadingScreen.TIP_INTERVAL

	while not screen.closed do
		local elapsed = os.clock() - started
		local done = LoadingScreen.completedStages()
		local total = #LoadingScreen.Stages
		local stage = LoadingScreen.Stages[math.min(done + 1, total)]
		screen:setStatus(if done >= total then "Prêt" else stage.label .. "…")

		-- la barre avance en douceur dans l'étape en cours (jusqu'à 80 % de l'étape), sans jamais reculer
		if done ~= lastDone then
			lastDone = done
			stageStart = elapsed
		end
		local stageProgress = 1 - math.exp(-(elapsed - stageStart) / 3)
		local measure = done < total and (stage :: any).progress
		if measure then
			local ok, value = pcall(measure)
			stageProgress = if ok and type(value) == "number" then value else 0
		end
		local target = done / total
		if done < total then
			target += (1 / total) * (if measure then 0.95 else 0.8) * stageProgress
		end
		screen:setStage(done, stageProgress)
		shown = math.max(shown, shown + (target - shown) * 0.15)
		if done >= total and elapsed >= LoadingScreen.MIN_TIME then
			shown = math.min(1, shown + 0.08)
		end
		screen:setProgress(shown)

		if elapsed >= nextTip then
			tipIndex += 1
			screen:showTip(tipIndex)
			nextTip = elapsed + LoadingScreen.TIP_INTERVAL
		end
		if elapsed >= LoadingScreen.SKIP_AFTER and not skipped then
			skipped = true
			screen:showSkip(function()
				screen:close()
			end)
		end
		if (done >= total and shown >= 0.999 and elapsed >= LoadingScreen.MIN_TIME) or elapsed >= LoadingScreen.TIMEOUT then
			screen:setProgress(1)
			task.wait(0.25)
			screen:close()
			break
		end
		task.wait(1 / 30)
	end
end

return LoadingScreen
