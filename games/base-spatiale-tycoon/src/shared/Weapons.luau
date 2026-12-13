--[[
	Weapons — les armes, débloquées par les constructions de la base.

	Chaque membre d'une équipe reçoit automatiquement les armes débloquées par la base de son équipe.
	Les joueurs sans base n'ont pas d'arme (et ne peuvent pas être attaqués).

	kind :
	  "melee"   frappe au corps à corps (portée `range`)
	  "hitscan" tir instantané en ligne droite ; `splash` > 0 = dégâts de zone autour de l'impact
	`auto` = tir continu en maintenant le clic.
	`structureMultiplier` : dégâts multipliés contre les tours.
]]

export type Weapon = {
	id: string,
	name: string,
	description: string,
	unlockedBy: string, -- objet de la base qui débloque l'arme
	kind: string,
	damage: number,
	cooldown: number,
	range: number,
	auto: boolean,
	splash: number,
	structureMultiplier: number,
	color: { number },
}

local Weapons = {}

Weapons.List = {
	{
		id = "baton",
		name = "Matraque électrique",
		description = "Frappe au corps à corps.",
		unlockedBy = "drill_1",
		kind = "melee",
		damage = 25,
		cooldown = 0.6,
		range = 9,
		auto = false,
		splash = 0,
		structureMultiplier = 1,
		color = { 80, 200, 255 },
	},
	{
		id = "pistol",
		name = "Pistolet laser",
		description = "Précis et rapide.",
		unlockedBy = "scan_1",
		kind = "hitscan",
		damage = 14,
		cooldown = 0.35,
		range = 200,
		auto = false,
		splash = 0,
		structureMultiplier = 1,
		color = { 255, 60, 60 },
	},
	{
		id = "rifle",
		name = "Fusil à plasma",
		description = "Tir continu : maintiens le clic.",
		unlockedBy = "line_2",
		kind = "hitscan",
		damage = 8,
		cooldown = 0.12,
		range = 220,
		auto = true,
		splash = 0,
		structureMultiplier = 1,
		color = { 120, 255, 90 },
	},
	{
		id = "ion",
		name = "Canon à ions",
		description = "Dégâts de zone, détruit vite les tours.",
		unlockedBy = "lab",
		kind = "hitscan",
		damage = 40,
		cooldown = 1.6,
		range = 220,
		auto = false,
		splash = 9,
		structureMultiplier = 2.5,
		color = { 180, 100, 255 },
	},
	{
		id = "railgun",
		name = "Fusil à rail",
		description = "Très longue portée, gros dégâts.",
		unlockedBy = "reactor",
		kind = "hitscan",
		damage = 60,
		cooldown = 2,
		range = 450,
		auto = false,
		splash = 0,
		structureMultiplier = 1.5,
		color = { 255, 200, 60 },
	},
} :: { Weapon }

Weapons.ById = {} :: { [string]: Weapon }
for _, weapon in Weapons.List do
	Weapons.ById[weapon.id] = weapon
end

function Weapons.unlocked(owned: { [string]: boolean }): { Weapon }
	local list = {}
	for _, weapon in Weapons.List do
		if owned[weapon.unlockedBy] then
			table.insert(list, weapon)
		end
	end
	return list
end

return Weapons
