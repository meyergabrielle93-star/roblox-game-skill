--[[
	Base Spatiale Tycoon — point d'entrée du client.
]]

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Controllers = script.Parent:WaitForChild("Controllers")
local State = require(Controllers.State)
local Hud = require(Controllers.Hud)
local Panels = require(Controllers.Panels)
local Effects = require(Controllers.Effects)
local Notifications = require(Controllers.Notifications)
local Pads = require(Controllers.Pads)
local Guide = require(Controllers.Guide)
local ChatTags = require(Controllers.ChatTags)
local Weapons = require(Controllers.Weapons)
local SkyController = require(Controllers.SkyController)
local ReportPanel = require(Controllers.ReportPanel)
local Jetpack = require(Controllers.Jetpack)
local RewardsPanel = require(Controllers.RewardsPanel)
local EventBanner = require(Controllers.EventBanner)
local SeasonPanel = require(Controllers.SeasonPanel)
local SeasonIntro = require(Controllers.SeasonIntro)
local TutorialController = require(Controllers.TutorialController)

State.init()
Hud.init()
Panels.init()
ReportPanel.init()
RewardsPanel.init()
EventBanner.init()
SeasonPanel.init()
Effects.init()
Notifications.init()
Pads.init()
Guide.init()
ChatTags.init()
Weapons.init()
SkyController.init()
Jetpack.init()
SeasonIntro.init()
TutorialController.init()
