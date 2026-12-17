--[[
	Jetpack — vol en jet pack (débloqué par la Propulsion ionique, voir shared/Gear.luau).

	Maintenir Saut en l'air (Espace, bouton de saut sur mobile, A à la manette) : le personnage
	monte tant qu'il reste du carburant et qu'il est sous l'altitude maximale (sous le haut des murs
	des bases ; plus haut pendant la Course au jet pack, attribut JetpackCeiling). Le réservoir se
	recharge au sol. Pas de vol avec un butin sur soi.
	Le personnage appartient physiquement à son joueur : le vol est calculé ici ; le serveur
	affiche seulement les flammes (JetpackThrust) et refuse les flammes sans jet pack.
	Une petite jauge de carburant s'affiche en bas de l'écran quand le réservoir n'est pas plein.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Gear = require(Shared.Gear)
local Net = require(Shared.Net)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Audio = require(script.Parent.Audio)

local new = Widgets.new
local player = Players.LocalPlayer

local Jetpack = {}

local JUMP_HOLD = 0.2 -- une demande de saut compte comme « maintenue » pendant 0,2 s (mobile)

local fuel = Gear.Jetpack.fuel
local thrusting = false
local lastJumpRequest = -math.huge
local gauge: Frame
local gaugeFill: Frame

local function carrying(): boolean
	local loot = player:GetAttribute("Loot")
	local science = player:GetAttribute("LootResearch")
	return (typeof(loot) == "number" and loot > 0) or (typeof(science) == "number" and science > 0)
end

local function jumpHeld(): boolean
	return UserInputService:IsKeyDown(Enum.KeyCode.Space)
		or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
		or os.clock() - lastJumpRequest < JUMP_HOLD
end

local thrustSound: Sound? = nil

local function setThrust(on: boolean)
	if on ~= thrusting then
		thrusting = on
		Net.get("JetpackThrust"):FireServer(on)
		-- souffle des réacteurs, accroché au personnage
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if on and root then
			if not (thrustSound and thrustSound.Parent == root) then
				thrustSound = Audio.loop("Jetpack", root)
			end
			if thrustSound then
				thrustSound:Play()
			end
		elseif thrustSound then
			thrustSound:Stop()
		end
	end
end

-- Calcul d'une image : renvoie la nouvelle quantité de carburant et s'il faut pousser.
-- (fonction pure, testée sans Roblox)
function Jetpack.step(state: { fuel: number, held: boolean, airborne: boolean, altitude: number, allowed: boolean, ceiling: number? }, dt: number): (number, boolean)
	local config = Gear.Jetpack
	local thrust = state.allowed and state.held and state.airborne and state.fuel > 0 and state.altitude < (state.ceiling or config.maxHeight)
	local nextFuel = state.fuel
	if thrust then
		nextFuel = math.max(0, nextFuel - dt)
	elseif not state.airborne then
		nextFuel = math.min(config.fuel, nextFuel + dt * config.fuel / config.recharge)
	end
	return nextFuel, thrust
end

local function update(dt: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local owned = player:GetAttribute("Jetpack") == true
	if not owned or not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
		setThrust(false)
		fuel = Gear.Jetpack.fuel
		gauge.Visible = false
		return
	end
	local nextFuel, thrust = Jetpack.step({
		fuel = fuel,
		held = jumpHeld(),
		airborne = humanoid.FloorMaterial == Enum.Material.Air,
		altitude = root.Position.Y,
		allowed = not carrying(),
		ceiling = (function(): number?
			local ceiling = player:GetAttribute("JetpackCeiling")
			return if typeof(ceiling) == "number" then ceiling else nil
		end)(),
	}, dt)
	fuel = nextFuel
	if thrust then
		local velocity = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(velocity.X, math.max(velocity.Y, Gear.Jetpack.climbSpeed), velocity.Z)
	end
	setThrust(thrust)
	local ratio = fuel / Gear.Jetpack.fuel
	gauge.Visible = ratio < 0.999 or thrust
	gaugeFill.Size = UDim2.fromScale(ratio, 1)
	gaugeFill.BackgroundColor3 = if ratio < 0.25 then Theme.Danger else Theme.Accent
end
Jetpack.update = update

function Jetpack.init(parent: Instance?)
	local gui = parent or player:WaitForChild("PlayerGui")
	local screen = new("ScreenGui", { Name = "JetpackGauge", ResetOnSpawn = false, Parent = gui })
	gauge = new("Frame", {
		Name = "Gauge",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -72),
		Size = UDim2.fromOffset(180, 14),
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.2,
		Visible = false,
		Parent = screen,
	}, { Widgets.corner(7), Widgets.stroke(Theme.Accent, 1, 0.5) })
	gaugeFill = new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		Parent = gauge,
	}, { Widgets.corner(7) })
	Widgets.label({
		Text = "🚀",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0, -4, 0.5, 0),
		Size = UDim2.fromOffset(20, 20),
		MaxTextSize = 18,
		Parent = gauge,
	})
	UserInputService.JumpRequest:Connect(function()
		lastJumpRequest = os.clock()
	end)
	RunService.Heartbeat:Connect(update)
end

return Jetpack
