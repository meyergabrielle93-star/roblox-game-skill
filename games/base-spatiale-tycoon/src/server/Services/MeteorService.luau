--[[
	MeteorService — des météorites tombent régulièrement sur chaque base active.
	N'importe quel membre de l'équipe peut les récolter (maintenir E / appuyer sur le bouton) :
	à deux, on en ramasse plus !
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Items = require(Shared.Items)

local DataService = require(script.Parent.DataService)

local MeteorService = {}

local addCredits: (plot: any, amount: number) -> ()
local effect: (plot: any, kind: string, ...any) -> ()
local activePlots: { [any]: boolean } = {}

local function scheduleNext(plot: any)
	plot.meteorState.nextAt = os.clock() + math.random(Config.Meteor.minInterval, Config.Meteor.maxInterval)
end

function MeteorService.attach(plot: any)
	plot.meteorState = { nextAt = 0, count = 0 }
	-- première météorite rapidement pour faire découvrir la mécanique
	plot.meteorState.nextAt = os.clock() + 12
	activePlots[plot] = true
end

function MeteorService.detach(plot: any)
	activePlots[plot] = nil
	plot.meteorState = nil
	plot.slot.meteors:ClearAllChildren()
end

local function spawnMeteor(plot: any)
	local state = plot.meteorState
	local spots = Items.Layout.MeteorSpots
	local spot = spots[math.random(1, #spots)]
	local o: CFrame = plot.slot.origin
	local ground = o * CFrame.new(spot.x + math.random(-3, 3), 1.6, spot.z + math.random(-3, 3))
	local token = plot.token

	local rock = Instance.new("Part")
	rock.Name = "Meteor"
	rock.Shape = Enum.PartType.Ball
	rock.Size = Vector3.new(3.2, 3.2, 3.2)
	rock.Material = Enum.Material.Basalt
	rock.Color = Color3.fromRGB(90, 70, 60)
	rock.Anchored = true
	rock.CanCollide = false
	rock.CFrame = ground + Vector3.new(25, 140, 0)
	rock:SetAttribute("PlotId", plot.id)

	local core = Instance.new("PointLight")
	core.Color = Color3.fromRGB(255, 140, 40)
	core.Range = 14
	core.Brightness = 3
	core.Parent = rock

	local fire = Instance.new("Fire")
	fire.Size = 6
	fire.Heat = 12
	fire.Parent = rock

	rock.Parent = plot.slot.meteors
	state.count += 1

	local fall = TweenService:Create(rock, TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = ground })
	fall:Play()
	fall.Completed:Wait()
	if not rock.Parent or plot.token ~= token then
		return
	end
	fire.Enabled = false
	rock.Color = Color3.fromRGB(255, 120, 40)
	rock.Material = Enum.Material.Neon
	rock.Size = Vector3.new(2.6, 2.6, 2.6)
	effect(plot, "meteorLanded", ground.Position)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Récolter"
	prompt.ObjectText = "Météorite"
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = rock

	local collected = false
	prompt.Triggered:Connect(function(player)
		if collected or plot.token ~= token or not table.find(plot.members, player) then
			return
		end
		collected = true
		local value = Economy.meteorValue(plot.incomePerSec)
		addCredits(plot, value)
		local profile = DataService.getProfile(player)
		if profile then
			profile.Data.stats.meteors += 1
		end
		effect(plot, "meteor", rock.Position, value, player.DisplayName)
		rock:Destroy()
	end)

	rock.Destroying:Connect(function()
		if plot.meteorState == state then
			state.count -= 1
		end
	end)

	task.delay(Config.Meteor.lifetime, function()
		if rock.Parent then
			rock:Destroy()
		end
	end)
end

function MeteorService.init(deps: { addCredits: any, effect: any })
	addCredits = deps.addCredits
	effect = deps.effect
	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for plot in activePlots do
				local state = plot.meteorState
				if state and plot.status == "active" and now >= state.nextAt then
					scheduleNext(plot)
					if state.count < Config.Meteor.maxPerPlot then
						task.spawn(spawnMeteor, plot)
					end
				end
			end
		end
	end)
end

return MeteorService
