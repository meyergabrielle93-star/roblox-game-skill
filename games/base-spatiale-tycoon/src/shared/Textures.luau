--[[
	Textures — textures des surfaces (sol de la planète, roches, métal, sols des bases...).

	Chaque emplacement remplace un matériau Roblox dans TOUT le jeu (pièces et terrain) :
	par exemple "Metal" change l'aspect de toutes les pièces en métal. La couleur des pièces
	est gardée : la texture est teintée par elle (une texture grise marche le mieux).

	Textures fournies avec le jeu (dossier assets/textures, champ `file`) :
	  1. Studio > Fenêtre > Gestionnaire de ressources > Importer, choisis le fichier.
	  2. Clic droit sur l'image importée > Copier l'ID de la ressource.
	  3. Colle-le dans `color` (rbxassetid://...). Une même image peut servir à deux emplacements.
	Autre possibilité : Boîte à outils > Images, mots de `search` (texture « seamless »).
	`normal` (relief) est facultatif mais rend les surfaces bien plus réalistes : les joints, rivets
	et grains accrochent la lumière. Le fichier de relief fourni est dans `normalFile`
	(ex. coque-relief.png) ; il s'importe et se colle de la même façon.
	Un emplacement vide garde le matériau Roblox d'origine.
]]

export type Slot = {
	material: Enum.Material, -- matériau Roblox remplacé
	file: string?, -- texture fournie (assets/textures) à importer pour cet emplacement
	normalFile: string?, -- relief fourni (assets/textures), facultatif : à coller dans `normal`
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
		file = "sable.png",
		normalFile = "sable-relief.png",
		color = "",
		studsPerTile = 24,
		search = "mars sand texture seamless, red desert ground",
		usedFor = "sol de la planète (facettes)",
	},
	Rock = {
		material = Enum.Material.Rock,
		file = "roche.png",
		normalFile = "roche-relief.png",
		color = "",
		studsPerTile = 20,
		search = "alien rock texture seamless, mars rock",
		usedFor = "montagnes, rochers, aiguilles",
	},
	Ground = {
		material = Enum.Material.Ground,
		file = "roche.png",
		normalFile = "roche-relief.png",
		color = "",
		studsPerTile = 20,
		search = "cracked ground texture seamless, dry soil",
		usedFor = "sommets des montagnes",
	},
	Sandstone = {
		material = Enum.Material.Sandstone,
		file = "sable.png",
		normalFile = "sable-relief.png",
		color = "",
		studsPerTile = 16,
		search = "sandstone texture seamless",
		usedFor = "facettes claires du sol",
	},
	Metal = {
		material = Enum.Material.Metal,
		file = "metal-brosse.png",
		normalFile = "metal-brosse-relief.png",
		color = "",
		studsPerTile = 8,
		search = "sci-fi metal panel texture seamless, brushed metal",
		usedFor = "pièces en métal : tours de défense, machines, rails",
	},
	DiamondPlate = {
		material = Enum.Material.DiamondPlate,
		file = "sol-hexagonal.png",
		normalFile = "sol-hexagonal-relief.png",
		color = "",
		studsPerTile = 24,
		search = "sci-fi floor texture seamless, metal floor plate",
		usedFor = "sols des bases (dalles hexagonales), de la station, de l'Arène, allées",
	},
	Plastic = {
		material = Enum.Material.Plastic,
		file = "coque.png",
		normalFile = "coque-relief.png",
		color = "",
		studsPerTile = 16,
		search = "sci-fi wall panel texture seamless, spaceship hull",
		usedFor = "coque blanche des bâtiments et de la tour (panneaux, rivets)",
	},
	Concrete = {
		material = Enum.Material.Concrete,
		file = "beton.png",
		normalFile = "beton-relief.png",
		color = "",
		studsPerTile = 12,
		search = "concrete texture seamless",
		usedFor = "dalles de béton sous les machines, sous-sol, fondations",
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
