--[[
	DataService — sauvegarde avec ProfileStore (verrou de session, sauvegarde automatique).

	Deux types de sauvegardes :
	  - Joueur  ("Player_<UserId>")       : base solo, statistiques, réglages, achats Robux traités.
	  - Duo     ("Duo_<idMin>_<idMax>")   : la base construite à deux par ce binôme précis.
	    Quand les deux mêmes joueurs rejouent ensemble, ils retrouvent leur base duo,
	    quel que soit celui qui invite.

	Dans Studio sans "Enable Studio Access to API Services", ProfileStore utilise
	automatiquement une sauvegarde factice (rien n'est conservé entre deux tests).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local Items = require(ReplicatedStorage:WaitForChild("Shared").Items)
local Research = require(ReplicatedStorage:WaitForChild("Shared").Research)
local Season = require(ReplicatedStorage:WaitForChild("Shared").Season)
local Themes = require(ReplicatedStorage:WaitForChild("Shared").Themes)
local ProfileStore = require(ServerScriptService:WaitForChild("Server").Packages.ProfileStore)

local DataService = {}

export type BaseData = {
	credits: number,
	totalEarned: number,
	owned: { [string]: boolean },
	rebirths: number,
	boostUntil: number,
	vault: number, -- revenus automatiques en attente dans le coffre-fort (pillable)
	research: Research.State, -- scientifiques et avancées scientifiques
	theme: string, -- thème de la base (Themes.luau)
}

function DataService.newBase(): BaseData
	return {
		credits = Config.StartingCredits,
		totalEarned = 0,
		owned = {},
		rebirths = 0,
		boostUntil = 0,
		vault = 0,
		research = Research.newState(),
		theme = Themes.Default,
	}
end

local PLAYER_TEMPLATE = {
	soloBase = DataService.newBase(),
	stats = {
		totalEarned = 0,
		purchases = 0,
		meteors = 0,
		rebirths = 0,
		kills = 0,
		deaths = 0,
		raids = 0,
		captures = 0,
		scientists = 0,
		eventWins = 0,
		events = 0,
		packs = 0, -- paquets ouverts à la Boutique
		gifts = 0, -- cadeaux livrés (Livraison du Père Noël)
	},
	settings = {
		music = true,
		sfx = true,
		guide = true,
		trail = true,
	},
	cosmetics = {
		trail = false, -- Traînée cosmique (pack de départ)
	},
	starterPackBought = false,
	purchaseIds = {} :: { string },
	-- récompenses de fidélité (voir shared/Rewards.luau)
	daily = { streak = 0, lastDay = -1 },
	playtime = { day = -1, seconds = 0, claimed = 0 },
	referrals = { invited = {}, count = 0, welcomed = false },
	pendingRewards = {} :: { any }, -- récompenses en attente d'une base (parrainage)
	season = Season.newData(), -- passe de saison en cours (voir shared/Season.luau)
	wardrobe = { owned = {}, equipped = {} }, -- objets de saison possédés et portés (permanents)
	tutorialDone = false, -- tutoriel terminé ou passé (voir shared/Tutorial.luau)
	tutorialGifted = false, -- prime de diplôme déjà donnée (une seule fois, même si on refait le tutoriel)
}

local DUO_TEMPLATE = {
	base = DataService.newBase(),
	userIds = {} :: { number },
}

local playerStore = ProfileStore.New(Config.DataStores.player, PLAYER_TEMPLATE)
local duoStore = ProfileStore.New(Config.DataStores.duo, DUO_TEMPLATE)

local profiles: { [Player]: any } = {}

-- Nettoie une base chargée (types incorrects, valeurs négatives...).
function DataService.sanitizeBase(base: BaseData)
	if type(base.credits) ~= "number" or base.credits ~= base.credits then
		base.credits = 0
	end
	base.credits = math.max(0, base.credits)
	if type(base.owned) ~= "table" then
		base.owned = {}
	end
	-- Anciennes sauvegardes : un objet acheté avant l'arrivée de nouveaux prérequis (ex. la fusée,
	-- désormais sur le toit de la tour) apporte ces prérequis avec lui ; les objets disparus sont retirés.
	local owned = {}
	local function grant(id: string)
		local item = Items.get(id)
		if not item or owned[id] then
			return
		end
		owned[id] = true
		for _, required in item.requires do
			grant(required)
		end
	end
	for id, value in base.owned do
		if value == true and type(id) == "string" then
			grant(id)
		end
	end
	base.owned = owned
	if type(base.rebirths) ~= "number" then
		base.rebirths = 0
	end
	if type(base.boostUntil) ~= "number" then
		base.boostUntil = 0
	end
	if type(base.totalEarned) ~= "number" then
		base.totalEarned = 0
	end
	if type(base.vault) ~= "number" or base.vault ~= base.vault then
		base.vault = 0
	end
	base.vault = math.max(0, base.vault)
	base.research = Research.sanitize(base.research)
	if type(base.theme) ~= "string" or not Themes.ById[base.theme] then
		base.theme = Themes.Default
	end
end

function DataService.loadPlayer(player: Player): any
	local profile = playerStore:StartSessionAsync("Player_" .. player.UserId, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})
	if profile == nil then
		if player.Parent == Players then
			player:Kick("Impossible de charger ta sauvegarde. Réessaie dans un instant !")
		end
		return nil
	end

	profile:AddUserId(player.UserId) -- conformité RGPD
	profile:Reconcile()
	DataService.sanitizeBase(profile.Data.soloBase)

	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		if player.Parent == Players then
			player:Kick("Ta sauvegarde a été ouverte ailleurs. Reconnecte-toi !")
		end
	end)

	if player.Parent ~= Players then
		profile:EndSession()
		return nil
	end
	profiles[player] = profile
	return profile
