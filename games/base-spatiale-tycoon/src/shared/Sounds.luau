--[[
	Sounds — tous les sons du jeu, à remplir avec des sons de la bibliothèque Roblox.

	Pour chaque emplacement :
	  id     : "rbxassetid://123456789" (Boîte à outils de Studio > Audio, clic droit > Copier l'ID).
	           Vide "" = pas de son. Les "rbxasset://" sont fournis avec Roblox lui-même.
	  volume : 0 à 1.
	  search : mots à taper dans la recherche Audio de la Boîte à outils (en anglais, ça marche mieux).
	  vary   : variation de hauteur au hasard (0.08 = ±8 %), pour que les sons répétés ne lassent pas.

	Les sons « 3D » (tirs, impacts, construction…) sont joués à l'endroit où ils se passent :
	on les entend moins de loin.
]]

export type Entry = {
	id: string,
	volume: number,
	search: string,
	vary: number?,
	loop: boolean?,
	spatial: boolean?, -- joué dans le monde (sinon dans l'interface)
}

local PING = "rbxasset://sounds/electronicpingshort.wav" -- son de secours fourni avec Roblox

local Sounds = {}

Sounds.Effects = {
	-- Interface
	Click = { id = "", volume = 0.3, search = "ui click soft", vary = 0.05 },
	MenuOpen = { id = "", volume = 0.3, search = "ui whoosh open menu" },
	Notify = { id = PING, volume = 0.4, search = "notification pop" },
	Error = { id = "", volume = 0.4, search = "ui error buzz" },
	Teleport = { id = PING, volume = 0.6, search = "sci-fi teleport" },
	Invite = { id = PING, volume = 0.5, search = "message notification chime" },

	-- Économie et construction
	Purchase = { id = "rbxassetid://87437544236708", volume = 0.6, search = "cash register purchase" },
	Build = { id = "", volume = 0.7, search = "construction build pop", spatial = true, vary = 0.06 },
	Collect = { id = PING, volume = 0.6, search = "coins collect" },
	CrystalPick = { id = "rbxassetid://92385442379609", volume = 0.5, search = "crystal chime pickup", vary = 0.1 },
	Meteor = { id = "", volume = 0.7, search = "meteor falling whoosh", spatial = true },
	MeteorImpact = { id = "", volume = 0.8, search = "explosion rumble impact", spatial = true, vary = 0.08 },
	Rebirth = { id = "", volume = 0.8, search = "rocket launch" },
	Airdrop = { id = PING, volume = 0.6, search = "parachute drop crate" },

	-- Combat
	Shoot = { id = "rbxassetid://6603571443", volume = 0.5, search = "laser gun shot", spatial = true, vary = 0.08 },
	ShootHeavy = { id = "", volume = 0.6, search = "railgun heavy laser shot", spatial = true, vary = 0.05 },
	Melee = { id = "", volume = 0.5, search = "punch swing whoosh", spatial = true, vary = 0.1 },
	TowerShot = { id = "", volume = 0.5, search = "turret laser shot", spatial = true, vary = 0.08 },
	Impact = { id = "", volume = 0.45, search = "laser impact hit", spatial = true, vary = 0.12 },
	Hurt = { id = "", volume = 0.5, search = "hurt damage hit", vary = 0.08 },
	Eliminated = { id = "rbxassetid://140695149439373", volume = 0.6, search = "game over knockout" },
	Zap = { id = "", volume = 0.5, search = "electric zap shock" },
	Jetpack = { id = "", volume = 0.4, search = "jetpack thruster loop", loop = true },
	Revenge = { id = PING, volume = 0.8, search = "thunder lightning strike" },

	-- Pillage
	VaultBlast = { id = "rbxassetid://135777256354820", volume = 0.8, search = "explosion fire blast", spatial = true },
	Alarm = { id = "rbxassetid://7084812679", volume = 0.6, search = "alarm siren sci-fi", loop = true },
	RaidSuccess = { id = "", volume = 0.7, search = "treasure loot success" },

	-- Recherche et paquets
	PackOpen = { id = "rbxassetid://9117638521", volume = 0.6, search = "paper tear card pack" },
	RareScientist = { id = "rbxassetid://72777660773179", volume = 0.7, search = "magic reveal sparkle" },
	Research = { id = PING, volume = 0.6, search = "level up success" },

	-- Événements de l'Arène
	EventAnnounce = { id = "", volume = 0.6, search = "countdown beep" },
	EventStart = { id = "", volume = 0.6, search = "air horn start" },
	EventEnd = { id = "", volume = 0.7, search = "victory fanfare short" },
	Flag = { id = PING, volume = 0.6, search = "flag capture" },

	-- Saison, récompenses, tutoriel
	Reward = { id = "", volume = 0.6, search = "reward chest open" },
	SeasonTier = { id = "", volume = 0.6, search = "level up chime" },
	Premium = { id = "", volume = 0.7, search = "fanfare celebration" },
	NovaTalk = { id = "rbxassetid://131140990880922", volume = 0.4, search = "robot beep blip" },
	Diploma = { id = "", volume = 0.7, search = "fanfare win" },

	-- Cinématiques
	CineWhoosh = { id = "", volume = 0.5, search = "cinematic whoosh transition" },
	CineTitle = { id = "", volume = 0.7, search = "cinematic impact boom" },
	SleighBells = { id = "", volume = 0.5, search = "sleigh bells" },
	SantaLaugh = { id = "rbxassetid://138079767", volume = 0.7, search = "santa claus ho ho ho" },

	-- Ambiance (en boucle, très bas)
	Ambience = { id = "", volume = 0.15, search = "space ambience wind loop", loop = true },
}

-- Musiques (en boucle). Fondu de l'une à l'autre selon ce qui se passe.
Sounds.Music = {
	Game = { id = "rbxassetid://107671305876760", volume = 0.3, search = "bande son du jeu" },
	Arena = { id = "rbxassetid://1847683499", volume = 0.35, search = "bande son des mini-jeux (événements de l'Arène)" },
	Christmas = { id = "rbxassetid://9038470580", volume = 0.45, search = "bande son du trailer de Noël (cinématique de saison)" },
}

return Sounds
