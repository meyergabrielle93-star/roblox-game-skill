--[[
	TutorialController — l'affichage du tutoriel des nouveaux joueurs (station d'entraînement).

	Tout l'état vient du serveur (attributs du joueur) :
	  TutorialStep       étape en cours ("" = pas de tutoriel)
	  TutorialStation    nom de la station dans Workspace.Tutorial
	  TutorialCredits    crédits d'entraînement (portefeuille)
	  TutorialVault      crédits dans le coffre de la station
	  TutorialScientist  scientifique obtenu dans le paquet de bienvenue

	À l'écran : NOVA qui parle (texte qui s'écrit), l'objectif en cours, des pastilles de progression,
	les crédits d'entraînement, une flèche qui rebondit au-dessus de la cible, un bouton « Passer », et
	à la fin le DIPLÔME avec la prime. Le tutoriel attend la fin de la cinématique de la saison.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Format = require(Shared.Format)
local Net = require(Shared.Net)
local Research = require(Shared.Research)
local Tutorial = require(Shared.Tutorial)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local SeasonIntro = require(script.Parent.SeasonIntro)
local Audio = require(script.Parent.Audio)

local new = Widgets.new
local player = Players.LocalPlayer

local TutorialController = {}

TutorialController.TypeSpeed = 55 -- caractères par seconde pour le texte de NOVA
TutorialController.SkipConfirm = 4 -- secondes pour confirmer « Passer »

-- Étapes qui comptent dans les pastilles (on ne montre pas « welcome »)
local function dotSteps(): { string }
	local list = {}
	for _, step in Tutorial.Steps do
		if step.id ~= "welcome" then
			table.insert(list, step.id)
		end
	end
	return list
end
TutorialController.Dots = dotSteps()

-- Texte de l'objectif, avec le prix si c'est une construction.
function TutorialController.goalText(stepId: string, credits: number): string
	local step = Tutorial.StepById[stepId]
	if not step then
		return ""
	end
	if step.item then
		local cost = Tutorial.cost(step.item)
		if cost <= 0 then
			return step.goal .. " · gratuit"
		elseif credits >= cost then
			return step.goal .. " · " .. Format.credits(cost)
		end
		return step.goal .. " · " .. Format.credits(cost) .. " · vide le coffre"
	end
	return step.goal
end

-- Quelle pièce de la station montrer avec la flèche pour cette étape.
function TutorialController.targetFor(stepId: string, station: Instance?): BasePart?
	if not station then
		return nil
	end
	local step = Tutorial.StepById[stepId]
	local function part(instance: Instance?): BasePart?
		if instance and instance:IsA("BasePart") then
			return instance
		end
		return nil
	end
	local static = station:FindFirstChild("Static")
	if step and step.item then
		local pads = station:FindFirstChild("Pads")
		return part(pads and pads:FindFirstChild(step.item))
	elseif stepId == "collect" or stepId == "watch" then
		local vault = static and static:FindFirstChild("Vault")
		return part(vault and vault:FindFirstChild("Door"))
	elseif stepId == "raid" then
		local drone = station:FindFirstChild("RaidDrone")
		return part(drone and drone:FindFirstChild("Body"))
	elseif stepId == "pack" then
		local stand = static and static:FindFirstChild("WelcomePack")
		return part(stand and stand:FindFirstChild("Column"))
	end
	return nil
end

-- Interface ----------------------------------------------------------------------------------------------

