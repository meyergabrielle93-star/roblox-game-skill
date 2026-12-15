--[[
	LoadingScreen — écran de chargement du jeu (remplace celui de Roblox).

	Placé dans ReplicatedFirst : il s'affiche dès les premières secondes, avant tout le reste.
	Il ne dépend d'aucun autre module du jeu (ReplicatedStorage n'est peut-être pas encore arrivé).

	La barre suit les vraies étapes du chargement :
	  connexion -> planète -> 5 bases -> interface -> personnage
	puis l'écran disparaît en fondu. Un bouton « Passer » apparaît au bout de quelques secondes,
	et l'écran se ferme de toute façon après TIMEOUT secondes.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local LoadingScreen = {}

LoadingScreen.MIN_TIME = 2.5 -- l'écran reste au moins ce temps (pas de flash)
LoadingScreen.SKIP_AFTER = 6 -- le bouton « Passer » apparaît après ce délai
LoadingScreen.TIMEOUT = 30 -- fermeture forcée (connexion très lente)
LoadingScreen.TIP_INTERVAL = 4.5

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

local GOLD = Color3.fromRGB(235, 200, 130)
local TEXT = Color3.fromRGB(225, 230, 240)
local MUTED = Color3.fromRGB(150, 158, 175)

export type Screen = {
	gui: ScreenGui,
	setProgress: (self: Screen, alpha: number) -> (),
	setStatus: (self: Screen, text: string) -> (),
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

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local base: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Enum.Font.FredokaOne,
		TextColor3 = TEXT,
		TextScaled = true,
		AnchorPoint = Vector2.new(0.5, 0.5),
	}
	for key, value in props do
		base[key] = value
	end
	return make("TextLabel", base, parent)
end

-- Construit l'écran dans `parent` (le PlayerGui du joueur).
function LoadingScreen.create(parent: Instance): Screen
	local gui: ScreenGui = make("ScreenGui", {
		Name = "LoadingScreen",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 1000,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})

	-- fond : dégradé de nuit spatiale
	local background = make("Frame", {
		Name = "Background",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, gui)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.fromRGB(16, 14, 30), Color3.fromRGB(5, 7, 14)),
	}, background)

	-- étoiles (scintillent doucement)
	local stars = make("Frame", { Name = "Stars", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, background)
	local rng = Random.new()
	local starList = {}
	for _ = 1, 80 do
		local size = rng:NextInteger(1, 3)
		local star = make("Frame", {
			Size = UDim2.fromOffset(size, size),
			Position = UDim2.fromScale(rng:NextNumber(), rng:NextNumber() * 0.85),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BackgroundTransparency = rng:NextNumber(0.1, 0.7),
			BorderSizePixel = 0,
		}, stars)
		round(star, UDim.new(0.5, 0))
		table.insert(starList, star)
	end

	-- planète rouge en bas à droite, avec un halo d'atmosphère
	local halo = make("Frame", {
		Name = "Atmosphere",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.86, 1.02),
		Size = UDim2.fromScale(0.62, 0.62),
		BackgroundColor3 = Color3.fromRGB(255, 150, 100),
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
	}, background)
	make("UIAspectRatioConstraint", { AspectRatio = 1 }, halo)
	round(halo, UDim.new(0.5, 0))
	local planet = make("Frame", {
		Name = "Planet",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.92, 0.92),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, halo)
	round(planet, UDim.new(0.5, 0))
	make("UIGradient", {
		Rotation = 35,
		Color = ColorSequence.new(Color3.fromRGB(214, 142, 92), Color3.fromRGB(70, 32, 26)),
	}, planet)
	for _, crater in { { 0.3, 0.3, 0.12 }, { 0.55, 0.22, 0.07 }, { 0.22, 0.58, 0.09 }, { 0.48, 0.48, 0.05 } } do
		local c = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(crater[1], crater[2]),
			Size = UDim2.fromScale(crater[3], crater[3]),
			BackgroundColor3 = Color3.fromRGB(120, 60, 42),
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
		}, planet)
		round(c, UDim.new(0.5, 0))
	end

	-- bloc central (mis à l'échelle sur petits écrans)
	local center = make("Frame", {
		Name = "Center",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.fromOffset(560, 250),
		BackgroundTransparency = 1,
	}, gui)
	local scale = make("UIScale", {}, center)
	local function rescale()
		local size = gui.AbsoluteSize
		if typeof(size) == "Vector2" and size.X > 0 and size.Y > 0 then
			scale.Scale = math.clamp(math.min(size.X / 900, size.Y / 560), 0.55, 1.2)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)

	label(center, {
		Name = "Title",
		Text = "BASE SPATIALE",
		Font = Enum.Font.LuckiestGuy,
		TextColor3 = GOLD,
		Position = UDim2.fromScale(0.5, 0.17),
		Size = UDim2.new(1, 0, 0, 62),
	})
	label(center, {
		Name = "Subtitle",
		Text = if LoadingScreen.isChristmas(os.time()) then "T Y C O O N  ·  N O Ë L" else "T Y C O O N",
		Font = Enum.Font.FredokaOne,
		TextColor3 = MUTED,
		Position = UDim2.fromScale(0.5, 0.39),
		Size = UDim2.new(1, 0, 0, 24),
	})

	local bar = make("Frame", {
		Name = "Bar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.64),
		Size = UDim2.fromOffset(440, 10),
		BackgroundColor3 = Color3.fromRGB(32, 36, 52),
		BorderSizePixel = 0,
	}, center)
	round(bar, UDim.new(0.5, 0))
	make("UIStroke", { Color = Color3.fromRGB(70, 78, 100), Thickness = 1, Transparency = 0.4 }, bar)
	local fill = make("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, bar)
	round(fill, UDim.new(0.5, 0))
	make("UIGradient", { Color = ColorSequence.new(Color3.fromRGB(90, 170, 215), Color3.fromRGB(235, 200, 130)) }, fill)

	local status = label(center, {
		Name = "Status",
		Text = "Connexion...",
		TextColor3 = TEXT,
		Position = UDim2.fromScale(0.5, 0.78),
		Size = UDim2.new(1, 0, 0, 20),
	})
	local percent = label(center, {
		Name = "Percent",
		Text = "0 %",
		Font = Enum.Font.FredokaOne,
		TextColor3 = MUTED,
		Position = UDim2.fromScale(0.5, 0.9),
		Size = UDim2.new(1, 0, 0, 16),
	})

	local tip = label(gui, {
		Name = "Tip",
		Text = "",
		TextColor3 = MUTED,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -28),
		Size = UDim2.new(0.8, 0, 0, 22),
	})
	make("UITextSizeConstraint", { MaxTextSize = 20 }, tip)

	local skip = make("TextButton", {
		Name = "Skip",
		Text = "Passer",
		Font = Enum.Font.FredokaOne,
		TextColor3 = TEXT,
		TextScaled = true,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -24),
		Size = UDim2.fromOffset(110, 34),
		BackgroundColor3 = Color3.fromRGB(40, 46, 64),
		BackgroundTransparency = 0.2,
		AutoButtonColor = true,
		Visible = false,
	}, gui)
	round(skip, UDim.new(0, 8))
	make("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7) }, skip)

	gui.Parent = parent
	rescale()

	local screen = { gui = gui, closed = false } :: any

	function screen:setProgress(alpha: number)
		local a = math.clamp(alpha, 0, 1)
		fill.Size = UDim2.fromScale(a, 1)
		percent.Text = math.floor(a * 100 + 0.5) .. " %"
	end

	function screen:setStatus(text: string)
		status.Text = text
	end

	function screen:showTip(index: number)
		local tips = LoadingScreen.tipsFor(os.time())
		tip.Text = "💡 " .. tips[(index - 1) % #tips + 1]
		tip.TextTransparency = 1
		TweenService:Create(tip, TweenInfo.new(0.4), { TextTransparency = 0 }):Play()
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
		local info = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		for _, d in gui:GetDescendants() do
			if d:IsA("Frame") then
				TweenService:Create(d, info, { BackgroundTransparency = 1 }):Play()
			elseif d:IsA("TextLabel") or d:IsA("TextButton") then
				TweenService:Create(d, info, { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
			elseif d:IsA("UIStroke") then
				TweenService:Create(d, info, { Transparency = 1 }):Play()
			end
		end
		task.delay(0.7, function()
			gui:Destroy()
		end)
	end

	-- scintillement des étoiles
	task.spawn(function()
		while not screen.closed do
			local star = starList[rng:NextInteger(1, #starList)]
			TweenService:Create(star, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0, true), {
				BackgroundTransparency = 0.9,
			}):Play()
			task.wait(0.15)
		end
	end)

	return screen :: Screen
end

-- Étapes du chargement : texte affiché et test « cette étape est terminée ».
LoadingScreen.Stages = {
	{
		status = "Connexion...",
		done = function(): boolean
			return game:IsLoaded()
		end,
	},
	{
		status = "La planète...",
		done = function(): boolean
			local world = Workspace:FindFirstChild("World")
			return world ~= nil and world:FindFirstChild("Arena") ~= nil
		end,
	},
	{
		status = "Les bases...",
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
		status = "L'interface...",
		done = function(): boolean
			local playerGui = Players.LocalPlayer:FindFirstChild("PlayerGui")
			return playerGui ~= nil and playerGui:FindFirstChild("BaseSpatialeUI") ~= nil
		end,
	},
	{
		status = "Presque prêt...",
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
		screen:setStatus(if done >= total then "Prêt" else stage.status)

		-- la barre avance en douceur dans l'étape en cours (jusqu'à 80 % de l'étape), sans jamais reculer
		if done ~= lastDone then
			lastDone = done
			stageStart = elapsed
		end
		local target = done / total
		if done < total then
			target += (1 / total) * 0.8 * (1 - math.exp(-(elapsed - stageStart) / 3))
		end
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
