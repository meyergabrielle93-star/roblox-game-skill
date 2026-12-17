--[[
	IntroStage — la base filmée par la cinématique de lancement.

	Une vraie base (sol, clôture, portail, ligne de production, coffre, tour du QG) avec quelques
	bâtiments, plus ceux qui « sortent du sol » pendant le plan 1. Construite une fois au démarrage
	dans ReplicatedStorage : chaque joueur la copie dans son Workspace le temps de la cinématique,
	puis la détruit. Rien n'est interactif (pas de prompts, pas de textes flottants, pas de collisions).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Intro = require(Shared.Intro)
local Items = require(Shared.Items)

local ModelLibrary = require(script.Parent.ModelLibrary)
local WorldBuilder = require(script.Parent.WorldBuilder)
local Realism = require(script.Parent.Realism)

local IntroStage = {}

IntroStage.PadColor = Color3.fromRGB(255, 196, 92)

-- Construit la scène dans parent (sans la publier). Renvoie le modèle.
function IntroStage.build(parent: Instance): Model
	local holder = Instance.new("Folder")
	local origin = Intro.stageOrigin()
	local slot = WorldBuilder.buildPlot(holder, Intro.PlotIndex, origin)
	local model = slot.model
	model.Name = Intro.FolderName
	model:SetAttribute("Origin", origin)
	model:SetAttribute("TeamColor", slot.color)

	-- bâtiments déjà construits
	for _, id in Intro.Built do
		local item = Items.ById[id]
		if item then
			ModelLibrary.buildItem(slot.buildings, origin, item, slot.color)
		end
	end
	-- bâtiments qui apparaîtront, et leurs boutons d'achat
	local appear = Instance.new("Folder")
	appear.Name = "Appear"
	appear.Parent = model
	local keep: { [string]: boolean } = {}
	for _, id in Intro.Builds do
		local item = Items.ById[id]
		if item then
			ModelLibrary.buildItem(appear, origin, item, slot.color)
			keep[id] = true
		end
	end
	for id, pad in slot.pads do
		if keep[id] then
			pad.Color = IntroStage.PadColor
		else
			pad:Destroy()
		end
	end
	slot.claimPad:Destroy()
	for _, label in slot.signLabels do
		label.Text = "Base " .. Intro.PlotIndex
	end

	-- sol de sable sous la base (au-delà des montagnes, le sol de la carte s'arrête plus loin)
	local ground = ModelLibrary.vcyl(model, CFrame.new(origin.Position.X, -1, origin.Position.Z), 2, 560, {
		Name = "StageGround",
		Color = Color3.fromRGB(172, 104, 68), -- même ocre que le sol de la carte
		Material = Enum.Material.Sand,
	})
	ground.CastShadow = false
	ground:SetAttribute("KeepStyle", true) -- déjà l'ocre du sol de la carte

	-- rien d'interactif : c'est un décor
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("ProximityPrompt") or descendant:IsA("BillboardGui") or descendant:IsA("Script") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
		end
	end
	-- style réaliste, comme sur la carte (la couleur de l'équipe et les boutons restent)
	local keepColors = table.clone(ModelLibrary.Palette)
	table.insert(keepColors, slot.color)
	table.insert(keepColors, IntroStage.PadColor)
	Realism.apply(model, keepColors)
	model.Parent = parent
	holder:Destroy()
	return model
end

-- Construit la scène dans ReplicatedStorage (une seule fois).
function IntroStage.publish(): Model
	local existing = ReplicatedStorage:FindFirstChild(Intro.FolderName)
	if existing and existing:IsA("Model") then
		return existing
	end
	return IntroStage.build(ReplicatedStorage)
end

return IntroStage
