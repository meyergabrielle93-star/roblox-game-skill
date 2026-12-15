--[[
	ArenaService — le drapeau au centre de l'Arène.

	  - Une seule équipe à la fois possède le drapeau : elle gagne Config.Arena.bonus sur ses revenus.
	  - Pour le prendre, une équipe doit rester SEULE dans le cercle de capture
	    (Config.Arena.captureTime secondes, plus rapide si les 2 membres du duo sont là).
	  - Si plusieurs équipes sont dans le cercle, la capture est bloquée ("contesté").
	  - Si le cercle est vide, la progression redescend. L'équipe qui tient le drapeau le garde
	    tant qu'on ne le lui prend pas (ou qu'elle quitte le serveur).

	Pendant la saison de Noël (attribut Season de Workspace), le drapeau devient un sapin, qui se
	prend de la même façon. Pendant les mini-jeux (ArenaService.paused), drapeau et sapin
	disparaissent : il ne reste que l'Arène.

	État répliqué sur le modèle Workspace.World.Arena :
	  OwnerPlotId, CapturePlotId, CaptureProgress (0..1), Contested, Prize ("flag", "tree", "hidden")
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local CombatService = require(script.Parent.CombatService)
local DataService = require(script.Parent.DataService)
local SeasonDecor = require(script.Parent.SeasonDecor)

local ArenaService = {}

local TICK = 0.25
local NEUTRAL = Color3.fromRGB(235, 235, 240)

local BaseService
local notify: (player: Player, text: string, kind: string?) -> ()
local arena: any
local plots: { any } = {}

local owner: any? = nil
local capturer: any? = nil
local progress = 0

function ArenaService.owner(): any?
	return owner
end

local function teamLabel(plot: any): string
	local name = plot.slot.model:GetAttribute("TeamName")
	return if typeof(name) == "string" and name ~= "" then name else "Base " .. plot.id
end

-------------------------------------------------------------------------------------------------
-- Apparence : drapeau, sapin (Noël) ou rien (mini-jeux)

local tree: Model? = nil
local look = ""

local function seasonOn(): boolean
	local season = Workspace:GetAttribute("Season")
	return typeof(season) == "string" and season ~= ""
end

-- « drapeau » ou « sapin » selon la période.
function ArenaService.prizeName(): string
	return if seasonOn() then "sapin" else "drapeau"
end

local function labelText(): string
	if owner then
		local bonus = math.floor((Config.Arena.bonus - 1) * 100 + 0.5)
		return teamLabel(owner) .. "\n+" .. bonus .. " %"
	end
	return if seasonOn() then "Sapin libre" else "Drapeau libre"
end

local function setShown(part: BasePart, shown: boolean)
	if part:GetAttribute("BaseTransparency") == nil then
		part:SetAttribute("BaseTransparency", part.Transparency)
		part:SetAttribute("BaseCollide", part.CanCollide)
	end
	part.Transparency = if shown then part:GetAttribute("BaseTransparency") :: number else 1
	part.CanCollide = shown and part:GetAttribute("BaseCollide") == true
end

-- Ce qui doit se voir au centre de l'Arène en ce moment.
function ArenaService.wantedLook(): string
	if ArenaService.paused then
		return "hidden"
	end
	return if seasonOn() then "tree" else "flag"
end

function ArenaService.tree(): Model?
	return tree
end

function ArenaService.refreshLook()
	local want = ArenaService.wantedLook()
	if want == look then
		return
	end
	look = want
	for index, part in arena.flagParts do
		-- le podium reste sous le sapin ; le mât, la boule et le drapeau partent
		setShown(part, want == "flag" or (want == "tree" and index == 1))
	end
	if want == "hidden" then
		arena.captureRing.Transparency = 1
	end
	arena.flagGui.Enabled = want ~= "hidden"
	if want == "tree" then
		if not tree then
			tree = SeasonDecor.buildFlagTree(arena.center)
		end
		local t = tree :: Model
		SeasonDecor.paintFlagTree(t, if owner then owner.slot.color else nil)
		t.Parent = arena.model
	elseif tree then
		tree.Parent = nil
	end
	arena.flagLabel.Text = labelText()
	arena.model:SetAttribute("Prize", want)
end

local function setOwner(plot: any?)
	local previous = owner
	owner = plot
	if previous then
		previous.hasFlag = false
		BaseService.refreshStats(previous)
	end
	if plot then
		plot.hasFlag = true
		BaseService.refreshStats(plot)
		for _, member in plot.members do
			DataService.bumpStat(member, "captures")
		end
	end

	arena.model:SetAttribute("OwnerPlotId", if plot then plot.id else 0)
	arena.flag.Color = if plot then plot.slot.color else NEUTRAL
	arena.flag.Material = Enum.Material.Fabric -- tissu aux couleurs de l'équipe (sans néon)
	if tree then
		SeasonDecor.paintFlagTree(tree, if plot then plot.slot.color else nil)
	end
	local bonus = math.floor((Config.Arena.bonus - 1) * 100 + 0.5)
	arena.flagLabel.Text = labelText()
	arena.flagLabel.TextColor3 = if plot then plot.slot.color else NEUTRAL
	local prize = ArenaService.prizeName()

	local effect = Net.get("Effect")
	for _, player in Players:GetPlayers() do
		if plot then
			notify(player, teamLabel(plot) .. " prend le " .. prize .. " (+" .. bonus .. " %).", if plot.members[1] == player or plot.members[2] == player then "success" else "info")
			effect:FireClient(player, "flag", plot.id)
		elseif previous then
			notify(player, "Le " .. prize .. " est libre.", "info")
		end
	end
end

-- Figé pendant les événements de l'Arène (EventService) : personne ne peut prendre le drapeau.
ArenaService.paused = false

local function step()
	ArenaService.refreshLook()
	if ArenaService.paused then
		arena.model:SetAttribute("CapturePlotId", 0)
		arena.model:SetAttribute("CaptureProgress", 0)
		arena.model:SetAttribute("Contested", false)
		capturer = nil
		progress = 0
		return
	end
	-- l'équipe qui tenait le drapeau a quitté sa base : le drapeau redevient libre
	if owner and (owner.status == "free" or #owner.members == 0) then
		setOwner(nil)
	end
	if capturer and (capturer.status == "free" or #capturer.members == 0) then
		capturer = nil
		progress = 0
	end

	local center = arena.center
	local inZone: { [any]: number } = {}
	local teams = 0
	for _, player in Players:GetPlayers() do
		local plot = CombatService.teamOf(player)
		local root = plot and CombatService.rootOf(player)
		if plot and root then
			local flat = Vector3.new(root.Position.X - center.X, 0, root.Position.Z - center.Z)
			if flat.Magnitude <= Config.Arena.captureRadius and root.Position.Y < center.Y + 20 then
				if not inZone[plot] then
					teams += 1
				end
				inZone[plot] = (inZone[plot] or 0) + 1
			end
		end
	end

	local contested = teams > 1
	if teams == 1 then
		local team, count = next(inZone)
		if team == owner then
			-- l'équipe qui tient le drapeau défend : la capture adverse retombe
			progress = math.max(0, progress - TICK / Config.Arena.captureTime)
		else
			if capturer ~= team then
				capturer = team
				progress = 0
			end
			local duration = if (count :: number) >= 2 then Config.Arena.duoCaptureTime else Config.Arena.captureTime
			progress += TICK / duration
			if progress >= 1 then
				progress = 0
				capturer = nil
				setOwner(team)
			end
		end
	elseif teams == 0 then
		progress = math.max(0, progress - TICK / Config.Arena.captureTime)
	end
	if progress <= 0 and not contested then
		capturer = nil
	end

	arena.model:SetAttribute("CapturePlotId", if capturer then capturer.id else 0)
	arena.model:SetAttribute("CaptureProgress", math.floor(progress * 100) / 100)
	arena.model:SetAttribute("Contested", contested)
	local ring = arena.captureRing
	if contested then
		ring.Color = Color3.fromRGB(255, 70, 70)
		ring.Transparency = 0.3
	elseif capturer then
		ring.Color = capturer.slot.color
		ring.Transparency = 0.6 - 0.4 * progress
	else
		ring.Color = if owner then owner.slot.color else NEUTRAL
		ring.Transparency = 0.6
	end
end

ArenaService.step = step

function ArenaService.init(allPlots: { any }, deps: { BaseService: any, notify: any, arena: any })
	plots = allPlots
	BaseService = deps.BaseService
	notify = deps.notify
	arena = deps.arena
	for _, plot in plots do
		plot.hasFlag = false
	end
	ArenaService.refreshLook()
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(step)
			if not ok then
				warn("[ArenaService] " .. tostring(err))
			end
		end
	end)
end

return ArenaService
