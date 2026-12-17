--[[
	SeasonIntro — petite cinématique d'annonce de la saison, à chaque connexion pendant la saison.

	Elle suit la cinématique de lancement (LaunchIntro) : bandes noires de cinéma, vol de caméra
	au-dessus de la carte, le traîneau du Père Noël suivi de près, puis les grands cadeaux de la
	saison en silhouette. Environ 13 secondes, avec un bouton « Passer ». Ensuite, le tutoriel des
	nouveaux joueurs peut commencer.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Season = require(Shared.Season)

local UI = script.Parent.Parent.UI
local CinemaFx = require(UI.CinemaFx)
local Preview = require(UI.Preview)
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local Audio = require(script.Parent.Audio)
local LaunchIntro = require(script.Parent.LaunchIntro)
local SkyController = require(script.Parent.SkyController)

local new = Widgets.new
local player = Players.LocalPlayer

local SeasonIntro = {}

SeasonIntro.Duration = 13
SeasonIntro.SkipAfter = 1.5

local finished = Instance.new("BindableEvent")
SeasonIntro.Finished = finished.Event
local playing = false
local done = false

SeasonIntro.BellsAt = 4.3 -- grelots juste avant le plan du traîneau
SeasonIntro.LaughAt = 5.6 -- « Ho ho ho ! » pendant le plan du traîneau

-- La cinématique se joue-t-elle ? (saison en cours ; elle repasse à chaque connexion)
function SeasonIntro.shouldPlay(time: number): boolean
	return Season.isActive(time)
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function hubPosition(): Vector3
	local angle = math.rad(Config.HubAngleDegrees)
	return Vector3.new(math.cos(angle) * Config.HubDistance, 0, math.sin(angle) * Config.HubDistance)
end

-- Caméra au temps t : (œil, cible). sleigh = position du traîneau (ou nil), home = caméra du joueur.
function SeasonIntro.cameraAt(t: number, sleigh: CFrame?, home: CFrame): (Vector3, Vector3)
	-- plan 1 (0 → 4,5 s) : large orbite au-dessus de la carte, qui descend doucement
	local function shot1(time: number): (Vector3, Vector3)
		local a = math.rad(200) + time * 0.12
		local radius = 430 - time * 12
		return Vector3.new(math.cos(a) * radius, 250 - time * 10, math.sin(a) * radius), Vector3.new(0, 10, 0)
	end
	-- plan 2 (4,5 → 8,5 s) : derrière le traîneau du Père Noël (ou vers l'Arène hors traîneau)
	local function shot2(time: number): (Vector3, Vector3)
		if sleigh then
			local eye = sleigh.Position - sleigh.LookVector * 46 + Vector3.new(0, 16, 0) + sleigh.RightVector * 14
			return eye, sleigh.Position + sleigh.LookVector * 20
		end
		local k = (time - 4.5) / 4
		return Vector3.new(160 - k * 60, 90 - k * 30, 160 - k * 60), Vector3.new(0, 8, 0)
	end
	-- plan 3 (8,5 → 13 s) : descente vers la station, puis retour à la caméra du joueur
	local hub = hubPosition()
	local function shot3(time: number): (Vector3, Vector3)
		local k = smooth((time - 8.5) / 3)
		local eye = hub + Vector3.new(0, 70 - k * 30, 140 - k * 50)
		return eye, hub + Vector3.new(0, 6, 0)
	end
	local eye, target
	-- fondus enchaînés de 1,8 s entre les plans (pas de coupe sèche)
	if t < 3.4 then
		eye, target = shot1(t)
	elseif t < 5.2 then
		local e1, t1 = shot1(t)
		local e2, t2 = shot2(t)
		local k = smooth((t - 3.4) / 1.8)
		eye, target = e1:Lerp(e2, k), t1:Lerp(t2, k)
	elseif t < 7.4 then
		eye, target = shot2(t)
	elseif t < 9.2 then
		local e2, t2 = shot2(t)
		local e3, t3 = shot3(t)
		local k = smooth((t - 7.4) / 1.8)
		eye, target = e2:Lerp(e3, k), t2:Lerp(t3, k)
	else
		eye, target = shot3(t)
	end
	-- dernière seconde : retour en douceur à la caméra du joueur
	local back = smooth((t - (SeasonIntro.Duration - 1.2)) / 1.2)
	if back > 0 then
		eye = eye:Lerp(home.Position, back)
		target = target:Lerp(home.Position + home.LookVector * 20, back)
	end
	return eye, target
end

-- Étalonnage hivernal : bleuté et lumineux ; flou d'arrière-plan sur le traîneau et derrière les titres.
SeasonIntro.Looks = {
	sky = CinemaFx.look({ tint = Color3.fromRGB(228, 238, 255), contrast = 0.1, saturation = 0.12, brightness = 0.03, bloom = 0.7, blur = 0.45 }),
	sleigh = CinemaFx.look({ tint = Color3.fromRGB(240, 242, 255), contrast = 0.14, saturation = 0.18, brightness = 0.02, bloom = 0.9, blur = 0.75 }),
	station = CinemaFx.look({ tint = Color3.fromRGB(236, 240, 255), contrast = 0.1, saturation = 0.1, bloom = 0.6, blur = 0.85 }),
}

function SeasonIntro.lookAt(t: number): CinemaFx.Look
	local looks = SeasonIntro.Looks
	local look = CinemaFx.blend(looks.sky, looks.sleigh, (t - 3.4) / 1.8)
	look = CinemaFx.blend(look, looks.station, (t - 7.4) / 1.8)
	-- retour à l'image normale du jeu à la fin
	return CinemaFx.blend(look, CinemaFx.Neutral, (t - (SeasonIntro.Duration - 1.2)) / 1.2)
end

-- Tremblé de caméra (degrés) : très léger, un peu plus derrière le traîneau.
function SeasonIntro.shakeAt(t: number): number
	local sleigh = math.clamp(math.min((t - 4) / 1, (8.5 - t) / 1), 0, 1)
	local fade = math.clamp((SeasonIntro.Duration - 1.2 - t) / 0.6, 0, 1)
	return (0.12 + 0.3 * sleigh) * fade
end

-- Légendes affichées au fil de la cinématique : { début, fin, texte, style }.
SeasonIntro.Captions = {
	{ from = 0.6, to = 4.6, text = "Saison " .. tostring(Season.Current.number or 1), style = "title" },
	{ from = 1.2, to = 4.6, text = Season.Current.name, style = "subtitle" },
	{ from = 5, to = 8.5, text = "Le Père Noël passe dans le coin.", style = "caption" },
	{ from = 9, to = 12.2, text = Season.Current.tiers .. " paliers. Devine les grands prix.", style = "caption" },
	{ from = 11.2, to = 12.6, text = "Menu Saison pour commencer", style = "hint" },
}

local function captionLabel(parent: Instance, caption: { [string]: any }): TextLabel
	local props: { [string]: any } = {
		Name = "Caption",
		Text = caption.text,
		AnchorPoint = Vector2.new(0.5, 0.5),
		TextTransparency = 1,
		ZIndex = 5,
		Parent = parent,
	}
	local label
	if caption.style == "title" then
		props.Size = UDim2.new(0.8, 0, 0.16, 0)
		props.Position = UDim2.fromScale(0.5, 0.36)
		props.MaxTextSize = 110
		props.StrokeThickness = 4
		props.Rotation = -2
		label = Widgets.title(props)
		CinemaFx.shine(label)
	elseif caption.style == "subtitle" then
		props.Size = UDim2.new(0.6, 0, 0.07, 0)
		props.Position = UDim2.fromScale(0.5, 0.48)
		props.TextColor3 = Theme.TextOnColor
		props.Font = Theme.FontBold
		props.MaxTextSize = 46
		props.StrokeThickness = 3
		label = Widgets.title(props)
	else
		props.Size = UDim2.new(0.8, 0, 0.055, 0)
		props.Position = UDim2.fromScale(0.5, if caption.style == "hint" then 0.82 else 0.76)
		props.TextColor3 = if caption.style == "hint" then Color3.fromRGB(255, 212, 121) else Theme.TextOnColor
		props.Font = Theme.FontBold
		props.MaxTextSize = 30
		props.StrokeThickness = 2.5
		label = Widgets.title(props)
	end
	label:SetAttribute("From", caption.from)
	label:SetAttribute("To", caption.to)
	label:SetAttribute("BaseY", label.Position.Y.Scale)
	new("UIScale", { Name = "Pop", Scale = 1, Parent = label })
	return label
end

-- Opacité d'une légende au temps t (fondu de 0,35 s à l'entrée et à la sortie).
function SeasonIntro.captionAlpha(t: number, from: number, to: number): number
	if t < from or t > to then
		return 0
	end
	return math.min(1, (t - from) / 0.35, (to - t) / 0.35)
end

-- Construit l'interface de la cinématique (bandes noires, flocons, légendes, grands prix, bouton Passer).
function SeasonIntro.build(parent: Instance): ScreenGui
	local gui = new("ScreenGui", {
		Name = "SeasonIntro",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 60,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = parent,
	})
	for _, info in { { name = "BarTop", y = 0, anchor = 0 }, { name = "BarBottom", y = 1, anchor = 1 } } do
		new("Frame", {
			Name = info.name,
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, info.anchor),
			Position = UDim2.fromScale(0, info.y),
			Size = UDim2.fromScale(1, 0),
			ZIndex = 4,
			Parent = gui,
		})
	end
	CinemaFx.vignette(gui, 1, 0.45)
	-- flocons sur trois plans : petits et nets au loin, gros, lents et flous tout près
	local flakes = new("Frame", { Name = "Snow", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = gui })
	for index = 1, 54 do
		local layer = index % 3 -- 0 loin, 1 milieu, 2 près
		local size = if layer == 0 then 3 + index % 3 elseif layer == 1 then 6 + index % 4 else 16 + (index * 5) % 14
		local flake = new("Frame", {
			Name = "Flake",
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = if layer == 2 then 0.55 + (index % 3) * 0.1 else 0.1 + (index % 4) * 0.12,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(size, size),
			Position = UDim2.fromScale(((index * 37) % 100) / 100, ((index * 53) % 100) / 100),
			ZIndex = 2,
			Parent = flakes,
		}, { Widgets.corner(size) })
		flake:SetAttribute("Layer", layer)
		if layer == 2 then
			-- bord adouci : ressemble à un flocon flou, hors de la mise au point
			new("UIGradient", {
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 0.4) }),
				Parent = flake,
			})
		end
	end
	local captions = new("Frame", { Name = "Captions", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 5, Parent = gui })
	for _, caption in SeasonIntro.Captions do
		captionLabel(captions, caption)
	end
	-- halos dorés qui tournent derrière les deux grands prix (frères des cases, dessinés dessous)
	local glows = new("Frame", {
		Name = "PrizeGlows",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(420, 220),
		Visible = false,
		ZIndex = 4,
		Parent = gui,
	})
	for index, name in { "Free", "Premium" } do
		local glow = new("Frame", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, (index * 2 - 3) * 104, 0, 105),
			Size = UDim2.fromOffset(300, 300),
			BackgroundColor3 = if name == "Free" then Color3.fromRGB(160, 230, 200) else Color3.fromRGB(255, 205, 110),
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			ZIndex = 4,
			Parent = glows,
		}, { Widgets.corner(999) })
		new("UIGradient", {
			Name = "Rays",
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.2, 0.25),
				NumberSequenceKeypoint.new(0.35, 1),
				NumberSequenceKeypoint.new(0.5, 0.4),
				NumberSequenceKeypoint.new(0.65, 1),
				NumberSequenceKeypoint.new(0.8, 0.25),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Parent = glow,
		})
		new("UIScale", { Name = "Pop", Scale = 0, Parent = glow })
	end
	-- les deux grands prix de la saison, en ombre (à deviner)
	local prizes = new("Frame", {
		Name = "Prizes",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(420, 220),
		Visible = false,
		ZIndex = 5,
		Parent = gui,
	}, { Widgets.list(28, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Center) })
	for index, track in { "free", "premium" } do
		local box = new("Frame", {
			Name = if track == "free" then "Free" else "Premium",
			BackgroundColor3 = Theme.Panel,
			BackgroundTransparency = 0.05,
			Size = UDim2.fromOffset(180, 210),
			LayoutOrder = index,
			ZIndex = 5,
			Parent = prizes,
		}, { Widgets.corner(26), Widgets.stroke(Theme.Stroke, 3, 0) })
		local viewport = Preview.new({ Size = UDim2.new(1, -16, 1, -50), Position = UDim2.fromOffset(8, 8), ZIndex = 6, Parent = box })
		Preview.set(viewport, Preview.keyFor(Season.rewardAt(track, Season.Current.tiers)), true)
		Widgets.label({
			Text = if track == "free" then "Gratuit" else "Premium",
			Font = Theme.FontBold,
			Size = UDim2.new(1, -16, 0, 30),
			Position = UDim2.new(0, 8, 1, -38),
			MaxTextSize = 22,
			ZIndex = 6,
			Parent = box,
		})
		Widgets.new("UIScale", { Name = "Pop", Scale = 0, Parent = box })
	end
	local skip = Widgets.button("Passer ›", Theme.PanelLight, {
		Name = "Skip",
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(130, 44),
		Position = UDim2.new(1, -24, 1, -24),
		Visible = false,
		ZIndex = 8,
		Parent = gui,
	})
	skip.BackgroundTransparency = 0.1
	return gui
