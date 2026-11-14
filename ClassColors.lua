-- ClassColors (originally the standalone ClassColoredForeverFrames addon):
-- the player/target health bars are nested four levels deep, not direct
-- children:
--   PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer.HealthBar
--   TargetFrame.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar
-- Both set lockColor = true at OnLoad, so nothing else in the default UI
-- recolors them - a one-time SetStatusBarColor per relevant event is
-- enough, no need to fight a competing update.
--
-- Their bar texture is a styled portrait-frame atlas with its own baked-in
-- gradient, not a neutral white bar, so SetStatusBarColor multiplies against
-- that instead of replacing it (a near-white class color like Priest's looks
-- like a no-op; anything else comes out muddy). Swapping to a different
-- texture file fixes the color but loses the mask/shape Blizzard tuned for
-- this exact atlas (the bar renders as a flat rectangle instead of the
-- curved portrait style). Desaturating the existing texture instead strips
-- its baked-in hue while keeping the real shape/shading, so the tint reads
-- as the correct color without changing the bar's look.
--
local Addon = SecondaryToolsPlus

local db -- SecondaryToolsPlusDB.classColors, set by Addon.InitClassColors

Addon.ClassColorsDefaults = {
	enabled = true,
	brightness = 40, -- percent strength of the glow layer
}

-- A tint can only darken the bar art, so a second copy of the art in ADD
-- blend, tinted the same color, brightens it. Reuses Blizzard's bar mask to keep the shape.
local glows = {} -- [healthBar] = Texture

local function GetGlow(healthBar)
	local glow = glows[healthBar]
	if glow then
		return glow
	end

	local barTexture = healthBar:GetStatusBarTexture()
	local mask = healthBar:GetParent() and healthBar:GetParent().HealthBarMask
	if not barTexture then
		return
	end

	glow = healthBar:CreateTexture(nil, "ARTWORK", nil, 7)
	glow:SetAllPoints(barTexture)
	glow:SetBlendMode("ADD")
	if mask then
		glow:AddMaskTexture(mask)
	end
	glows[healthBar] = glow
	return glow
end

local function ApplyGlow(healthBar, r, g, b)
	local glow = GetGlow(healthBar)
	if not glow then
		return
	end

	local barTexture = healthBar:GetStatusBarTexture()
	local atlas = barTexture:GetAtlas()
	if atlas then
		glow:SetAtlas(atlas)
	else
		glow:SetTexture(barTexture:GetTexture())
	end
	glow:SetDesaturated(true)
	glow:SetVertexColor(r, g, b, (db and db.brightness or 0) / 100)
	glow:Show()
end

local function GetPlayerHealthBar()
	local content = PlayerFrame and PlayerFrame.PlayerFrameContent
	local main = content and content.PlayerFrameContentMain
	return main and main.HealthBarsContainer and main.HealthBarsContainer.HealthBar
end

local function GetTargetHealthBar()
	local content = TargetFrame and TargetFrame.TargetFrameContent
	local main = content and content.TargetFrameContentMain
	return main and main.HealthBarsContainer and main.HealthBarsContainer.HealthBar
end

local function ApplyUnitColor(healthBar, unit)
	if not healthBar or not UnitExists(unit) then
		return
	end

	local barTexture = healthBar:GetStatusBarTexture()
	if barTexture then
		barTexture:SetDesaturated(true)
	end

	if UnitIsPlayer(unit) then
		local _, classFilename = UnitClass(unit)
		-- Class is secret in restricted content; fall through to the reaction color.
		local color = not issecretvalue(classFilename) and classFilename and RAID_CLASS_COLORS[classFilename]
		if color then
			healthBar:SetStatusBarColor(color.r, color.g, color.b)
			ApplyGlow(healthBar, color.r, color.g, color.b)
			return
		end
	end

	local r, g, b = UnitSelectionColor(unit)
	healthBar:SetStatusBarColor(r, g, b)
	ApplyGlow(healthBar, r, g, b)
end

-- The default UI never tints these bars, so its look is undesaturated with a white tint.
local function ResetColor(healthBar)
	if not healthBar then
		return
	end

	local barTexture = healthBar:GetStatusBarTexture()
	if barTexture then
		barTexture:SetDesaturated(false)
	end
	healthBar:SetStatusBarColor(1, 1, 1)
	if glows[healthBar] then
		glows[healthBar]:Hide()
	end
end

local function ApplyEnabled()
	if db and db.enabled then
		ApplyUnitColor(GetPlayerHealthBar(), "player")
		ApplyUnitColor(GetTargetHealthBar(), "target")
	else
		ResetColor(GetPlayerHealthBar())
		ResetColor(GetTargetHealthBar())
	end
end

Addon.ClassColors = {
	ApplyEnabled = ApplyEnabled,
}

function Addon.InitClassColors(ns)
	db = ns
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:SetScript("OnEvent", function(_, event)
	if not db or not db.enabled then
		return
	end

	if event == "PLAYER_ENTERING_WORLD" then
		ApplyUnitColor(GetPlayerHealthBar(), "player")
	elseif event == "PLAYER_TARGET_CHANGED" then
		ApplyUnitColor(GetTargetHealthBar(), "target")
	end
end)
