--[[
	BaseService — ce qui se passe DANS une base : achats, bâtiments, crédits, coffre, bonus, saut hyperespace.

	Deux réserves d'argent par base :
	  - le portefeuille (base.credits) : sert à acheter ; reçoit météorites, achats Robux, butins ;
	  - le coffre (base.vault) : reçoit les revenus automatiques ; à vider pour acheter ; pillable.

	Toute l'économie est calculée ici, côté serveur. Le client ne fait que lire les
	attributs de la base (Credits, IncomePerSec, Multiplier...) pour l'affichage.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Items = require(Shared.Items)
local Net = require(Shared.Net)

local DataService = require(script.Parent.DataService)
local ModelLibrary = require(script.Parent.ModelLibrary)
local ProductionService = require(script.Parent.ProductionService)
local MeteorService = require(script.Parent.MeteorService)
local DefenseService = require(script.Parent.DefenseService)
local WeaponService = require(script.Parent.WeaponService)
local ResearchService = require(script.Parent.ResearchService)
local ThemeService = require(script.Parent.ThemeService)
local ElevatorService = require(script.Parent.ElevatorService)
local Weapons = require(Shared.Weapons)
local RateLimiter = require(script.Parent.RateLimiter)

local BaseService = {}

local notify: (player: Player, text: string, kind: string?) -> ()
local padCooldown: { [BasePart]: number } = {}

local function effect(plot: any, kind: string, ...: any)
	local remote = Net.get("Effect")
	for _, member in plot.members do
		remote:FireClient(member, kind, ...)
	end
end
BaseService.effect = effect

-- Classement visible dans la liste des joueurs -------------------------------------------------------

local function setLeaderstat(player: Player, name: string, value: number)
	local leaderstats = player:FindFirstChild("leaderstats")
	local stat = leaderstats and leaderstats:FindFirstChild(name)
	if stat and stat:IsA("NumberValue") then
		stat.Value = math.floor(value)
	end
end

function BaseService.updateLeaderstats(plot: any)
	local base = plot.base
	if not base then
		return
	end
	for _, member in plot.members do
		setLeaderstat(member, "Crédits", base.credits)
		setLeaderstat(member, "Sauts", base.rebirths)
	end
end

function BaseService.clearLeaderstats(player: Player)
	setLeaderstat(player, "Crédits", 0)
	setLeaderstat(player, "Sauts", 0)
end

-- Boutons d'achat -------------------------------------------------------------------------------------

local function setPadState(pad: BasePart, state: string)
	pad:SetAttribute("State", state)
	local visible = state == "available"
	pad.Transparency = if visible then 0 else 1
	pad.CanCollide = visible
	pad.CanTouch = visible
	pad.CanQuery = visible
	local gui = pad:FindFirstChild("PadLabel")
	if gui and gui:IsA("BillboardGui") then
		gui.Enabled = visible
	end
end

function BaseService.refreshPads(plot: any)
	local base = plot.base
	for _, item in Items.List do
		local pad = plot.slot.pads[item.id]
		if not base then
			setPadState(pad, "hidden")
			continue
		end
		local cost = Economy.itemCost(item, base.rebirths)
		pad:SetAttribute("Cost", cost)
		local gui = pad:FindFirstChild("PadLabel")
		local costLabel = gui and gui:FindFirstChild("CostLabel")
		if costLabel and costLabel:IsA("TextLabel") then
			costLabel.Text = Format.cost(cost)
		end
		if base.owned[item.id] then
			setPadState(pad, "owned")
		elseif Economy.isUnlocked(item.id, base.owned, base.research.done) then
			setPadState(pad, "available")
		else
			setPadState(pad, "hidden")
		end
	end
end

-- Statistiques ----------------------------------------------------------------------------------------

local function anyMemberHas(plot: any, attribute: string): boolean
	for _, member in plot.members do
		if member:GetAttribute(attribute) == true then
			return true
		end
	end
	return false
end

function BaseService.context(plot: any): Economy.TeamContext
	local base = plot.base
	return {
		owned = base.owned,
		rebirths = base.rebirths,
		memberCount = #plot.members,
		hasDoubleCredits = anyMemberHas(plot, "Pass_DoubleCredits"),
		hasVip = anyMemberHas(plot, "Pass_VIP"),
		boostActive = base.boostUntil > os.time(),
		hasFlag = plot.hasFlag == true,
		techs = base.research.done,
		isChampion = plot.champion == true,
		friends = plot.friends or 0,
	}
end

function BaseService.refreshStats(plot: any)
	local model = plot.slot.model
	local base = plot.base
	if not base then
		plot.multiplier = 1
		plot.incomePerSec = 0
		for _, name in { "Credits", "IncomePerSec", "Rebirths", "BoostUntil", "OwnedCount", "Vault", "VaultCapacity", "VaultLockedUntil" } do
			model:SetAttribute(name, 0)
		end
		model:SetAttribute("Multiplier", 1)
		model:SetAttribute("CanRebirth", false)
		return
	end
	local ctx = BaseService.context(plot)
	plot.multiplier = Economy.teamMultiplier(ctx)
	plot.incomePerSec = Economy.incomePerSecond(ctx)
	plot.boostActive = ctx.boostActive
	model:SetAttribute("Credits", base.credits)
	model:SetAttribute("Multiplier", plot.multiplier)
	model:SetAttribute("IncomePerSec", plot.incomePerSec)
	model:SetAttribute("Rebirths", base.rebirths)
	model:SetAttribute("BoostUntil", base.boostUntil)
	model:SetAttribute("OwnedCount", Economy.ownedCount(base.owned))
	model:SetAttribute("CanRebirth", Economy.canRebirth(base.owned))
	model:SetAttribute("Vault", base.vault)
	model:SetAttribute("VaultCapacity", Economy.vaultCapacity(plot.incomePerSec))
	model:SetAttribute("VaultLockedUntil", plot.vaultLockedUntil or 0)
	model:SetAttribute("HasFlag", plot.hasFlag == true)
	model:SetAttribute("Champion", plot.champion == true)
	model:SetAttribute("Friends", plot.friends or 0)
	BaseService.updateLeaderstats(plot)
end

-- Crédits -----------------------------------------------------------------------------------------------

local function countEarned(plot: any, amount: number)
	plot.base.totalEarned += amount
	for _, member in plot.members do
		local profile = DataService.getProfile(member)
		if profile then
			profile.Data.stats.totalEarned += amount
		end
	end
end

-- Ajoute des crédits au portefeuille (le multiplicateur est déjà appliqué par l'appelant).
function BaseService.addCredits(plot: any, amount: number)
	local base = plot.base
	if not base or plot.status ~= "active" or amount <= 0 or amount ~= amount then
		return
	end
	base.credits += amount
	countEarned(plot, amount)
	plot.slot.model:SetAttribute("Credits", base.credits)
	BaseService.updateLeaderstats(plot)
end

-- Ajoute des revenus automatiques au coffre (plafonné). `returned` = butin rendu (pas compté comme gain).
function BaseService.addToVault(plot: any, amount: number, returned: boolean?)
	local base = plot.base
	if not base or plot.status ~= "active" or amount <= 0 or amount ~= amount then
		return
	end
	local capacity = Economy.vaultCapacity(plot.incomePerSec)
	local room = math.max(0, capacity - base.vault)
	local added = if returned then amount else math.min(amount, room)
	if added <= 0 then
		return -- coffre plein : il faut le vider !
	end
	base.vault += added
	if not returned then
		countEarned(plot, added)
	end
	plot.slot.model:SetAttribute("Vault", base.vault)
end

-- Un membre vide le coffre dans le portefeuille de l'équipe.
function BaseService.collectVault(plot: any, player: Player)
	local base = plot.base
	if not base or plot.status ~= "active" or not table.find(plot.members, player) then
		return
	end
	local amount = math.floor(base.vault)
	if amount <= 0 then
		notify(player, "Le coffre est vide pour l'instant.", "info")
		return
	end
	base.vault -= amount
	base.credits += amount
	local model = plot.slot.model
	model:SetAttribute("Vault", base.vault)
	model:SetAttribute("Credits", base.credits)
	BaseService.updateLeaderstats(plot)
	effect(plot, "vaultCollect", amount, plot.slot.vault.model:GetPivot().Position)
end

function BaseService.addBoost(plot: any, seconds: number)
	local base = plot.base
	if not base then
		return
	end
	base.boostUntil = math.max(base.boostUntil, os.time()) + seconds
	BaseService.refreshStats(plot)
end

-- Montage / démontage d'une base sur un terrain ---------------------------------------------------------

function BaseService.mount(plot: any)
	local base = plot.base
	DataService.sanitizeBase(base)
	ProductionService.detach(plot)
	MeteorService.detach(plot)
	DefenseService.detach(plot)
	plot.busy = false
	for _, child in plot.slot.buildings:GetChildren() do
		child:Destroy()
	end
	ThemeService.apply(plot)
	for _, item in Items.List do
		if base.owned[item.id] then
			ModelLibrary.buildItem(plot.slot.buildings, plot.slot.origin, item, ThemeService.accent(plot))
		end
	end
	BaseService.refreshPads(plot)
	BaseService.refreshStats(plot)
	ProductionService.attach(plot)
	MeteorService.attach(plot)
	DefenseService.attach(plot)
	WeaponService.syncPlot(plot)
	ElevatorService.refresh(plot)
	ResearchService.publish(plot)
end

function BaseService.unmount(plot: any)
	ProductionService.detach(plot)
	MeteorService.detach(plot)
	DefenseService.detach(plot)
	for _, child in plot.slot.buildings:GetChildren() do
		child:Destroy()
	end
	local base = plot.base
	plot.base = nil
	BaseService.refreshPads(plot)
	BaseService.refreshStats(plot)
	ElevatorService.refresh(plot)
	ResearchService.publish(plot)
	ThemeService.apply(plot) -- terrain libre : thème Standard
	plot.base = base
end

-- Achats ----------------------------------------------------------------------------------------------------

function BaseService.tryPurchase(plot: any, itemId: string, player: Player)
	local base = plot.base
	if not base or plot.status ~= "active" or plot.busy then
		return
	end
	local item = Items.ById[itemId]
	if not item then
		return
	end
	local ok, reason = Economy.canBuy(itemId, base.owned, base.credits, base.rebirths, base.research.done)
	if not ok then
		if reason == "credits" and RateLimiter.allow(player, "NoCredits", 2.5) then
			local missing = Economy.itemCost(item, base.rebirths) - base.credits
			notify(player, "Il te manque " .. Format.credits(missing) .. " pour " .. item.name .. ".", "error")
		end
		return
	end

	base.credits -= Economy.itemCost(item, base.rebirths)
	base.owned[itemId] = true

	local profile = DataService.getProfile(player)
	if profile then
		profile.Data.stats.purchases += 1
	end

	local model = ModelLibrary.buildItem(plot.slot.buildings, plot.slot.origin, item, ThemeService.accent(plot))
	BaseService.refreshPads(plot)
	BaseService.refreshStats(plot)
	ProductionService.refresh(plot)
	DefenseService.refresh(plot)
	WeaponService.syncPlot(plot)
	ElevatorService.refresh(plot)
	if item.kind == "labslot" or item.kind == "research" then
		ResearchService.publish(plot) -- nouveau poste ou recherche plus rapide
	end

	effect(plot, "purchase", itemId, model:GetPivot().Position)
	for _, weapon in Weapons.List do
		if weapon.unlockedBy == itemId then
			for _, member in plot.members do
				notify(member, "🔫 Nouvelle arme débloquée : " .. weapon.name .. " ! (" .. weapon.description .. ")", "success")
			end
		end
	end
	for _, member in plot.members do
		if member ~= player then
			notify(member, player.DisplayName .. " a construit : " .. item.name, "info")
		end
	end
	if item.kind == "rocket" then
		for _, member in plot.members do
			notify(member, "🚀 La fusée est prête ! Ouvre le menu HYPERESPACE pour faire le saut.", "success")
		end
	end
end

local function onPadTouched(plot: any, pad: BasePart, hit: BasePart)
	local character = hit:FindFirstAncestorOfClass("Model")
	local player = character and Players:GetPlayerFromCharacter(character)
	if not player or not table.find(plot.members, player) then
		return
	end
	local humanoid = (character :: Model):FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	local now = os.clock()
	if padCooldown[pad] and now - padCooldown[pad] < 0.4 then
		return
	end
	padCooldown[pad] = now
	BaseService.tryPurchase(plot, pad.Name, player)
end

-- Saut hyperespace (renaissance) ------------------------------------------------------------------------------

local function launchRocket(plot: any)
	local rocket = plot.slot.buildings:FindFirstChild("rocket")
	if not rocket or not rocket:IsA("Model") then
		return
	end
	local engine = rocket:FindFirstChild("Engine")
	if engine then
		local fire = Instance.new("Fire")
		fire.Size = 10
		fire.Heat = 25
		fire.Color = Color3.fromRGB(255, 150, 40)
		fire.SecondaryColor = Color3.fromRGB(255, 240, 120)
		fire.Parent = engine
	end
	local start = rocket:GetPivot()
	local elapsed = 0
	local duration = 4
	while elapsed < duration and rocket.Parent do
		elapsed += RunService.Heartbeat:Wait()
		local t = elapsed / duration
		rocket:PivotTo(start + Vector3.new(0, 260 * t * t, 0))
	end
end

function BaseService.rebirth(plot: any, player: Player)
	local base = plot.base
	if not base or plot.status ~= "active" or plot.busy then
		return
	end
	if not Economy.canRebirth(base.owned) then
		notify(player, "Construis d'abord la Fusée interstellaire !", "error")
		return
	end
	plot.busy = true
	local token = plot.token
	effect(plot, "launch")
	launchRocket(plot)

	if plot.token ~= token or plot.base ~= base then
		return -- l'équipe a changé pendant le décollage : rien n'est réinitialisé
	end

	base.rebirths += 1
	base.credits = Config.StartingCredits
	base.vault = 0
	base.owned = {}
	-- les avancées et les scientifiques sont conservés : la recherche continue d'une partie à l'autre
	for _, member in plot.members do
		local profile = DataService.getProfile(member)
		if profile then
			profile.Data.stats.rebirths += 1
		end
	end

	BaseService.mount(plot)
	effect(plot, "rebirth", base.rebirths)
	for _, member in plot.members do
		notify(
			member,
			"SAUT HYPERESPACE n°" .. base.rebirths .. " ! Revenus permanents " .. Format.multiplier(1 + Config.RebirthBonus * base.rebirths) .. ".",
			"success"
		)
	end
end

-- Initialisation ---------------------------------------------------------------------------------------------

function BaseService.init(plots: { any }, deps: { notify: any })
	notify = deps.notify
	for _, plot in plots do
		for _, pad in plot.slot.pads do
			pad.Touched:Connect(function(hit)
				onPadTouched(plot, pad, hit)
			end)
		end
		BaseService.refreshPads(plot)
		BaseService.refreshStats(plot)
	end

	Net.get("RequestRebirth").OnServerEvent:Connect(function(player)
		if not RateLimiter.allow(player, "Rebirth", 5) then
			return
		end
		for _, plot in plots do
			if table.find(plot.members, player) then
				BaseService.rebirth(plot, player)
				break
			end
		end
	end)

	-- Vérifie chaque seconde si un boost vient de se terminer.
	task.spawn(function()
		while true do
			task.wait(1)
			for _, plot in plots do
				if plot.base and plot.status == "active" then
					local active = plot.base.boostUntil > os.time()
					if active ~= plot.boostActive then
						BaseService.refreshStats(plot)
					end
				end
			end
		end
	end)
end

return BaseService
