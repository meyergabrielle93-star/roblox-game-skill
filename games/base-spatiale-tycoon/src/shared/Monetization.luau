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
	kind: "credits" | "boost",
	incomeSeconds: number?, -- pour les packs de crédits : X secondes de revenus de la base
	minimum: number?,
}

Monetization.Passes = {
	{
		key = "DoubleCredits",
		id = 0,
		name = "Crédits x2",
		description = "Double tous les revenus de ta base. En duo, toute l'équipe en profite !",
		suggestedPrice = 399,
	},
	{
		key = "MoonBoots",
		id = 0,
		name = "Bottes lunaires",
		description = "Cours plus vite et saute beaucoup plus haut.",
		suggestedPrice = 99,
	},
	{
		key = "VIP",
		id = 0,
		name = "VIP",
		description = "+10 % de revenus, badge VIP doré et tag [VIP] dans le chat.",
		suggestedPrice = 199,
	},
} :: { Pass }

Monetization.Products = {
	{
		key = "CreditsSmall",
		id = 0,
		name = "Caisse de crédits",
		description = "10 minutes de revenus de ta base, tout de suite.",
		suggestedPrice = 49,
		kind = "credits",
		incomeSeconds = 10 * 60,
		minimum = 500,
	},
	{
		key = "CreditsLarge",
		id = 0,
		name = "Coffre de crédits",
		description = "1 heure de revenus de ta base, tout de suite.",
		suggestedPrice = 199,
		kind = "credits",
		incomeSeconds = 60 * 60,
		minimum = 5000,
	},
	{
		key = "Boost",
		id = 0,
		name = "Surcharge x2 (15 min)",
		description = "Revenus doublés pendant 15 minutes pour toute l'équipe (cumulable).",
		suggestedPrice = 79,
		kind = "boost",
	},
} :: { Product }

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
