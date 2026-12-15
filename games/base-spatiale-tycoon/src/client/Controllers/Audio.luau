--[[
	Audio — bruitages, ambiance et musiques (catalogue : shared/Sounds.luau).

	  Audio.play(name, { at = position })  joue un bruitage (dans le monde si `at` est donné).
	  Audio.loop(name, parent)             prépare un son en boucle (jet pack...), à lancer soi-même.
	  Audio.setMusicOverride(track)        impose une musique (cinématiques), nil pour revenir au jeu.

	Musiques : "Game" en temps normal, "Arena" pendant un événement de l'Arène, "Christmas" pendant
	la cinématique de saison. Une musique pas encore renseignée laisse jouer celle du jeu.
	Les réglages « Musique » et « Effets sonores » coupent ce qui les concerne.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Sounds = require(Shared.Sounds)

local State = require(script.Parent.State)
local Widgets = require(script.Parent.Parent.UI.Widgets)

local player = Players.LocalPlayer
local rng = Random.new()

local Audio = {}

Audio.FadeTime = 1.2
Audio.MaxDistance = 220 -- au-delà, un son dans le monde ne s'entend plus

local musicSounds: { [string]: Sound } = {}
local override: string? = nil
local ambience: Sound? = nil
local anchors: Folder? = nil

local function sfxOn(): boolean
	return State.setting("sfx")
end

local function anchorFolder(): Folder
	if anchors and anchors.Parent then
		return anchors
	end
	local folder = Instance.new("Folder")
	folder.Name = "SoundAnchors"
	folder.Parent = Workspace
	anchors = folder
	return folder
end

-- Crée le son (sans le lancer). nil si l'emplacement est vide.
function Audio.create(name: string, parent: Instance?, volumeScale: number?): Sound?
	local entry: Sounds.Entry? = (Sounds.Effects :: any)[name]
	if not entry or entry.id == "" then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = entry.id
	sound.Volume = entry.volume * (volumeScale or 1)
	sound.Looped = entry.loop == true
	local vary = entry.vary or 0
	sound.PlaybackSpeed = if vary > 0 then 1 + rng:NextNumber(-vary, vary) else 1
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 12
	sound.RollOffMaxDistance = Audio.MaxDistance
	sound.Parent = parent or SoundService
	return sound
end

-- Joue un bruitage. opts.at : position dans le monde ; opts.volume : multiplicateur.
function Audio.play(name: string, opts: { at: Vector3?, volume: number? }?): Sound?
	if not sfxOn() then
		return nil
	end
	local entry: Sounds.Entry? = (Sounds.Effects :: any)[name]
	if not entry or entry.id == "" then
		return nil
	end
	local at = opts and opts.at
	local parent: Instance = SoundService
	local anchor: Part? = nil
	if at and entry.spatial then
		local camera = Workspace.CurrentCamera
		if camera and (camera.CFrame.Position - at).Magnitude > Audio.MaxDistance then
			return nil -- trop loin pour être entendu
		end
		anchor = Instance.new("Part")
		local a = anchor :: Part
		a.Name = name
		a.Anchored = true
		a.CanCollide = false
		a.CanQuery = false
		a.CanTouch = false
		a.Transparency = 1
		a.Size = Vector3.new(0.2, 0.2, 0.2)
		a.CFrame = CFrame.new(at)
		a.Parent = anchorFolder()
		parent = a
	end
	local sound = Audio.create(name, parent, opts and opts.volume)
	if not sound then
		if anchor then
			anchor:Destroy()
		end
		return nil
	end
	sound:Play()
	Debris:AddItem(anchor or sound, 8)
	return sound
end

-- Son en boucle accroché à parent (le jet pack par exemple). À lancer et arrêter soi-même.
function Audio.loop(name: string, parent: Instance): Sound?
	local sound = Audio.create(name, parent)
	if sound then
		sound.Looped = true
	end
	return sound
end

-------------------------------------------------------------------------------------------------
-- Musiques

-- Musique voulue : cinématique imposée, sinon l'Arène pendant un événement, sinon le jeu.
-- Une piste vide laisse la place à celle du jeu.
function Audio.wantedTrack(arenaPhase: string?): string?
	local track = override or (if arenaPhase == "running" then "Arena" else "Game")
	local entry = (Sounds.Music :: any)[track]
	if not entry or entry.id == "" then
		track = "Game"
	end
	return if Sounds.Music.Game.id ~= "" or track ~= "Game" then track else nil
end

local function arenaPhase(): string?
	local arena = State.arena()
	local phase = arena and arena:GetAttribute("EventPhase")
	return if typeof(phase) == "string" then phase else nil
end

local function fade(sound: Sound, volume: number)
	TweenService:Create(sound, TweenInfo.new(Audio.FadeTime), { Volume = volume }):Play()
end

function Audio.refreshMusic()
	local target = if State.setting("music") then Audio.wantedTrack(arenaPhase()) else nil
	for name, entry in Sounds.Music do
		local sound = musicSounds[name]
		if name == target and entry.id ~= "" then
			if not sound then
				local s = Instance.new("Sound")
				s.Name = "Music" .. name
				s.SoundId = entry.id
				s.Looped = true
				s.Volume = 0
				s.Parent = SoundService
				musicSounds[name] = s
				sound = s
			end
			local s = sound :: Sound
			if not s.IsPlaying then
				s:Play()
			end
			fade(s, entry.volume)
		elseif sound and sound.IsPlaying then
			fade(sound, 0)
			local s = sound
			task.delay(Audio.FadeTime + 0.1, function()
				if s.Volume < 0.01 then
					s:Pause()
				end
			end)
		end
	end
end

function Audio.setMusicOverride(track: string?)
	override = track
	Audio.refreshMusic()
end

local function refreshAmbience()
	local entry = Sounds.Effects.Ambience
	if entry.id == "" then
		return
	end
	if not ambience then
		ambience = Audio.create("Ambience")
	end
	local sound = ambience :: Sound
	if sfxOn() and not sound.IsPlaying then
		sound:Play()
	elseif not sfxOn() then
		sound:Stop()
	end
end

-------------------------------------------------------------------------------------------------
-- Alarme des bases pillées : sonne au coffre tant que le pilleur porte le butin
-- (attributs "Alarm" et "AlarmAt" du modèle de la base). Les membres de la base l'entendent partout.

type AlarmSounds = { world: Sound?, team: Sound?, anchor: Part? }
local alarms: { [Instance]: AlarmSounds } = {}

local function stopAlarm(model: Instance)
	local current = alarms[model]
	if not current then
		return
	end
	alarms[model] = nil
	for _, sound in { current.world, current.team } do
		if sound then
			sound:Stop()
			sound:Destroy()
		end
	end
	if current.anchor then
		current.anchor:Destroy()
	end
end

function Audio.updateAlarm(model: Instance)
	local at = model:GetAttribute("AlarmAt")
	local on = model:GetAttribute("Alarm") == true and sfxOn() and typeof(at) == "Vector3"
	if not on then
		stopAlarm(model)
		return
	end
	if alarms[model] then
		return
	end
	local current: AlarmSounds = {}
	local anchor = Instance.new("Part")
	anchor.Name = "Alarm"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(at :: Vector3)
	anchor.Parent = anchorFolder()
	current.anchor = anchor
	current.world = Audio.loop("Alarm", anchor)
	local plotId = model:GetAttribute("PlotId")
	if plotId ~= nil and player:GetAttribute("PlotId") == plotId then
		current.team = Audio.loop("Alarm", SoundService)
		if current.team then
			current.team.Volume *= 0.5
		end
	end
	for _, sound in { current.world, current.team } do
		if sound then
			sound:Play()
		end
	end
	alarms[model] = current
end

function Audio.alarmPlaying(model: Instance): boolean
	return alarms[model] ~= nil
end

local function watchPlot(model: Instance)
	model:GetAttributeChangedSignal("Alarm"):Connect(function()
		Audio.updateAlarm(model)
	end)
	Audio.updateAlarm(model)
end

-------------------------------------------------------------------------------------------------
-- Le joueur : touché, éliminé

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		return
	end
	local last = humanoid.Health
	humanoid.HealthChanged:Connect(function(health)
		if health < last - 1 and health > 0 then
			Audio.play("Hurt")
		end
		last = health
	end)
	humanoid.Died:Connect(function()
		Audio.play("Eliminated")
	end)
end

function Audio.init()
	Widgets.clickHook = function()
		Audio.play("Click")
	end
	State.Changed:Connect(function(name)
		if name == "Setting_music" then
			Audio.refreshMusic()
		elseif name == "Setting_sfx" then
			refreshAmbience()
			for model in alarms do
				Audio.updateAlarm(model)
			end
			local plots = Workspace:FindFirstChild("Plots")
			if plots then
				for _, model in plots:GetChildren() do
					Audio.updateAlarm(model)
				end
			end
		end
	end)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
	refreshAmbience()
	Audio.refreshMusic()
	task.spawn(function()
		local plots = Workspace:WaitForChild("Plots", 30)
		if not plots then
			return
		end
		for _, model in plots:GetChildren() do
			watchPlot(model)
		end
		plots.ChildAdded:Connect(watchPlot)
	end)
	-- passage à la musique de l'Arène au début et à la fin des événements
	task.spawn(function()
		local last = arenaPhase()
		while true do
			task.wait(1)
			local phase = arenaPhase()
			if phase ~= last then
				last = phase
				Audio.refreshMusic()
			end
		end
	end)
end

return Audio
