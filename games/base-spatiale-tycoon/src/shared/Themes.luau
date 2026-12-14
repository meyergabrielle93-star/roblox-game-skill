--[[
	Themes — thèmes de base (game passes « Thème Or / Glace / Lave »).

	Un thème change les néons, les murs d'énergie, les allées et les bâtiments de la base,
	ainsi que le sol. Il ne change PAS la couleur d'équipe (cercle de la base, drapeau de l'Arène,
	nom sur le portail) : on reconnaît toujours chaque équipe.
	Le thème choisi est sauvegardé avec la base ; n'importe quel membre qui possède le pass peut l'appliquer.
]]

local Themes = {}

export type Theme = {
	id: string,
	name: string,
	passKey: string?, -- game pass requis (nil = gratuit)
	cosmetic: string?, -- ou objet de saison requis (Season.Cosmetics), jamais en vente ensuite
	description: string,
	accent: { number }?, -- couleur des néons (nil = couleur de l'équipe)
	floorColor: { number },
	floorMaterial: string, -- nom d'un Enum.Material
	decor: string?, -- décor ajouté à la base (ThemeDecor), en plus des couleurs
}

Themes.List = {
	{
		id = "default",
		name = "Standard",
		passKey = nil,
		description = "Les néons aux couleurs de ton équipe.",
		accent = nil,
		floorColor = { 82, 86, 96 },
		floorMaterial = "DiamondPlate",
	},
	{
		id = "gold",
		name = "Thème Or",
		passKey = "ThemeGold",
		description = "Néons dorés et sol en feuille d'or : la base des milliardaires de l'espace.",
		accent = { 225, 180, 75 },
		floorColor = { 150, 115, 45 },
		floorMaterial = "Foil",
	},
	{
		id = "ice",
		name = "Thème Glace",
		passKey = "ThemeIce",
		description = "Néons bleu glacier et sol gelé, comme sur une lune de Jupiter.",
		accent = { 150, 210, 235 },
		floorColor = { 185, 215, 235 },
		floorMaterial = "Glacier",
	},
	{
		id = "lava",
		name = "Thème Lave",
		passKey = "ThemeLava",
		description = "Néons orange brûlant et sol de lave craquelée.",
		accent = { 225, 100, 45 },
		floorColor = { 70, 35, 28 },
		floorMaterial = "CrackedLava",
	},
	{
		id = "xmas",
		name = "Thème Noël Galactique",
		cosmetic = "xmasTheme",
		description = "Exclusif de la saison 1 : lumières rouges de Noël et sol enneigé.",
		accent = { 205, 60, 60 },
		floorColor = { 228, 234, 242 },
		floorMaterial = "Snow",
	},
	{
		id = "workshop",
		name = "Atelier du Père Noël",
		cosmetic = "workshopTheme",
		description = "Récompense gratuite de la saison 1 : parquet de l'atelier, guirlandes lumineuses, sucres d'orge, couronnes et piles de cadeaux.",
		accent = { 70, 170, 95 },
		floorColor = { 128, 84, 52 },
		floorMaterial = "WoodPlanks",
		decor = "workshop",
	},
} :: { Theme }

Themes.ById = {} :: { [string]: Theme }
for _, theme in Themes.List do
	Themes.ById[theme.id] = theme
end

Themes.Default = "default"

-- Le joueur (ou l'équipe) a-t-il le droit d'appliquer ce thème ?
-- `hasPass(key)` dit si un pass est possédé, `hasCosmetic(id)` si un objet de saison l'est.
function Themes.canUse(themeId: string, hasPass: (key: string) -> boolean, hasCosmetic: ((id: string) -> boolean)?): boolean
	local theme = Themes.ById[themeId]
	if not theme then
		return false
	end
	if theme.cosmetic then
		return hasCosmetic ~= nil and hasCosmetic(theme.cosmetic)
	end
	return theme.passKey == nil or hasPass(theme.passKey)
end

return Themes