function TutorialController.build(parent: Instance): ScreenGui
	local gui = new("ScreenGui", {
		Name = "Tutorial",
		ResetOnSpawn = false,
		DisplayOrder = 5,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = parent,
	})

	-- Objectif (haut, centre)
	local goal = new("Frame", {
		Name = "Goal",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(460, 64),
		BackgroundColor3 = Theme.Panel,
		Parent = gui,
	}, { Widgets.corner(18), Widgets.stroke(Theme.Stroke, 2.5, 0) })
	Hud.scaled(goal)
	Hud.addSnowCap(goal)
	Widgets.label({
		Name = "Text",
		Text = "",
		Font = Theme.FontBold,
		TextColor3 = Theme.Ink,
		Position = UDim2.fromOffset(14, 6),
		Size = UDim2.new(1, -28, 0, 30),
		MaxTextSize = 22,
		Parent = goal,
	})
	local dots = new("Frame", {
		Name = "Dots",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.new(1, -28, 0, 14),
		BackgroundTransparency = 1,
		Parent = goal,
	}, {
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 7),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for index, stepId in TutorialController.Dots do
		local step = Tutorial.StepById[stepId]
		new("Frame", {
			Name = "Dot" .. index,
			LayoutOrder = index,
			Size = if step.item then UDim2.fromOffset(14, 14) else UDim2.fromOffset(10, 10),
			BackgroundColor3 = Theme.Background,
			Parent = dots,
		}, { Widgets.corner(7), Widgets.stroke(Theme.Stroke, 1.5, 0) })
	end

	-- Crédits d'entraînement (haut, droite)
	local wallet = new("Frame", {
		Name = "Wallet",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(220, 74),
		BackgroundColor3 = Theme.Panel,
		Parent = gui,
	}, { Widgets.corner(16), Widgets.stroke(Theme.Stroke, 2.5, 0), Widgets.list(0) })
	Hud.scaled(wallet)
	Widgets.label({
		Name = "Caption",
		Text = "Crédits d'entraînement",
		Font = Theme.FontBold,
		TextColor3 = Theme.TextDim,
		Size = UDim2.new(1, -16, 0, 20),
		MaxTextSize = 13,
		LayoutOrder = 1,
		Parent = wallet,
	})
	Widgets.label({
		Name = "Credits",
		Text = "0",
		Font = Theme.FontBlack,
		TextColor3 = Theme.Gold,
		Size = UDim2.new(1, -16, 0, 28),
		MaxTextSize = 26,
		LayoutOrder = 2,
		Parent = wallet,
	})
	Widgets.label({
		Name = "Vault",
		Text = "",
		TextColor3 = Theme.Text,
		Size = UDim2.new(1, -16, 0, 20),
		MaxTextSize = 15,
		LayoutOrder = 3,
		Parent = wallet,
	})

	-- Passer le tutoriel (haut, gauche)
	local skip = Widgets.button("Passer", Theme.PanelLight, {
		Name = "Skip",
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.fromOffset(120, 34),
		Parent = gui,
	})
	Hud.scaled(skip)

	-- NOVA (bas, centre)
	local nova = new("Frame", {
		Name = "Nova",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -18),
		Size = UDim2.fromOffset(640, 128),
		BackgroundColor3 = Theme.Panel,
		Parent = gui,
	}, { Widgets.corner(22), Widgets.stroke(Theme.Stroke, 2.5, 0) })
	Hud.scaled(nova)
	Hud.addSnowCap(nova)
	local avatar = new("Frame", {
		Name = "Avatar",
		Position = UDim2.fromOffset(16, 16),
		Size = UDim2.fromOffset(96, 96),
		BackgroundColor3 = Theme.tint(Theme.Accent, 0.55),
		Parent = nova,
	}, { Widgets.corner(48), Widgets.stroke(Theme.Accent, 3, 0) })
	Widgets.label({
		Name = "Face",
		Text = "🤖",
		Size = UDim2.fromScale(1, 1),
		MaxTextSize = 56,
		Parent = avatar,
	})
	Widgets.label({
		Name = "Name",
		Text = "NOVA",
		Font = Theme.FontBlack,
		TextColor3 = Theme.Accent,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(128, 10),
		Size = UDim2.fromOffset(200, 24),
		MaxTextSize = 20,
		Parent = nova,
	})
	Widgets.label({
		Name = "Speech",
		Text = "",
		TextColor3 = Theme.Ink,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(128, 36),
		Size = UDim2.new(1, -144, 1, -46),
		MaxTextSize = 18,
		Parent = nova,
	})
	local continue = Widgets.button("OK", Theme.Mint, {
		Name = "Continue",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -14, 1, -10),
		Size = UDim2.fromOffset(150, 38),
		Visible = false,
		Parent = nova,
	})
	continue.ZIndex = 3

	-- Diplôme (au centre, à la fin)
	local diploma = new("Frame", {
		Name = "Diploma",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.48),
		Size = UDim2.fromOffset(520, 380),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		Parent = gui,
	}, { Widgets.corner(26), Widgets.stroke(Theme.Stroke, 3, 0) })
	Hud.scaled(diploma)
	Hud.addSnowCap(diploma)
	Widgets.title({
		Name = "Title",
		Text = "Diplôme",
		TextColor3 = Theme.TitleFill,
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 50),
		MaxTextSize = 44,
		Parent = diploma,
	})
	Widgets.label({
		Name = "Commander",
		Text = "",
		Font = Theme.FontBold,
		TextColor3 = Theme.Ink,
		Position = UDim2.fromOffset(20, 78),
		Size = UDim2.new(1, -40, 0, 28),
		MaxTextSize = 22,
		Parent = diploma,
	})
	Widgets.label({
		Name = "PrizeCaption",
		Text = "Ta prime t'attend dans ta base",
		TextColor3 = Theme.TextDim,
		Position = UDim2.fromOffset(20, 112),
		Size = UDim2.new(1, -40, 0, 22),
		MaxTextSize = 16,
		Parent = diploma,
	})
	local prizes = new("Frame", {
		Name = "Prizes",
		Position = UDim2.fromOffset(30, 142),
		Size = UDim2.new(1, -60, 0, 130),
		BackgroundTransparency = 1,
		Parent = diploma,
	}, {
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 18),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local function prizeCard(name: string, order: number, icon: string, color: Color3)
		local card = new("Frame", {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.fromOffset(200, 130),
			BackgroundColor3 = Theme.tint(color, 0.7),
			Parent = prizes,
		}, { Widgets.corner(18), Widgets.stroke(Theme.tint(color, 0.1), 2.5, 0) })
		Widgets.label({
			Name = "Icon",
			Text = icon,
			Position = UDim2.fromOffset(0, 8),
			Size = UDim2.new(1, 0, 0, 52),
			MaxTextSize = 44,
			Parent = card,
		})
		Widgets.label({
			Name = "Value",
			Text = "",
			Font = Theme.FontBlack,
			TextColor3 = Theme.tint(color, -0.45),
			Position = UDim2.fromOffset(8, 64),
			Size = UDim2.new(1, -16, 0, 28),
			MaxTextSize = 22,
			Parent = card,
		})
		Widgets.label({
			Name = "Detail",
			Text = "",
			TextColor3 = Theme.TextDim,
			Position = UDim2.fromOffset(8, 94),
			Size = UDim2.new(1, -16, 0, 26),
			MaxTextSize = 14,
			Parent = card,
		})
	end
	prizeCard("Credits", 1, "💰", Theme.Gold)
	prizeCard("Scientist", 2, "🧪", Theme.Accent)
	Widgets.button("Descendre sur la planète", Theme.Pink, {
		Name = "Land",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -20),
		Size = UDim2.fromOffset(320, 52),
		Parent = diploma,
	})

	return gui
