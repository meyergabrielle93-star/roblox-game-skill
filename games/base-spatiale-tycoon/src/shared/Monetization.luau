--[[
	Monetization — identifiants des game passes et produits développeur.

	⚠️ À REMPLIR après publication du jeu :
	   Créateur > ton expérience > Monétisation > Passes / Produits développeur.
	   Copie l'identifiant (nombre) de chaque article à la place du 0.
	   Tant qu'un identifiant vaut 0, l'article est masqué dans la boutique.
]]

local Monetization = {}

export type Pass = {
	key: string,
	id: number,
	name: string,
	description: string,
	suggestedPrice: number,
}

export type Product = {
	key: string,
	id: number,
	name: string,
	description: string,
	suggestedPrice: number,
	kind: "credits" | "boost" | "starter" | "airdrop" | "revenge" | "seasonPass" | "seasonGift" | "seasonTiers",
	incomeSeconds: number?, -- crédits, largage, compensation de la vengeance : X secondes de revenus
	minimum: number?,
	onePerPlayer: boolean?, -- pack de départ : une seule fois par joueur
}

Monetization.Passes = {
	{
		key = "DoubleCredits",
		id = 0,
		name = "Crédits x2",
		description = "Revenus doublés, pour toute l'équipe.",
		suggestedPrice = 399,
	},
	{
		key = "MoonBoots",
		id = 0,
		name = "Bottes lunaires",
		description = "Cours plus vite, saute plus haut.",
		suggestedPrice = 99,
	},
	{
		key = "VIP",
		id = 0,
		name = "VIP",
		description = "+10 % de revenus et tag [VIP] dans le chat.",
		suggestedPrice = 199,
	},
	-- Thèmes de base (voir Themes.luau) : purement décoratifs
	{
		key = "ThemeGold",
		id = 0,
		name = "Thème Or",
		description = "Lumières dorées, sol en or.",
		suggestedPrice = 79,
	},
	{
		key = "ThemeIce",
		id = 0,
		name = "Thème Glace",
		description = "Lumières bleues, sol gelé.",
		suggestedPrice = 79,
	},
	{
		key = "ThemeLava",
		id = 0,
		name = "Thème Lave",
		description = "Lumières orange, sol de lave.",
		suggestedPrice = 79,
	},
} :: { Pass }

Monetization.Products = {
	{
		key = "StarterPack",
		id = 0,
		name = "Pack de départ",
		description = "Un scientifique Rare ou mieux, 15 min de surcharge et la traînée cosmique. Une fois par joueur.",
		suggestedPrice = 49,
		kind = "starter",
		onePerPlayer = true,
	},
	{
		key = "Airdrop",
		id = 0,
		name = "Largage pour le serveur",
		description = "5 min de revenus pour chaque base du serveur, 10 pour la tienne.",
		suggestedPrice = 99,
		kind = "airdrop",
		incomeSeconds = 5 * 60,
		minimum = 1000,
	},
	{
		key = "Revenge",
		id = 0,
		name = "Vengeance",
		description = "Foudroie celui qui t'a eu, dans les 2 min. S'il part, 5 min de revenus à la place.",
		suggestedPrice = 25,
		kind = "revenge",
		incomeSeconds = 5 * 60, -- compensation si la cible n'est plus là
		minimum = 500,
	},
	{
		key = "CreditsSmall",
		id = 0,
		name = "Caisse de crédits",
		description = "10 min de revenus.",
		suggestedPrice = 49,
		kind = "credits",
		incomeSeconds = 10 * 60,
		minimum = 500,
	},
	{
		key = "CreditsLarge",
		id = 0,
		name = "Coffre de crédits",
		description = "1 h de revenus.",
		suggestedPrice = 199,
		kind = "credits",
		incomeSeconds = 60 * 60,
		minimum = 5000,
	},
	{
		key = "Boost",
		id = 0,
		name = "Surcharge x2 (15 min)",
		description = "Revenus x2 pendant 15 min, cumulable.",
		suggestedPrice = 79,
		kind = "boost",
	},
	-- Passe de saison (voir Season.luau) : un produit par saison, car le passe ne dure qu'une saison.
	{
		key = "SeasonPass",
		id = 0,
		name = "Passe de saison premium",
		description = "La piste premium des 30 paliers : skins, titre, Père Noël Quantique.",
		suggestedPrice = 249,
		kind = "seasonPass",
	},
	{
		key = "SeasonGift",
		id = 0,
		name = "Offrir le passe de saison",
		description = "Offre le passe premium à un joueur du serveur.",
		suggestedPrice = 249,
		kind = "seasonGift",
	},
	{
		key = "SeasonTiers",
		id = 0,
		name = "+5 paliers de saison",
		description = "Avance de 5 paliers.",
		suggestedPrice = 49,
		kind = "seasonTiers",
		incomeSeconds = 20 * 60, -- si le passe est déjà terminé : 20 min de revenus à la place
		minimum = 5000,
	},
} :: { Product }

-- Pack de départ : un scientifique de ce paquet, de cette rareté ou mieux.
Monetization.Starter = { pack = "lab", minRarity = "rare" }

-- Largage : l'équipe qui l'offre reçoit ce multiple du montant des autres.
Monetization.AirdropGiverMultiplier = 2

function Monetization.productByKey(key: string): Product?
	for _, product in Monetization.Products do
		if product.key == key then
			return product
		end
	end
	return nil
end

function Monetization.passByKey(key: string): Pass?
	for _, pass in Monetization.Passes do
		if pass.key == key then
			return pass
		end
	end
	return nil
end

function Monetization.passById(id: number): Pass?
	if id == 0 then
		return nil
	end
	for _, pass in Monetization.Passes do
		if pass.id == id then
			return pass
		end
	end
	return nil
end

function Monetization.productById(id: number): Product?
	if id == 0 then
		return nil
	end
	for _, product in Monetization.Products do
		if product.id == id then
			return product
		end
	end
	return nil
end

function Monetization.creditPackAmount(product: Product, incomePerSecond: number): number
	return math.max(product.minimum or 0, math.floor(incomePerSecond * (product.incomeSeconds or 0)))
end

return Monetization