end

-- Met l'interface à jour pour le temps t (pur affichage, testable hors Roblox).
function SeasonIntro.update(gui: ScreenGui, t: number)
	local bars = math.clamp(math.min(t / 0.6, (SeasonIntro.Duration - t) / 0.6), 0, 1) * 0.11
	for _, name in { "BarTop", "BarBottom" } do
		local bar = gui:FindFirstChild(name) :: Frame
		bar.Size = UDim2.fromScale(1, bars)
	end
	for _, label in (gui:FindFirstChild("Captions") :: Frame):GetChildren() do
		if label:IsA("TextLabel") then
			local from = label:GetAttribute("From") :: number
			local alpha = SeasonIntro.captionAlpha(t, from, label:GetAttribute("To") :: number)
			label.TextTransparency = 1 - alpha
			local outline = label:FindFirstChild("TextOutline")
			if outline and outline:IsA("UIStroke") then
				outline.Transparency = 1 - alpha
			end
			-- arrivée : léger rebond et glissement vers le haut, puis reflet sur le grand titre
			local pop = label:FindFirstChild("Pop")
			if pop and pop:IsA("UIScale") then
				pop.Scale = CinemaFx.pop((t - from) / 0.5)
			end
			local baseY = label:GetAttribute("BaseY")
			if typeof(baseY) == "number" then
				label.Position = UDim2.fromScale(0.5, baseY + (1 - alpha) * 0.02)
			end
			local shine = label:FindFirstChild("ShineText")
			local gradient = shine and shine:FindFirstChild("Shine")
			if gradient and gradient:IsA("UIGradient") then
				CinemaFx.sweep(gradient, (t - from - 0.6) / 0.7)
			end
		end
	end
	local prizes = gui:FindFirstChild("Prizes") :: Frame
	prizes.Visible = t >= 9 and t < 12.4
	local glows = gui:FindFirstChild("PrizeGlows") :: Frame
	glows.Visible = prizes.Visible
	for index, name in { "Free", "Premium" } do
		local box = prizes:FindFirstChild(name) :: Frame
		local pop = box:FindFirstChild("Pop") :: UIScale
		local k = math.clamp((t - 9.1 - (index - 1) * 0.35) / 0.4, 0, 1)
		pop.Scale = if k <= 0 then 0 else math.min(1.08, 1 - (1 - k) ^ 3 + math.sin(k * math.pi) * 0.12)
		local glow = glows:FindFirstChild(name) :: Frame
		local rays = glow:FindFirstChild("Rays") :: UIGradient
		rays.Rotation = (t * 40 + index * 45) % 360
		glow.BackgroundTransparency = 0.3 + 0.15 * math.sin(t * 3 + index);
		(glow:FindFirstChild("Pop") :: UIScale).Scale = pop.Scale
	end
	for index, flake in (gui:FindFirstChild("Snow") :: Frame):GetChildren() do
		if flake:IsA("Frame") then
			local layer = (flake:GetAttribute("Layer") or 1) :: number
			local speed = (0.035 + (index % 5) * 0.008) * (1 + layer * 0.6)
			local sway = 0.006 * (1 + layer)
			local x0 = ((index * 37) % 100) / 100
			local y0 = ((index * 53) % 100) / 100
			flake.Position = UDim2.fromScale(x0 + math.sin(t * (0.6 + layer * 0.2) + index) * sway, (y0 + t * speed) % 1.08 - 0.05)
		end
	end
	local skip = gui:FindFirstChild("Skip") :: TextButton
	skip.Visible = t >= SeasonIntro.SkipAfter and t < SeasonIntro.Duration - 0.8