end

function DataService.getProfile(player: Player): any
	return profiles[player]
end

-- Statistiques : `bumpStat` ajoute `amount` à une statistique du joueur et prévient les abonnés
-- (`onStat`, ex. les défis du passe de saison). Renvoie la nouvelle valeur (nil sans sauvegarde).
local statListeners: { (player: Player, stat: string, amount: number) -> () } = {}

function DataService.onStat(callback: (player: Player, stat: string, amount: number) -> ())
	table.insert(statListeners, callback)
end

function DataService.bumpStat(player: Player, stat: string, amount: number?): number?
	local delta = amount or 1
	local profile = profiles[player]
	local value: number? = nil
	if profile and profile.Data and type(profile.Data.stats) == "table" then
		local stats = profile.Data.stats
		stats[stat] = (if type(stats[stat]) == "number" then stats[stat] else 0) + delta
		value = stats[stat]
	end
	for _, callback in statListeners do
		local ok, err = pcall(callback, player, stat, delta)
		if not ok then
			warn("[DataService] " .. tostring(err))
		end
	end
	return value
end

function DataService.isLoaded(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and profile:IsActive()
end

function DataService.releasePlayer(player: Player)
	local profile = profiles[player]
	profiles[player] = nil
	if profile then
		profile:EndSession()
	end
end

function DataService.duoKey(userIdA: number, userIdB: number): string
	return "Duo_" .. math.min(userIdA, userIdB) .. "_" .. math.max(userIdA, userIdB)
end

-- Ouvre la sauvegarde d'un binôme. `cancel` permet d'abandonner si l'équipe se sépare pendant le chargement.
function DataService.openDuo(userIdA: number, userIdB: number, cancel: () -> boolean): any
	local profile = duoStore:StartSessionAsync(DataService.duoKey(userIdA, userIdB), {
		Cancel = cancel,
	})
	if profile == nil then
		return nil
	end
	profile:AddUserId(userIdA)
	profile:AddUserId(userIdB)
	profile:Reconcile()
	profile.Data.userIds = { userIdA, userIdB }
	DataService.sanitizeBase(profile.Data.base)
	return profile
end

return DataService