end

-- Met l'écran à jour selon l'état (sans le texte de NOVA, écrit à part).
function TutorialController.render(gui: ScreenGui, state: { step: string, credits: number, vault: number, scientist: string })
	local step = state.step
	gui.Enabled = step ~= ""
	if step == "" then
		return
	end
	local goal = gui:FindFirstChild("Goal") :: Frame
	local goalText = goal:FindFirstChild("Text") :: TextLabel
	goalText.Text = TutorialController.goalText(step, state.credits)

	-- pastilles : faites (menthe), en cours (rose), à venir (crème)
	local current = table.find(TutorialController.Dots, step) or 0
	local dots = goal:FindFirstChild("Dots") :: Frame
	for index in TutorialController.Dots do
		local dot = dots:FindFirstChild("Dot" .. index) :: Frame
		dot.BackgroundColor3 = if index < current
			then Theme.Mint
			elseif index == current then Theme.Pink
			else Theme.Background
	end

	local wallet = gui:FindFirstChild("Wallet") :: Frame
	local creditsLabel = wallet:FindFirstChild("Credits") :: TextLabel
	local vaultLabel = wallet:FindFirstChild("Vault") :: TextLabel
	creditsLabel.Text = Format.credits(math.floor(state.credits))
	vaultLabel.Text = "Coffre : " .. Format.credits(math.floor(state.vault))

	local nova = gui:FindFirstChild("Nova") :: Frame
	local continue = nova:FindFirstChild("Continue") :: TextButton
	continue.Visible = step == "welcome"

	local diploma = gui:FindFirstChild("Diploma") :: Frame
	local graduating = step == "graduate"
	if graduating and not diploma.Visible then
		Audio.play("Diploma")
	end
	diploma.Visible = graduating
	nova.Visible = not graduating
	goal.Visible = not graduating
	wallet.Visible = not graduating
	local skip = gui:FindFirstChild("Skip") :: TextButton
	skip.Visible = not graduating
	if graduating then
		local commander = diploma:FindFirstChild("Commander") :: TextLabel
		commander.Text = "Commandant " .. player.DisplayName
		local prizes = diploma:FindFirstChild("Prizes") :: Frame
		local function setText(card: Frame, name: string, value: string)
			local label = card:FindFirstChild(name)
			if label and label:IsA("TextLabel") then
				label.Text = value
			end
		end
		local creditsCard = prizes:FindFirstChild("Credits") :: Frame
		setText(creditsCard, "Value", Format.credits(Tutorial.graduationCredits()))
		setText(creditsCard, "Detail", "de quoi tout reconstruire")
		local scientistCard = prizes:FindFirstChild("Scientist") :: Frame
		local kind = Research.ScientistById[state.scientist]
		local rarity = kind and Research.RarityById[kind.rarity]
		scientistCard.Visible = kind ~= nil
		if kind then
			setText(scientistCard, "Value", kind.name)
			setText(scientistCard, "Detail", if rarity then rarity.name .. " · " .. kind.title else kind.title)
		end
	end
