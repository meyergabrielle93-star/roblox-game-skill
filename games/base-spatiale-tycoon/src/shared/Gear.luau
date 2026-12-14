--[[
	Gear — équipement de combat porté par le joueur : armures et jet pack.

	Tout se débloque par les avancées scientifiques de la base (Research.luau, champ `tech`).
	Chaque membre de l'équipe porte automatiquement la meilleure armure débloquée par sa base,
	et le jet pack dès que la Propulsion ionique est terminée. Les joueurs sans base n'ont rien.

	Armure : réduit les dégâts reçus (`reduction`, 0.2 = -20 %) et ajoute des points de vie (`health`).
	Jet pack : maintenir Saut (Espace / bouton de saut / A) en l'air pour voler, tant qu'il reste
	du carburant ; il se recharge au sol. Impossible avec un butin sur soi (il faut le ramener à pied).
]]

export type Armor = {
	id: string,
	name: string,
	description: string,
	tech: string,
	reduction: number,
	health: number,
	color: { number },
	trim: { number },
}

local Gear = {}

Gear.Armors = {
	{
		id = "suit",
		name = "Combinaison renforcée",
		description = "-10 % de dégâts reçus.",
		tech = "alloys",
		reduction = 0.1,
		health = 0,
		color = { 150, 160, 175 },
		trim = { 90, 200, 255 },
	},
	{
		id = "titanium",
		name = "Armure en titane",
		description = "-15 % de dégâts reçus, +15 points de vie.",
		tech = "titanium",
		reduction = 0.15,
		health = 15,
		color = { 175, 180, 190 },
		trim = { 255, 170, 60 },
	},
	{
		id = "exo",
		name = "Exo-armure",
		description = "-20 % de dégâts reçus, +30 points de vie.",
		tech = "exoskeleton",
		reduction = 0.2,
		health = 30,
		color = { 70, 76, 92 },
		trim = { 120, 255, 120 },
	},
	{
		id = "quantum",
		name = "Armure quantique",
		description = "-25 % de dégâts reçus, +50 points de vie.",
		tech = "quantumarmor",
		reduction = 0.25,
		health = 50,
		color = { 40, 30, 70 },
		trim = { 200, 110, 255 },
	},
} :: { Armor }

Gear.ArmorById = {} :: { [string]: Armor }
for _, armor in Gear.Armors do
	Gear.ArmorById[armor.id] = armor
end

Gear.Jetpack = {
	name = "Jet pack",
	description = "Maintiens Saut en l'air pour voler. Se recharge au sol.",
	tech = "propulsion",
	fuel = 3, -- secondes de vol
	recharge = 2.5, -- secondes pour remplir le réservoir au sol
	climbSpeed = 30, -- vitesse de montée (studs/s)
	-- altitude maximale (centre du personnage, au-dessus du sol de la carte, y = 0) où la poussée
	-- s'arrête : même en décollant d'un toit, on reste sous le haut des murs des bases
	-- (Config.WallHeight) et on entre toujours par le portail
	maxHeight = 20,
}

-- Meilleure armure débloquée par les avancées terminées (nil : aucune).
function Gear.armorFor(techs: { [string]: boolean }?): Armor?
	if not techs then
		return nil
	end
	local best: Armor? = nil
	for _, armor in Gear.Armors do
		if techs[armor.tech] then
			best = armor
		end
	end
	return best
end

function Gear.hasJetpack(techs: { [string]: boolean }?): boolean
	return techs ~= nil and techs[Gear.Jetpack.tech] == true
end

-- Dégâts après armure (arrondis au dixième).
function Gear.reduce(amount: number, armor: Armor?): number
	if not armor then
		return amount
	end
	return math.floor(amount * (1 - armor.reduction) * 10 + 0.5) / 10
end

return Gear
