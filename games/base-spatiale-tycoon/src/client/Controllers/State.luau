--[[
	State — ce que le client sait de sa partie, lu depuis les attributs répliqués :
	  joueur : PlotId, Loaded, Pass_*, Setting_*
	  base   : Credits, Vault, VaultCapacity, IncomePerSec, Multiplier, Rebirths, BoostUntil, CanRebirth, TeamName...
	  arène  : OwnerPlotId, CapturePlotId, CaptureProgress, Contested (Workspace.World.Arena)
	Le client n'a aucune autorité : il affiche seulement.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local State = {}

State.plot = nil :: Model?
local changed = Instance.new("BindableEvent")
State.Changed = changed.Event -- (raison: string)

local plotConnection: RBXScriptConnection? = nil

local function plotsFolder(): Folder
	return Workspace:WaitForChild("Plots") :: Folder
end

function State.getPlotModel(id: number): Model?
	if id <= 0 then
		return nil
	end
	return plotsFolder():FindFirstChild("Plot" .. id) :: Model?
end

function State.allPlots(): { Model }
	local list = {}
	for _, child in plotsFolder():GetChildren() do
		if child:IsA("Model") then
			table.insert(list, child)
		end
	end
	return list
end

function State.arena(): Model?
	local world = Workspace:FindFirstChild("World")
	local arena = world and world:FindFirstChild("Arena")
	return if arena and arena:IsA("Model") then arena else nil
end

function State.loot(): number
	local loot = player:GetAttribute("Loot")
	return if typeof(loot) == "number" then loot else 0
end

function State.get(name: string): any
	local plot = State.plot
	return plot and plot:GetAttribute(name)
end

function State.number(name: string): number
	local value = State.get(name)
	return if typeof(value) == "number" then value else 0
end

function State.setting(key: string): boolean
	return player:GetAttribute("Setting_" .. key) ~= false
end

function State.hasPass(key: string): boolean
	return player:GetAttribute("Pass_" .. key) == true
end

function State.isHost(): boolean
	return State.plot ~= nil and State.get("HostUserId") == player.UserId
end

function State.memberCount(): number
	if not State.plot then
		return 0
	end
	local count = 0
	if (State.get("HostUserId") or 0) ~= 0 then
		count += 1
	end
	if (State.get("PartnerUserId") or 0) ~= 0 then
		count += 1
	end
	return count
end

local function bindPlot()
	if plotConnection then
		plotConnection:Disconnect()
		plotConnection = nil
	end
	local id = player:GetAttribute("PlotId")
	State.plot = State.getPlotModel(if typeof(id) == "number" then id else 0)
	if State.plot then
		plotConnection = State.plot.AttributeChanged:Connect(function(name)
			changed:Fire(name)
		end)
	end
	changed:Fire("Plot")
end

function State.init()
	plotsFolder()
	player.AttributeChanged:Connect(function(name)
		if name == "PlotId" then
			bindPlot()
		else
			changed:Fire(name)
		end
	end)
	bindPlot()
end

return State
