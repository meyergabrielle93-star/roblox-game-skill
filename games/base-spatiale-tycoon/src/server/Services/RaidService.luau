--[[
	RaidService — le coffre-fort de chaque base et le pillage.

	  - Les revenus automatiques (cristaux, bâtiments passifs) s'accumulent dans le coffre
	    (BaseService.addToVault). Un membre de l'équipe va le vider ("Récupérer") pour pouvoir acheter.
	  - Un joueur d'une autre équipe peut le piller ("Piller", maintenir quelques secondes) :
	    il emporte une partie du coffre (Economy.raidAmount) et doit la ramener dans SA base.
	    Chargé, il est ralenti. S'il est éliminé (ou quitte son équipe), le butin retourne au coffre volé.
	  - Après un pillage, le coffre est verrouillé un moment. Les toutes jeunes bases sont protégées.
	  - Le pilleur vole aussi une partie de la RECHERCHE en cours de la base pillée : une fois le butin
	    ramené, ces points s'ajoutent à l'avancée que son équipe recherchait au moment du braquage.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Research = require(Shared.Research)
local Net = require(Shared.Net)

local CombatService = require(script.Parent.CombatService)
local DataService = require(script.Parent.DataService)
local ResearchService = require(script.Parent.ResearchService)

local RaidService = {}

type Carrier = {
	amount: number,
	sourcePlot: any,
	sourceBase: any,
	sourceToken: number,
	crate: BasePart?,
	research: number, -- points de recherche volés
	researchFrom: string?, -- avancée de la base pillée d'où ils viennent
	researchTo: string?, -- avancée que menait l'équipe du pilleur au moment du braquage
}

local BaseService
local PlotService
local PlayerService
local notify: (player: Player, text: string, kind: string?) -> ()
local carriers: { [Player]: Carrier } = {}
local lastAlert: { [any]: number } = {}
local plots: { any } = {}

-- Visuel : une caisse lumineuse sur le dos du pilleur.
local function attachCrate(player: Player): BasePart?
	local character = player.Character
	local torso = character and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso"))
	if not torso or not torso:IsA("BasePart") then
		return nil
	end
	local crate = Instance.new("Part")
	crate.Name = "LootCrate"
	crate.Size = Vector3.new(2.2, 2.2, 1.6)
	crate.Color = Color3.fromRGB(255, 200, 60)
	crate.Material = Enum.Material.Neon
	crate.CanCollide = false
	crate.CanQuery = false
	crate.CanTouch = false
	crate.Massless = true
	crate.CFrame = torso.CFrame * CFrame.new(0, 0.3, 1.5)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = torso
	weld.Part1 = crate
	weld.Parent = crate
	local light = Instance.new("PointLight")
	light.Color = crate.Color
	light.Range = 10
	light.Parent = crate
	crate.Parent = character
	return crate
end

-- Alarme de la base pillée : elle sonne tant qu'un pilleur porte son butin (attribut "Alarm"
-- du modèle de la base, avec la position du coffre dans "AlarmAt").
local function refreshAlarm(plot: any)
	local model = plot.slot and plot.slot.model
	if not model then
		return
	end
	local active = false
	for _, carrier in carriers do
		if carrier.sourcePlot == plot then
			active = true
			break
		end
	end
	if active and plot.slot.vault then
		model:SetAttribute("AlarmAt", plot.slot.vault.model:GetPivot().Position)
	end
	model:SetAttribute("Alarm", active)
end
RaidService.refreshAlarm = refreshAlarm

local function setLoot(player: Player, carrier: Carrier?)
	if carrier then
		carriers[player] = carrier
		refreshAlarm(carrier.sourcePlot)
	else
		local previous = carriers[player]
		carriers[player] = nil
		if previous and previous.crate then
			previous.crate:Destroy()
		end
		if previous then
			refreshAlarm(previous.sourcePlot)
		end
	end
	if player.Parent == Players then
		player:SetAttribute("Loot", if carrier then carrier.amount else 0)
		player:SetAttribute("LootResearch", if carrier then carrier.research else 0)
		player:SetAttribute("LootTech", if carrier and carrier.researchTo then carrier.researchTo else "")
		PlayerService.applyMovement(player)
	end
end

-- Le butin retourne au coffre d'où il a été volé (si cette base est toujours là).
local function returnLoot(player: Player, reason: string)
	local carrier = carriers[player]
	if not carrier then
		return
	end
	setLoot(player, nil)
	local plot = carrier.sourcePlot
	if plot.base == carrier.sourceBase and plot.token == carrier.sourceToken and plot.status == "active" then
		BaseService.addToVault(plot, carrier.amount, true)
		if carrier.research > 0 and carrier.researchFrom then
			ResearchService.addProgress(plot, carrier.researchFrom, carrier.research)
		end
		for _, member in plot.members do
			notify(
				member,
				"Butin récupéré : "
					.. Format.credits(carrier.amount)
					.. (if carrier.research > 0 then " et " .. carrier.research .. " PR de recherche" else "")
					.. " revient à ta base.",
				"success"
			)
		end
	end
	if player.Parent == Players then
		notify(player, "Butin perdu (" .. reason .. ").", "error")
	end
end

local function isInsidePlot(plot: any, position: Vector3): boolean
	local rel = plot.slot.origin:PointToObjectSpace(position)
	return Items.isInsideBase(rel.X, rel.Z) -- la tour du QG fait partie de la base
end

local function deposit(player: Player, plot: any, carrier: Carrier)
	setLoot(player, nil)
	BaseService.addCredits(plot, carrier.amount)
	local scienceText = ""
	if carrier.research > 0 and carrier.researchTo then
		ResearchService.addProgress(plot, carrier.researchTo, carrier.research)
		local tech = Research.TechById[carrier.researchTo]
		scienceText = " et +" .. carrier.research .. " PR pour « " .. (if tech then tech.name else "?") .. " »"
	end
	DataService.bumpStat(player, "raids")
	BaseService.effect(plot, "raidSuccess", carrier.amount)
	for _, member in plot.members do
		notify(member, "Pillage réussi : +" .. Format.credits(carrier.amount) .. scienceText .. ".", "success")
	end
end

-- Peut-on piller ce coffre maintenant ?
-- Renvoie (crédits, raison si refus, points de recherche volables).
-- Règle externe (EventService) : une raison de bloquer tous les pillages, ou nil.
RaidService.blockReason = nil :: (() -> string?)?

function RaidService.raidCheck(player: Player, plot: any): (number, string?, number)
	local blocked = RaidService.blockReason and RaidService.blockReason()
	if blocked then
		return 0, blocked, 0
	end
	local thiefPlot = CombatService.teamOf(player)
	if not thiefPlot then
		return 0, "Il te faut une base pour piller.", 0
	end
	if thiefPlot == plot then
		return 0, nil, 0
	end
	local base = plot.base
	if not base or plot.status ~= "active" then
		return 0, nil, 0
	end
	if carriers[player] then
		return 0, "Ramène d'abord ton butin.", 0
	end
	if (plot.vaultLockedUntil or 0) > os.time() then
		return 0, "Coffre verrouillé, il vient d'être pillé.", 0
	end
	if Economy.ownedCount(base.owned) < Config.Vault.protectedUntilOwned then
		return 0, "Base débutante, coffre protégé.", 0
	end
	local root = CombatService.rootOf(player)
	local vaultPosition = plot.slot.vault.model:GetPivot().Position
	if not root or (root.Position - vaultPosition).Magnitude > 16 then
		return 0, nil, 0
	end
	local amount = Economy.raidAmount(base.vault, base.owned)
	-- la science ne se vole que si l'équipe du pilleur a une recherche en cours
	local research = if ResearchService.currentTech(thiefPlot) then Research.stealAmount(base.research) else 0
	if amount <= 0 and research <= 0 then
		return 0, "Coffre presque vide.", 0
	end
	return amount, nil, research
end

local function onRaid(player: Player, plot: any)
	local amount, reason, research = RaidService.raidCheck(player, plot)
	if amount <= 0 and research <= 0 then
		if reason then
			notify(player, reason, "error")
		end
		return
	end
	local base = plot.base
	base.vault -= amount
	plot.vaultLockedUntil = os.time() + Config.Vault.raidCooldown
	plot.slot.model:SetAttribute("Vault", base.vault)
	plot.slot.model:SetAttribute("VaultLockedUntil", plot.vaultLockedUntil)

	local thiefPlot = CombatService.teamOf(player)
	local stolenResearch, fromTech = 0, nil
	if research > 0 and thiefPlot then
		stolenResearch, fromTech = ResearchService.steal(plot)
	end
	local carrier: Carrier = {
		amount = amount,
		sourcePlot = plot,
		sourceBase = base,
		sourceToken = plot.token,
		crate = nil,
		research = stolenResearch,
		researchFrom = fromTech,
		researchTo = if stolenResearch > 0 and thiefPlot then ResearchService.currentTech(thiefPlot) else nil,
	}
	setLoot(player, carrier)
	carrier.crate = attachCrate(player)

	local loot = Format.credits(amount) .. (if stolenResearch > 0 then " + " .. stolenResearch .. " PR de recherche" else "")
	local hint = ""
	if stolenResearch <= 0 and thiefPlot and not ResearchService.currentTech(thiefPlot) then
		hint = " Lance une recherche pour voler aussi de la science."
	end
	notify(player, "Butin : " .. loot .. ". Ramène-le chez toi sans mourir." .. hint, "success")
	BaseService.effect(plot, "raided", amount)
	-- explosion du coffre, entendue par tous ceux qui sont autour
	Net.get("Effect"):FireAllClients("vaultBlast", plot.slot.vault.model:GetPivot().Position)
	for _, member in plot.members do
		notify(member, player.DisplayName .. " a pillé " .. loot .. ". Élimine-le pour le récupérer.", "error")
	end
end

local function onRaidStart(player: Player, plot: any)
	local amount, _, research = RaidService.raidCheck(player, plot)
	if amount <= 0 and research <= 0 then
		return
	end
	local now = os.clock()
	if now - (lastAlert[plot] or 0) < 6 then
		return
	end
	lastAlert[plot] = now
	BaseService.effect(plot, "raidAlert")
	for _, member in plot.members do
		notify(member, player.DisplayName .. " pille ton coffre.", "error")
	end
end

local function updateLabels()
	local now = os.time()
	for _, plot in plots do
		local label = plot.slot.vault.label
		local base = plot.base
		if not base or plot.status ~= "active" then
			label.Text = "Coffre"
			label.TextColor3 = Color3.fromRGB(180, 185, 200)
			continue
		end
		local capacity = Economy.vaultCapacity(plot.incomePerSec)
		local amount = math.floor(base.vault)
		local line2: string
		if (plot.vaultLockedUntil or 0) > now then
			line2 = "verrouillé " .. (plot.vaultLockedUntil - now) .. " s"
		elseif Economy.ownedCount(base.owned) < Config.Vault.protectedUntilOwned then
			line2 = "protégé"
		elseif amount >= capacity then
			line2 = "plein"
		else
			line2 = "max " .. Format.number(capacity)
		end
		label.Text = Format.credits(amount) .. "\n" .. line2
		label.TextColor3 = if amount >= capacity then Color3.fromRGB(255, 90, 90) else Color3.fromRGB(255, 210, 70)
	end
end

function RaidService.carrying(player: Player): number
	local carrier = carriers[player]
	return if carrier then carrier.amount else 0
end

-- Rend le butin d'un joueur à la base volée (ex. avant un événement de l'Arène).
function RaidService.returnLoot(player: Player, reason: string)
	returnLoot(player, reason)