end

-- Textes flottants de la carte cachés pendant la cinématique (partagé avec LaunchIntro).
SeasonIntro.hideMapLabels = LaunchIntro.hideMapLabels
SeasonIntro.showMapLabels = LaunchIntro.showMapLabels

local activeFx: CinemaFx.Fx? = nil
local sleighTrail: Attachment? = nil

local function finish(gui: ScreenGui?, connection: RBXScriptConnection?)
	if done then
		return
	end
	done = true
	playing = false
	if activeFx then
		CinemaFx.stop(activeFx)
		activeFx = nil
	end
	if sleighTrail then
		sleighTrail:Destroy()
		sleighTrail = nil
	end
	Audio.setMusicOverride(nil)
	SeasonIntro.showMapLabels()
	if connection then
		connection:Disconnect()
	end
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
	end
	if gui then
		gui:Destroy()
	end
	if Hud.gui then
		Hud.gui.Enabled = true
	end
	Net.get("SeasonAction"):FireServer("introSeen")
	finished:Fire()
end

-- Joue la cinématique. home : caméra du joueur à retrouver à la fin (sinon la caméra actuelle).
function SeasonIntro.play(home: CFrame?)
	if playing or done then
		return
	end
	local camera = Workspace.CurrentCamera
	local playerGui = player:FindFirstChild("PlayerGui")
	if not camera or not playerGui then
		finish(nil, nil)
		return
	end
	playing = true
	local homeFrame = home or camera.CFrame
	local gui = SeasonIntro.build(playerGui)
	if Hud.gui then
		Hud.gui.Enabled = false -- l'interface du jeu revient à la fin
	end
	camera.CameraType = Enum.CameraType.Scriptable
	SeasonIntro.hideMapLabels(Workspace)
	Audio.setMusicOverride("Christmas")
	local fx = CinemaFx.start(Lighting)
	activeFx = fx
	-- traînée de poussière d'étoiles derrière le traîneau, le temps de la cinématique
	local sleighModel = SkyController.sleighModel()
	local anchor = sleighModel and (sleighModel.PrimaryPart or sleighModel:FindFirstChildWhichIsA("BasePart"))
	if anchor then
		local attachment = Instance.new("Attachment")
		attachment.Name = "IntroTrail"
		attachment.Parent = anchor
		local trail = CinemaFx.emitter(attachment, "stardust")
		trail.Enabled = true
		sleighTrail = attachment
	end
	local bells = false
	local laughed = false
	local started = os.clock()
	local connection: RBXScriptConnection? = nil
	local skip = gui:FindFirstChild("Skip") :: TextButton
	Widgets.onClick(skip, function()
		-- fondu rapide vers la caméra du joueur
		local fade = new("Frame", {
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 20,
			Parent = gui,
		})
		TweenService:Create(fade, TweenInfo.new(0.25), { BackgroundTransparency = 0 }):Play()
		task.delay(0.3, function()
			finish(gui, connection)
		end)
	end)
	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= SeasonIntro.Duration then
			finish(gui, connection)
			return
		end
		if not bells and t >= SeasonIntro.BellsAt then
			bells = true
			Audio.play("SleighBells")
		end
		if not laughed and t >= SeasonIntro.LaughAt then
			laughed = true
			Audio.play("SantaLaugh")
		end
		local eye, target = SeasonIntro.cameraAt(t, SkyController.sleighFrame(), homeFrame)
		camera.CFrame = CFrame.lookAt(eye, target) * CinemaFx.shake(t, SeasonIntro.shakeAt(t))
		local look = SeasonIntro.lookAt(t)
		look.focus = (eye - target).Magnitude
		CinemaFx.apply(fx, look)
		SeasonIntro.update(gui, t)
	end)
