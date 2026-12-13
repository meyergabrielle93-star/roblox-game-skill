--[[
	ElevatorService — ascenseur de la tour du QG.

	Chaque niveau construit a un panneau d'ascenseur avec deux boutons (ProximityPrompt) :
	« Monter » (E) et « Descendre » (F). Ils emmènent au niveau construit juste au-dessus ou
	au-dessous (sous-sol -> rez-de-chaussée -> étages -> toit terrasse).
	Les panneaux sont créés avec les niveaux (WorldBuilder pour le sous-sol et le rez-de-chaussée,
	ModelLibrary pour les étages achetés) ; ce service n'a qu'à écouter les boutons.

	Tout le monde peut prendre l'ascenseur (y compris les pilleurs) : la tour fait partie de la base.
]]

local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Items = require(Shared.Items)

local RateLimiter = require(script.Parent.RateLimiter)

local ElevatorService = {}

ElevatorService.UpName = "ElevatorUp"
ElevatorService.DownName = "ElevatorDown"

local plots: { any } = {}

local function owned(plot: any): { [string]: boolean }
	return if plot.base then plot.base.owned else {}
end

-- Niveau d'arrivée quand on appuie sur un bouton du niveau `level` (nil : impossible).
function ElevatorService.destination(ownedItems: { [string]: boolean }, level: number, up: boolean): number?
	if up then
		local target = level + 1
		if target <= Items.Layout.Tower.roofLevel and Economy.levelBuilt(ownedItems, target) then
			return target
		end
		return nil
	end
	if level > -1 then
		return level - 1
	end
	return nil
end

-- Où l'on arrive : sur le palier, devant l'ascenseur, tourné vers le niveau.
function ElevatorService.landing(plot: any, level: number): CFrame
	local landing = Items.Layout.Tower.landing
	return plot.slot.origin
		* CFrame.new(landing.x, Items.levelY(level) + 3.5, landing.z)
		* CFrame.Angles(0, math.pi / 2, 0)
end

-- Active ou grise les boutons « Monter » selon les niveaux construits.
function ElevatorService.refresh(plot: any)
	local ownedItems = owned(plot)
	for _, descendant in plot.slot.model:GetDescendants() do
		if descendant:IsA("ProximityPrompt") and descendant.Name == ElevatorService.UpName then
			local level = descendant:GetAttribute("Level")
			descendant.Enabled = typeof(level) == "number" and ElevatorService.destination(ownedItems, level, true) ~= nil
		end
	end
end

local function plotOf(prompt: Instance): any?
	for _, plot in plots do
		if prompt:IsDescendantOf(plot.slot.model) then
			return plot
		end
	end
	return nil
end

function ElevatorService.use(player: Player, prompt: ProximityPrompt)
	local up = prompt.Name == ElevatorService.UpName
	if not up and prompt.Name ~= ElevatorService.DownName then
		return
	end
	local level = prompt:GetAttribute("Level")
	local plot = plotOf(prompt)
	if typeof(level) ~= "number" or not plot then
		return
	end
	local target = ElevatorService.destination(owned(plot), level, up)
	local character = player.Character
	if not target or not character or not RateLimiter.allow(player, "Elevator", 0.8) then
		return
	end
	character:PivotTo(ElevatorService.landing(plot, target))
end

function ElevatorService.init(allPlots: { any })
	plots = allPlots
	ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
		if prompt.Name == ElevatorService.UpName or prompt.Name == ElevatorService.DownName then
			ElevatorService.use(player, prompt)
		end
	end)
	for _, plot in plots do
		ElevatorService.refresh(plot)
	end
end

return ElevatorService
