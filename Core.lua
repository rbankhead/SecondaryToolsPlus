-- SecondaryToolsPlus: one addon for several UI features, each in its own file
-- (ClassColors.lua, HiddenBars.lua, ChatDamageMeter.lua, Tooltip.lua, RaidFrames.lua).
-- This file hands each feature its namespaced sub-table of SecondaryToolsPlusDB once,
-- via the Addon.InitX(ns) function each feature file exposes.

local ADDON_NAME = "SecondaryToolsPlus"

SecondaryToolsPlus = {}
local Addon = SecondaryToolsPlus
Addon.name = ADDON_NAME

local function ApplyDefaults(target, defaults)
	for key, value in pairs(defaults) do
		if target[key] == nil then
			target[key] = value
		end
	end
end

local function EnsureNamespace(root, key, defaults)
	root[key] = root[key] or {}
	ApplyDefaults(root[key], defaults)
	return root[key]
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, _, arg1)
	if arg1 ~= ADDON_NAME then
		return
	end

	SecondaryToolsPlusDB = SecondaryToolsPlusDB or {}
	SecondaryToolsPlusCharDB = SecondaryToolsPlusCharDB or {}
	Addon.db = SecondaryToolsPlusDB
	Addon.charDb = SecondaryToolsPlusCharDB

	local classColorsNs = EnsureNamespace(Addon.db, "classColors", Addon.ClassColorsDefaults)
	local hiddenBarsNs = EnsureNamespace(Addon.db, "hiddenBars", Addon.HiddenBarsDefaults)
	local chatDamageMeterNs = EnsureNamespace(Addon.db, "chatDamageMeter", Addon.ChatDamageMeterDefaults)
	local tooltipNs = EnsureNamespace(Addon.db, "tooltip", Addon.TooltipDefaults)
	local raidFramesNs = EnsureNamespace(Addon.db, "raidFrames", Addon.RaidFramesDefaults)
	local automationNs = EnsureNamespace(Addon.db, "automation", Addon.AutomationDefaults)
	local clickTargetNs = EnsureNamespace(Addon.db, "clickTarget", Addon.ClickTargetDefaults)
	-- Settings left behind by removed features
	Addon.db.buffSpinner, Addon.db.portraits, Addon.db.swingTimerLearned, Addon.charDb.swingTimer = nil, nil, nil, nil

	if Addon.InitClassColors then
		Addon.InitClassColors(classColorsNs)
	end
	if Addon.InitHiddenBars then
		Addon.InitHiddenBars(hiddenBarsNs)
	end
	if Addon.InitChatDamageMeter then
		Addon.InitChatDamageMeter(chatDamageMeterNs)
	end
	if Addon.InitTooltip then
		Addon.InitTooltip(tooltipNs)
	end
	if Addon.InitRaidFrames then
		Addon.InitRaidFrames(raidFramesNs)
	end
	if Addon.InitAutomation then
		Addon.InitAutomation(automationNs)
	end
	if Addon.InitClickTarget then
		Addon.InitClickTarget(clickTargetNs)
	end

	if Addon.Options then
		Addon.Options:Init()
	end
end)
