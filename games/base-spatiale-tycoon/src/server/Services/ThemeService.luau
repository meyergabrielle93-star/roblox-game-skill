--[[
	ThemeService — applique le thème choisi (Themes.luau) à une base.

	Le thème recolore toutes les pièces de la base qui portent la couleur « néon » actuelle
	(bordures, murs d'énergie, allée, portail, coffre, labo, bâtiments) et change le sol.
	Il ne touche pas à la couleur d'équipe : cercle de la base, nom sur le portail, drapeau de l'Arène.

	SetTheme(themeId) : un membre de l'équipe choisit un thème dont il possède le pass
	(ou le thème Standard). Le thème est sauvegardé avec la base.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Themes = require(Shared.Themes)

local RateLimiter = require(script.Parent.RateLimiter)
local ThemeDecor = require(script.Parent.ThemeDecor)

local ThemeService = {}

local PlotService
local notify: (player: Player, text: string, kind: string?) -> ()

-- Couleur des néons d'une base avec un thème donné.
function ThemeService.accentFor(plot: any, themeId: string?): Color3
	local theme = Themes.ById[themeId or Themes.Default] or Themes.ById[Themes.Default]
	local accent = theme.accent
	if accent then
		return Color3.fromRGB(accent[1], accent[2], accent[3])
	end
	return plot.slot.color
end

-- Couleur des néons actuellement affichée (sert aussi aux nouveaux bâtiments).
function ThemeService.accent(plot: any): Color3
	return plot.accent or plot.slot.color
end

local function sameColor(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.01
end

-- Pièces jamais recolorées : la couleur d'équipe et ce qui a sa propre couleur.
local function isExcluded(instance: Instance, plot: any): boolean
	local slot = plot.slot
	if instance == slot.claimPad then
		return true
	end
	for _, folder in { slot.model:FindFirstChild("Pads"), slot.drops, slot.meteors, slot.lab.scientists } do
		if folder and instance:IsDescendantOf(folder) then
			return true
		end
	end
	return false
end

local function recolor(plot: any, from: Color3, to: Color3)
	if sameColor(from, to) then
		return
	end
	for _, instance in plot.slot.model:GetDescendants() do
		if isExcluded(instance, plot) then
			continue
		end
		if instance:IsA("BasePart") then
			if sameColor(instance.Color, from) then
				instance.Color = to
			end
		elseif instance:IsA("Light") then
			if sameColor(instance.Color, from) then
				instance.Color = to
			end
		end
	end
end

-- Applique le thème de la base (ou le thème Standard si le terrain est libre).
function ThemeService.apply(plot: any)
	local themeId = if plot.base then plot.base.theme else Themes.Default
	local theme = Themes.ById[themeId] or Themes.ById[Themes.Default]
	local target = ThemeService.accentFor(plot, theme.id)
	-- le décor du thème précédent part avant la recoloration
	ThemeDecor.clear(plot.slot.model)
	recolor(plot, ThemeService.accent(plot), target)
	plot.accent = target
	local floor = plot.slot.model.PrimaryPart
	if floor then
		floor.Color = Color3.fromRGB(theme.floorColor[1], theme.floorColor[2], theme.floorColor[3])
		local ok, material = pcall(function()
			return (Enum.Material :: any)[theme.floorMaterial]
		end)
		floor.Material = if ok and material then material else Enum.Material.DiamondPlate
	end
	ThemeDecor.apply(plot.slot.model, theme.decor)
	plot.slot.model:SetAttribute("Theme", theme.id)
end

-- Un membre de l'équipe choisit un thème.
function ThemeService.choose(player: Player, themeId: unknown)
	if typeof(themeId) ~= "string" or not Themes.ById[themeId] then
		return
	end
	local plot = PlotService.getPlot(player)
	if not plot or plot.status ~= "active" or not plot.base then
		return
	end
	local allowed = Themes.canUse(themeId, function(key)
		return player:GetAttribute("Pass_" .. key) == true
	end, function(id)
		return player:GetAttribute("Cosmetic_" .. id) == true
	end)
	if not allowed then
		local theme = Themes.ById[themeId]
		notify(player, if theme.cosmetic
			then "Ce thème est une récompense du passe de saison 🎄."
			else "Tu n'as pas encore ce thème : il est dans la Boutique 🛒.", "error")
		return
	end
	if plot.base.theme == themeId then
		return
	end
	plot.base.theme = themeId
	ThemeService.apply(plot)
	local theme = Themes.ById[themeId]
	for _, member in plot.members do
		notify(member, "🎨 " .. player.DisplayName .. " a appliqué le " .. string.lower(theme.name) .. " à la base !", "success")
	end
end

function ThemeService.init(deps: { PlotService: any, notify: any })
	PlotService = deps.PlotService
	notify = deps.notify
	Net.get("SetTheme").OnServerEvent:Connect(function(player, themeId)
		if RateLimiter.allow(player, "SetTheme", 1) then
			ThemeService.choose(player, themeId)
		end
	end)
end

return ThemeService