end

-- Attend que la cinématique soit finie (ou qu'elle ne se joue pas). Rend la main tout de suite si rien à jouer.
function SeasonIntro.wait()
	if not done then
		finished.Event:Wait()
	end
end

function SeasonIntro.isDone(): boolean
	return done
end

-- Après l'écran de chargement : cinématique de lancement, puis celle de la saison si elle est en cours.
-- « Passer » sur la première saute les deux.
function SeasonIntro.init()
	task.spawn(function()
		local playerGui = player:WaitForChild("PlayerGui")
		-- l'écran de chargement (ReplicatedFirst) se détruit en se fermant
		local waited = 0
		while playerGui:FindFirstChild("LoadingScreen") and waited < 130 do
			waited += task.wait(0.2)
		end
		task.wait(0.3)
		local season = SeasonIntro.shouldPlay(Workspace:GetServerTimeNow())
		local ok, err = pcall(LaunchIntro.play, season)
		if not ok then
			warn("[LaunchIntro] " .. tostring(err))
			LaunchIntro.showMapLabels()
		end
		if season and ok and not LaunchIntro.skipped then
			SeasonIntro.play(LaunchIntro.home)
		else
			local camera = Workspace.CurrentCamera
			if camera then
				camera.CameraType = Enum.CameraType.Custom
			end
			if Hud.gui then
				Hud.gui.Enabled = true
			end
			done = true
			finished:Fire()
		end
	end)
end

return SeasonIntro
