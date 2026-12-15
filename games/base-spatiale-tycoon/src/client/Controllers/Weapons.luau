--[[
	Weapons (client) — tirer avec l'arme en main et afficher les tirs de tout le monde.

	Le client envoie seulement "je tire avec cette arme vers ce point" (WeaponFire) ;
	le serveur décide de ce qui est touché. Les rayons visibles viennent de l'événement Shot.
	Armes automatiques : maintenir le clic (ou le doigt) tire en continu.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local WeaponList = require(Shared.Weapons)

local Effects = require(script.Parent.Effects)
local Audio = require(script.Parent.Audio)

local player = Players.LocalPlayer

local WeaponsController = {}

local TOWER_COLOR = Color3.fromRGB(255, 40, 60)

local fireRemote: RemoteEvent
local holding = false
local equipped: Tool? = nil

local function aimPoint(): Vector3
	local mouse = player:GetMouse()
	return mouse.Hit.Position
end

local lastLocalFire = 0

local function fireOnce(tool: Tool)
	local id = tool:GetAttribute("WeaponId")
	local weapon = if typeof(id) == "string" then WeaponList.ById[id] else nil
	if not weapon then
		return
	end
	local now = os.clock()
	if now - lastLocalFire < weapon.cooldown then
		return
	end
	lastLocalFire = now
	fireRemote:FireServer(weapon.id, aimPoint())
end

local function hookTool(tool: Tool)
	if tool:GetAttribute("Hooked") or tool:GetAttribute("WeaponId") == nil then
		return
	end
	tool:SetAttribute("Hooked", true)
	tool.Equipped:Connect(function()
		equipped = tool
	end)
	tool.Unequipped:Connect(function()
		if equipped == tool then
			equipped = nil
		end
		holding = false
	end)
	tool.Activated:Connect(function()
		local id = tool:GetAttribute("WeaponId")
		local weapon = if typeof(id) == "string" then WeaponList.ById[id] else nil
		if not weapon then
			return
		end
		if weapon.auto then
			if holding then
				return
			end
			holding = true
			task.spawn(function()
				while holding and equipped == tool and tool.Parent == player.Character do
					fireOnce(tool)
					task.wait(weapon.cooldown)
				end
				holding = false
			end)
		else
			fireOnce(tool)
		end
	end)
	tool.Deactivated:Connect(function()
		holding = false
	end)
end

local function watch(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("Tool") then
			hookTool(child)
		end
	end
	container.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			hookTool(child)
		end
	end)
end

-- Rayon lumineux entre deux points (dure une fraction de seconde).
local function drawBeam(from: Vector3, to: Vector3, color: Color3, width: number)
	local length = (to - from).Magnitude
	if length < 0.1 then
		return
	end
	local beam = Instance.new("Part")
	beam.Name = "ShotBeam"
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Material = Enum.Material.Neon
	beam.Color = color
	beam.Size = Vector3.new(width, width, length)
	beam.CFrame = CFrame.lookAt((from + to) / 2, to)
	beam.Transparency = 0.1
	beam.Parent = Workspace
	Debris:AddItem(beam, 0.08)
end

local function onShot(from: unknown, to: unknown, weaponId: unknown, _shooterId: unknown)
	if typeof(from) ~= "Vector3" or typeof(to) ~= "Vector3" or typeof(weaponId) ~= "string" then
		return
	end
	if weaponId == "tower" then
		drawBeam(from, to, TOWER_COLOR, 0.3)
		Audio.play("TowerShot", { at = from })
		Audio.play("Impact", { at = to })
		return
	end
	local weapon = WeaponList.ById[weaponId]
	if not weapon then
		return
	end
	local color = Color3.fromRGB(weapon.color[1], weapon.color[2], weapon.color[3])
	if weapon.kind == "melee" then
		Effects.burst(to, color, 12)
		Audio.play("Melee", { at = to })
		return
	end
	drawBeam(from, to, color, if weapon.id == "railgun" then 0.45 elseif weapon.id == "ion" then 0.6 else 0.2)
	local heavy = weapon.id == "railgun" or weapon.id == "ion"
	Audio.play(if heavy then "ShootHeavy" else "Shoot", { at = from })
	Audio.play("Impact", { at = to })
	if weapon.splash > 0 then
		Effects.burst(to, color, 40)
	end
end

function WeaponsController.init()
	fireRemote = Net.get("WeaponFire")
	Net.getUnreliable("Shot").OnClientEvent:Connect(onShot)

	local backpack = player:WaitForChild("Backpack")
	watch(backpack)
	player.CharacterAdded:Connect(function(character)
		holding = false
		equipped = nil
		watch(character)
		local newBackpack = player:WaitForChild("Backpack")
		if newBackpack ~= backpack then
			backpack = newBackpack
			watch(newBackpack)
		end
	end)
	if player.Character then
		watch(player.Character)
	end
end

return WeaponsController
