--[[
	TravelService — téléportation rapide (boutons en haut de l'écran) :
	  - « Ma base » : vers le point d'apparition de sa base ;
	  - « Boutique » : vers la boutique de scientifiques.

	Garde-fous (pour ne pas casser le combat et le pillage) :
	  - impossible avec un butin sur soi : il faut le ramener à pied ;
	  - impossible juste après avoir été touché (Config.Travel.combatLock secondes) ;
	  - un délai entre deux téléportations (Config.Travel.cooldown), affiché sur les boutons
	    grâce à l'attribut joueur TravelReadyAt (heure serveur).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local CombatService = require(script.Parent.CombatService)
local RateLimiter = require(script.Parent.RateLimiter)

local TravelService = {}

local PlotService
local notify: (player: Player, text: string, kind: string?) -> ()
local readyAt: { [Player]: number } = {}

-- Point d'arrivée à la boutique : sur l'allée, côté station (le centre est occupé par un présentoir).
function TravelService.shopCFrame(): CFrame
	local x, z = Config.shopCenter()
	local center = Vector3.new(x, 0, z)
	local toHub = center.Unit
	local spot = center + toHub * (Config.Shop.radius - 6) + Vector3.new(math.random(-2, 2), 4, 0)
	return CFrame.lookAt(spot, Vector3.new(x, spot.Y, z))
end

-- Renvoie (autorisé, raison si refusé).
-- Règle externe (EventService) : une raison d'interdire la téléportation à ce joueur, ou nil.
TravelService.blockReason = nil :: ((player: Player) -> string?)?

function TravelService.check(player: Player, destination: string): (boolean, string?)
	if destination ~= "base" and destination ~= "shop" then
		return false, nil
	end
	local blocked = TravelService.blockReason and TravelService.blockReason(player)
	if blocked then
		return false, blocked
	end
	local root = CombatService.rootOf(player)
	if not root then
		return false, nil
	end
	if destination == "base" then
		local plot = PlotService.getPlot(player)
		if not plot or plot.status ~= "active" then
			return false, "Tu n'as pas encore de base : marche sur le cercle vert d'une base libre."
		end
	end
	local loot = player:GetAttribute("Loot")
	local science = player:GetAttribute("LootResearch")
	if (typeof(loot) == "number" and loot > 0) or (typeof(science) == "number" and science > 0) then
		return false, "Impossible de te téléporter avec un butin : ramène-le à pied !"
	end
	if CombatService.lastHitAge(player) < Config.Travel.combatLock then
		return false, "Impossible de te téléporter en plein combat. Mets-toi à l'abri quelques secondes."
	end
	local now = Workspace:GetServerTimeNow()
	local ready = readyAt[player] or 0
	if now < ready then
		return false, "Téléporteur en recharge : encore " .. math.ceil(ready - now) .. " s."
	end
	return true, nil
end

function TravelService.travel(player: Player, destination: unknown)
	if typeof(destination) ~= "string" then
		return
	end
	local ok, reason = TravelService.check(player, destination)
	if not ok then
		if reason then
			notify(player, reason, "error")
		end
		return
	end
	if destination == "base" then
		PlotService.teleportToPlot(player, PlotService.getPlot(player))
	else
		local character = player.Character
		if character then
			character:PivotTo(TravelService.shopCFrame())
		end
	end
	local ready = Workspace:GetServerTimeNow() + Config.Travel.cooldown
	readyAt[player] = ready
	player:SetAttribute("TravelReadyAt", ready)
	local arrived = CombatService.rootOf(player)
	Net.get("Effect"):FireClient(player, "teleport", arrived and arrived.Position)
end

function TravelService.clear(player: Player)
	readyAt[player] = nil
end

function TravelService.init(deps: { PlotService: any, notify: any })
	PlotService = deps.PlotService
	notify = deps.notify
	Net.get("Travel").OnServerEvent:Connect(function(player, destination)
		if RateLimiter.allow(player, "Travel", 0.5) then
			TravelService.travel(player, destination)
		end
	end)
end

return TravelService
