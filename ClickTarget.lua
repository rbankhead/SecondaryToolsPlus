-- Shift/Ctrl/Alt + left-click targeting on unit frames. Blizzard drops modified "target" clicks that have no
-- Click Casting binding, so those clicks go through the "click" action to a hidden button that targets instead.

local Addon = SecondaryToolsPlus

Addon.ClickTargetDefaults = {
	shift = true,
	ctrl = true,
	alt = true,
}

local MODIFIERS = { "shift", "ctrl", "alt" }
local ROOTS = { "PlayerFrame", "PetFrame", "TargetFrame", "FocusFrame", "BossTargetFrameContainer", "PartyFrame",
	"CompactRaidFrameContainer", "CompactArenaFrame" }

local db -- SecondaryToolsPlusDB.clickTarget, set by Addon.InitClickTarget
local frames = {} -- every unit button seen
local proxies = {}

local function IsUnitButton(frame)
	return not frame:IsForbidden() and frame.GetAttribute ~= nil and frame:GetAttribute("*type1") == "target"
end

local function GetProxy(frame)
	local proxy = proxies[frame]
	if not proxy then
		proxy = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
		proxy:EnableMouse(false)
		proxy:SetAttribute("*type1", "target")
		proxy:SetAttribute("useparent-unit", true)
		-- Click() sends only the release; without this the ActionButtonUseKeyDown CVar would ignore it
		proxy:SetAttribute("useOnKeyDown", false)
		proxies[frame] = proxy
	end
	return proxy
end

local function Apply(frame)
	for _, mod in ipairs(MODIFIERS) do
		local typeKey, clickKey = mod .. "-type1", mod .. "-clickbutton1"
		local current = frame:GetAttribute(typeKey)
		if db[mod] and current == nil then
			frame:SetAttribute(clickKey, GetProxy(frame))
			frame:SetAttribute(typeKey, "click")
		elseif not db[mod] and current == "click" and proxies[frame] and frame:GetAttribute(clickKey) == proxies[frame] then
			frame:SetAttribute(typeKey, nil)
			frame:SetAttribute(clickKey, nil)
		end
	end
end

local function ApplyAll()
	if not db or InCombatLockdown() then
		return
	end
	for frame in pairs(frames) do
		Apply(frame)
	end
end

local function Collect(frame, depth)
	if frame:IsForbidden() then
		return
	end
	if IsUnitButton(frame) then
		frames[frame] = true
	end
	if depth < 4 then
		for _, child in ipairs({ frame:GetChildren() }) do
			Collect(child, depth + 1)
		end
	end
end

local function Scan()
	for _, name in ipairs(ROOTS) do
		local root = _G[name]
		if root then
			Collect(root, 0)
		end
	end
	ApplyAll()
end

-- Catches unit frames set up later: party/raid/arena members and this addon's raid-style frames
hooksecurefunc("SecureUnitButton_OnLoad", function(frame)
	if IsUnitButton(frame) then
		frames[frame] = true
		if db and not InCombatLockdown() then
			Apply(frame)
		end
	end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_ENABLED" then
		ApplyAll()
	else
		Scan()
	end
end)

Addon.ClickTarget = { ApplyAll = ApplyAll }

function Addon.InitClickTarget(ns)
	db = ns
	ApplyAll()
end