end

-- Flèche qui rebondit au-dessus de la cible ---------------------------------------------------------------

local function buildArrow(): BillboardGui
	local billboard = new("BillboardGui", {
		Name = "TutorialArrow",
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(70, 90),
		StudsOffset = Vector3.new(0, 6, 0),
		LightInfluence = 0,
		Enabled = false,
	})
	Widgets.label({
		Name = "Arrow",
		Text = "⬇",
		Font = Theme.FontBlack,
		TextColor3 = Theme.Pink,
		TextStrokeColor3 = Theme.Ink,
		TextStrokeTransparency = 0.2,
		Size = UDim2.fromScale(1, 1),
		MaxTextSize = 64,
		Parent = billboard,
	})
	return billboard
end

-- Boucle ---------------------------------------------------------------------------------------------

function TutorialController.init()
	local gui = TutorialController.build(player:WaitForChild("PlayerGui"))
	local arrow = buildArrow()
	arrow.Parent = gui

	local nova = gui:FindFirstChild("Nova") :: Frame
	local speech = nova:FindFirstChild("Speech") :: TextLabel
	local continue = nova:FindFirstChild("Continue") :: TextButton
	local skip = gui:FindFirstChild("Skip") :: TextButton
	local diploma = gui:FindFirstChild("Diploma") :: Frame
	local land = diploma:FindFirstChild("Land") :: TextButton

	local remote = Net.get("Tutorial")
	local spokenStep = ""
	local spokenAt = 0
	local voice: Sound? = nil -- voix de NOVA en cours
	local voiced = false -- déjà parlé pour cette phrase
	local skipArmedAt = -math.huge
	local active = false

	Widgets.onClick(continue, function()
		remote:FireServer("continue")
	end)
	Widgets.onClick(land, function()
		remote:FireServer("graduate")
	end)
	Widgets.onClick(skip, function()
		local now = os.clock()
		if now - skipArmedAt < TutorialController.SkipConfirm then
			remote:FireServer("skip")
			skipArmedAt = -math.huge
		else
			skipArmedAt = now
		end
	end)
	-- un clic sur la bulle de NOVA termine d'écrire le texte d'un coup
	nova.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			spokenAt = -math.huge
		end
	end)

	local function number(name: string): number
		local value = player:GetAttribute(name)
		return if typeof(value) == "number" then value else 0
	end
	local function text(name: string): string
		local value = player:GetAttribute(name)
		return if typeof(value) == "string" then value else ""
	end

	-- le tutoriel attend la fin de la cinématique de la saison
	task.spawn(function()
		SeasonIntro.wait()
		RunService.RenderStepped:Connect(function()
			local step = text("TutorialStep")
			local inTutorial = step ~= ""
			if inTutorial ~= active then
				active = inTutorial
				Hud.setTutorialMode(inTutorial)
				if not inTutorial then
					spokenStep = ""
					arrow.Enabled = false
				end
			end
			TutorialController.render(gui, {
				step = step,
				credits = number("TutorialCredits"),
				vault = number("TutorialVault"),
				scientist = text("TutorialScientist"),
			})
			if not inTutorial then
				return
			end

			-- NOVA écrit son texte petit à petit
			local line = Tutorial.StepById[step]
			if step ~= spokenStep then
				spokenStep = step
				spokenAt = os.clock()
				voiced = false
				if voice then
					voice:Stop()
					voice = nil
				end
			end
			if line then
				local count = math.floor((os.clock() - spokenAt) * TutorialController.TypeSpeed)
				local full = line.nova
				local total = utf8.len(full) or #full
				speech.Text = if count >= total
					then full
					else string.sub(full, 1, (utf8.offset(full, count + 1) or 1) - 1)
				-- NOVA « parle » pendant qu'elle écrit sa phrase, et se tait à la fin
				if count < total and not voice and not voiced then
					voiced = true
					voice = Audio.play("NovaTalk")
				elseif count >= total and voice then
					voice:Stop()
					voice = nil
				end
			end

			skip.Text = if os.clock() - skipArmedAt < TutorialController.SkipConfirm
				then "Vraiment ?"
				else "Passer"

			-- flèche au-dessus de la cible, qui rebondit
			local folder = Workspace:FindFirstChild("Tutorial")
			local station = folder and folder:FindFirstChild(text("TutorialStation"))
			local target = TutorialController.targetFor(step, station)
			arrow.Adornee = target
			arrow.Enabled = target ~= nil
			arrow.StudsOffset = Vector3.new(0, 6 + math.abs(math.sin(os.clock() * 4)) * 1.5, 0)
		end)
	end)
end

return TutorialController
