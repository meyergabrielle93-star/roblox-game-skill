--[[
	Textures — textures des surfaces (sol de la planète, roches, métal, sols des bases...).

	Chaque emplacement remplace un matériau Roblox dans TOUT le jeu (pièces et terrain) :
	par exemple "Metal" change l'aspect de toutes les pièces en métal. La couleur des pièces
	est gardée : la texture est teintée par elle (une texture grise marche le mieux).

	Pour remplir un emplacement :
	  1. Studio > Boîte à outils > Images (ou Décalques), cherche avec les mots de `search`.
	     Prends une texture « seamless » (qui se répète sans raccord visible).
	  2. Glisse-la sur une pièce, puis copie la propriété Texture du décalque créé
	     (rbxassetid://...). C'est l'identifiant de l'IMAGE : celui de la page du décalque
	     ne marche pas dans un script.
	  3. Colle-le dans `color`. `normal` (relief) est facultatif, même méthode.
	Un emplacement vide garde le matériau Roblox d'origine.
]]

export type Slot = {
	material: Enum.Material, -- matériau Roblox remplacé
	color: string, -- image de couleur (ColorMap)
	normal: string?, -- image de relief (NormalMap), facultative
	studsPerTile: number, -- taille d'une répétition de la texture, en studs
	search: string, -- mots à chercher dans la Boîte à outils
	usedFor: string, -- où on la voit dans le jeu
}

local Textures = {}

Textures.Prefix = "BST_"

Textures.Slots = {
	Sand = {
		material = Enum.Material.Sand,
		color = "",
		studsPerTile = 24,
		search = "mars sand texture seamless, red desert ground",
		usedFor = "sol de la planète, dunes",
	},
	Rock = {
		material = Enum.Material.Rock,
		color = "",
		studsPerTile = 20,
		search = "alien rock texture seamless, mars rock",
		usedFor = "montagnes, rochers, aiguilles",
	},
	Ground = {
		material = Enum.Material.Ground,
		color = "",
		studsPerTile = 20,
		search = "cracked ground texture seamless, dry soil",
		usedFor = "cratères, sommets des montagnes",
	},
	Sandstone = {
		material = Enum.Material.Sandstone,
		color = "",
		studsPerTile = 16,
		search = "sandstone texture seamless",
		usedFor = "taches claires du sol, rebords de cratères",
	},
	Metal = {
		material = Enum.Material.Metal,
		color = "",
		studsPerTile = 8,
		search = "sci-fi metal panel texture seamless, brushed metal",
		usedFor = "clôtures, bâtiments, tours, lampadaires",
	},
	DiamondPlate = {
		material = Enum.Material.DiamondPlate,
		color = "",
		studsPerTile = 10,
		search = "sci-fi floor texture seamless, metal floor plate",
		usedFor = "sols des bases, de la station, de l'Arène, allées",
	},
	SmoothPlastic = {
		material = Enum.Material.SmoothPlastic,
		color = "",
		studsPerTile = 6,
		search = "sci-fi wall panel texture seamless, spaceship hull",
		usedFor = "murs des bâtiments et de la tour, décorations",
	},
	Concrete = {
		material = Enum.Material.Concrete,
		color = "",
		studsPerTile = 12,
		search = "concrete texture seamless",
		usedFor = "socles et fondations",
	},
	Snow = {
		material = Enum.Material.Snow,
		color = "",
		studsPerTile = 12,
		search = "snow texture seamless",
		usedFor = "neige de l'atelier du Père Noël (saison)",
	},
} :: { [string]: Slot }

-- Emplacements remplis, triés par nom.
function Textures.filled(): { string }
	local list = {}
	for name, slot in Textures.Slots do
		if slot.color ~= "" then
			table.insert(list, name)
		end
	end
	table.sort(list)
	return list
end

-- Crée (ou retrouve) les MaterialVariant des emplacements remplis et les impose à la place
-- des matériaux d'origine. Rend le nombre de textures appliquées.
function Textures.apply(materialService: MaterialService): number
	local count = 0
	for _, name in Textures.filled() do
		local slot = Textures.Slots[name]
		local variantName = Textures.Prefix .. name
		local variant = materialService:FindFirstChild(variantName)
		if not variant then
			local created = Instance.new("MaterialVariant")
			created.Name = variantName
			created.BaseMaterial = slot.material
			created.ColorMap = slot.color
			if slot.normal and slot.normal ~= "" then
				created.NormalMap = slot.normal
			end
			created.StudsPerTile = slot.studsPerTile
			created.Parent = materialService
			variant = created
		end
		-- pas disponible hors de Roblox (tests) : on ignore l'erreur
		pcall(function()
			materialService:SetBaseMaterialOverride(slot.material, variantName)
		end)
		count += 1
	end
	return count
end

return Textures
