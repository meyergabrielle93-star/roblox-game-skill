--[[
	Economy — calculs purs (aucun service Roblox) : multiplicateurs, revenus, déblocages.

	Partagé serveur/client et couvert par les tests (tests/run.luau).
	Le serveur est la seule autorité : le client n'utilise ces fonctions que pour l'affichage.
]]

local Config = require(script.Parent.Config)
local Items = require(script.Parent.Items)
local Research = require(script.Parent.Research)
local Events = require(script.Parent.Events)
local Rewards = require(script.Parent.Rewards)

local Economy = {}

export type Owned = { [string]: boolean }
export type Techs = { [string]: boolean } -- avancées scientifiques terminées

export type TeamContext = {
	owned: Owned,
	rebirths: number,
	memberCount: number,
	hasDoubleCredits: boolean,
	hasVip: boolean,
	boostActive: boolean,
	hasFlag: boolean?,
	techs: Techs?,
	isChampion: boolean?, -- équipe gagnante du dernier événement de l'Arène
	friends: number?, -- amis présents sur le serveur (bonus « jouer entre amis »)
}

Economy.VipBonus = 1.1
Economy.DoubleCreditsBonus = 2

-- Un objet est "disponible" quand tous ses prérequis sont possédés
-- (et, pour les défenses, quand l'avancée scientifique demandée est terminée).
function Economy.isUnlocked(itemId: string, owned: Owned, techs: Techs?): boolean
	local item = Items.ById[itemId]
	if not item then
		return false
	end
	if item.tech and not (techs and techs[item.tech]) then
		return false
	end
	for _, requirement in item.requires do
		if not owned[requirement] then
			return false
		end
	end
	return true
end

-- Prix d'un objet, qui augmente après chaque saut hyperespace.
function Economy.itemCost(item: Items.Item, rebirths: number): number
	return math.floor(item.cost * Config.RebirthCostScale ^ rebirths)
end

function Economy.canBuy(itemId: string, owned: Owned, credits: number, rebirths: number, techs: Techs?): (boolean, string?)
	local item = Items.ById[itemId]
	if not item then
		return false, "unknown"
	end
	if owned[itemId] then
		return false, "owned"
	end
	if not Economy.isUnlocked(itemId, owned, techs) then
		return false, "locked"
	end
	if credits < Economy.itemCost(item, rebirths) then
		return false, "credits"
	end
	return true, nil
end

-- Multiplicateur appliqué aux cristaux d'une ligne par ses scanners.
function Economy.lineMultiplier(owned: Owned, line: number): number
	local mult = 1
	for _, item in Items.List do
		if item.kind == "upgrader" and item.line == line and owned[item.id] then
			mult *= item.mult :: number
		end
	end
	return mult
end

-- Multiplicateur global de la base (renaissances, bâtiments, duo, passes, boost).
function Economy.teamMultiplier(ctx: TeamContext): number
	local mult = 1 + Config.RebirthBonus * ctx.rebirths
	for _, item in Items.List do
		if item.kind == "multiplier" and ctx.owned[item.id] then
			mult *= item.globalMult :: number
		end
	end
	if ctx.memberCount >= Config.TeamSize then
		mult *= Config.DuoBonus
	end
	if ctx.hasDoubleCredits then
		mult *= Economy.DoubleCreditsBonus
	end
	if ctx.hasVip then
		mult *= Economy.VipBonus
	end
	if ctx.boostActive then
		mult *= Config.BoostMultiplier
	end
	if ctx.hasFlag then
		mult *= Config.Arena.bonus
	end
	if ctx.techs then
		mult *= Research.incomeBonus(ctx.techs)
	end
	if ctx.isChampion then
		mult *= Events.championBonus
	end
	if ctx.friends and ctx.friends > 0 then
		mult *= Rewards.friendMultiplier(ctx.friends)
	end
	return mult
end

local function hasLine(owned: Owned, line: number): boolean
	if line == 1 then
		return true -- la ligne 1 fait partie de la base
	end
	for _, item in Items.List do
		if item.kind == "line" and item.line == line and owned[item.id] then
			return true
		end
	end
	return false
end
Economy.hasLine = hasLine

-- Revenus par seconde AVANT multiplicateur global.
function Economy.baseIncomePerSecond(owned: Owned): number
	local total = 0
	for _, item in Items.List do
		if not owned[item.id] then
			continue
		end
		if item.kind == "dropper" and hasLine(owned, item.line :: number) then
			total += (item.value :: number) / (item.interval :: number) * Economy.lineMultiplier(owned, item.line :: number)
		elseif item.kind == "passive" then
			total += item.passive :: number
		end
	end
	return total
end

function Economy.incomePerSecond(ctx: TeamContext): number
	return Economy.baseIncomePerSecond(ctx.owned) * Economy.teamMultiplier(ctx)
end

function Economy.canRebirth(owned: Owned): boolean
	for _, item in Items.List do
		if item.kind == "rocket" and not owned[item.id] then
			return false
		end
	end
	return true
end

-- Capacité du coffre (selon les revenus de la base).
function Economy.vaultCapacity(incomePerSecond: number): number
	return math.max(Config.Vault.minCapacity, math.floor(incomePerSecond * Config.Vault.capacitySeconds))
end

-- Montant volé par un pillage (0 si le coffre est trop vide ou la base trop jeune).
function Economy.raidAmount(vault: number, owned: Owned): number
	if Economy.ownedCount(owned) < Config.Vault.protectedUntilOwned or vault < Config.Vault.raidMinimum then
		return 0
	end
	return math.floor(vault * Config.Vault.raidPercent)
end

function Economy.meteorValue(incomePerSecond: number): number
	return math.max(Config.Meteor.minValue, math.floor(incomePerSecond * Config.Meteor.incomeSeconds))
end

-- Prochain achat conseillé : l'objet disponible le moins cher (utilisé par le guide).
-- (L'augmentation de prix est la même pour tous les objets : inutile de l'appliquer ici.)
function Economy.nextSuggestion(owned: Owned, techs: Techs?): Items.Item?
	local best: Items.Item? = nil
	for _, item in Items.List do
		if not owned[item.id] and Economy.isUnlocked(item.id, owned, techs) then
			if best == nil or item.cost < best.cost then
				best = item
			end
		end
	end
	return best
end

-- Nombre de constructions possédées, décorations NON comprises
-- (sert à la progression et à la protection du coffre des bases toutes neuves).
function Economy.ownedCount(owned: Owned): number
	local count = 0
	for _, item in Items.List do
		if owned[item.id] and item.kind ~= "decor" then
			count += 1
		end
	end
	return count
end

-- Postes de travail du labo : ceux offerts au départ + ceux achetés au sous-sol.
function Economy.labSlots(owned: Owned): number
	local slots = Research.baseSlots
	for _, item in Items.List do
		if item.kind == "labslot" and owned[item.id] then
			slots += 1
		end
	end
	return math.min(slots, Research.maxScientists)
end

-- Multiplicateur de la vitesse de recherche (machines du sous-sol).
function Economy.researchMultiplier(owned: Owned): number
	local mult = 1
	for _, item in Items.List do
		if item.kind == "research" and owned[item.id] then
			mult *= item.researchMult or 1
		end
	end
	return mult
end

-- Points de recherche par seconde d'une base.
function Economy.researchRate(owned: Owned, scientists: { Research.Scientist }): number
	return Research.rate(scientists, Economy.labSlots(owned), Economy.researchMultiplier(owned))
end

-- Le niveau `level` de la tour est-il construit ? (sous-sol et rez-de-chaussée : toujours)
function Economy.levelBuilt(owned: Owned, level: number): boolean
	if level <= 0 then
		return true
	end
	for _, item in Items.List do
		if item.kind == "floor" and item.level == level then
			return owned[item.id] == true
		end
	end
	return false
end

-- Nombre total de constructions, décorations non comprises.
function Economy.buildingTotal(): number
	local count = 0
	for _, item in Items.List do
		if item.kind ~= "decor" then
			count += 1
		end
	end
	return count
end

-- Nombre de décorations possédées.
function Economy.decorCount(owned: Owned): number
	local count = 0
	for _, item in Items.List do
		if owned[item.id] and item.kind == "decor" then
			count += 1
		end
	end
	return count
end

return Economy