end

function RaidService.clear(player: Player)
	returnLoot(player, "déconnexion")
end

function RaidService.init(allPlots: { any }, deps: { BaseService: any, PlotService: any, PlayerService: any, notify: any })
	plots = allPlots
	BaseService = deps.BaseService
	PlotService = deps.PlotService
	PlayerService = deps.PlayerService
	notify = deps.notify

	for _, plot in plots do
		local vault = plot.slot.vault
		vault.collectPrompt.Triggered:Connect(function(player)
			if PlotService.getPlot(player) == plot then
				BaseService.collectVault(plot, player)
			end
		end)
		vault.raidPrompt.PromptButtonHoldBegan:Connect(function(player)
			onRaidStart(player, plot)
		end)
		vault.raidPrompt.Triggered:Connect(function(player)
			onRaid(player, plot)
		end)
	end

	CombatService.onDeath(function(victim)
		returnLoot(victim, "éliminé")
	end)
	PlotService.onPlayerPlotChanged(function(player)
		returnLoot(player, "changement d'équipe")
	end)

	task.spawn(function()
		local labelTimer = 0
		while true do
			task.wait(0.25)
			for player, carrier in carriers do
				local plot = CombatService.teamOf(player)
				if not plot then
					returnLoot(player, "plus d'équipe")
					continue
				end
				local root = CombatService.rootOf(player)
				if root and isInsidePlot(plot, root.Position) then
					deposit(player, plot, carrier)
				end
			end
			labelTimer += 0.25
			if labelTimer >= 0.5 then
				labelTimer = 0
				local ok, err = pcall(updateLabels)
				if not ok then
					warn("[RaidService] " .. tostring(err))
				end
			end
		end
	end)
end

return RaidService
