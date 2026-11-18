-- Raid-style player, target and target-of-target frames, ported from Raid Style Frames v1.6.0.
-- Changed from the original: keeps Blizzard's raid bar textures (it swapped in flat white), settings live in STP.
--
-- Raid Style Frames: MIT License, Copyright (c) 2026 rafabertholdo
-- Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
-- documentation files (the "Software"), to deal in the Software without restriction, including without limitation
-- the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and
-- to permit persons to whom the Software is furnished to do so, subject to the following conditions:
-- The above copyright notice and this permission notice shall be included in all copies or substantial portions of
-- the Software.
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO
-- THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
-- CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS
-- IN THE SOFTWARE.

local Addon = SecondaryToolsPlus

local db -- SecondaryToolsPlusDB.raidFrames, set by Addon.InitRaidFrames

Addon.RaidFramesDefaults = {
	enabled = false,
	buffs = true,
	buffsPos = "inside",
	debuffs = true,
	debuffsPos = "below",
	level = true,
	buffsSize = 11,
	debuffsSize = 11,
	widthPct = 100,
	heightPct = 100,
	alignRow = false,
	alignGap = 8,
	totScale = 100,
	perRow = 6,
	maxRows = 2,
	spinner = true,
	countdown = 0, -- seconds; time-left numbers show below this, 0 = off
	sort = "default", -- "default" | "soonest" | "latest"
	castBarPos = "below", -- "below" | "above"
}

Addon.RaidFrames = { Refresh = function() end }

-- buffsSize/debuffsSize are the player's; not in the defaults, so they start from the player's size
local TARGET_SIZE_KEYS = { buffs = "targetBuffsSize", debuffs = "targetDebuffsSize" }

-- Our frames run Blizzard's code tainted, and tainted code can't compare Forever's secret values.
local hasSecrets = select(4, GetBuildInfo()) >= 16000

local function Build()
	-- Blizzard's health color tests secrets (UnitIsUnit, UnitClass), so it always throws on our frames.
	-- Same rules as CompactUnitFrame_UpdateHealthColor, minus threat coloring, with no secret ever tested.
	local function safeColor(f)
		if not hasSecrets then return CompactUnitFrame_UpdateHealthColor(f) end
		local unit, opts = f.unit, f.optionTable
		local r, g, b
		if not UnitIsConnected(unit) or (UnitIsDead(unit) and not UnitIsPlayer(unit)) then
			r, g, b = 0.5, 0.5, 0.5
		else
			local _, class = UnitClass(unit)
			local classColor
			if canaccessvalue(class) then
				classColor = RAID_CLASS_COLORS[class]
			else
				-- Takes the secret class; the color comes back with secret fields, which the bar accepts
				classColor = C_ClassColor.GetClassColor(class)
				if issecretvalue(classColor) then classColor = nil end
			end
			if classColor and (opts.allowClassColorsForNPCs or UnitIsPlayer(unit)) and CompactUnitFrame_GetOptionUseClassColors(f) then
				r, g, b = classColor:GetRGB()
			elseif CompactUnitFrame_IsTapDenied(f) then
				r, g, b = 0.9, 0.9, 0.9
			elseif opts.colorHealthBySelection then
				r, g, b = UnitSelectionColor(unit)
			elseif UnitIsFriend("player", unit) then
				r, g, b = CompactUnitFrame_GetOptionCustomHealthBarColors(f):GetRGB()
			else
				r, g, b = 1, 0, 0
			end
		end
		f.healthBar:SetStatusBarColor(r, g, b)
		if opts.colorHealthWithExtendedColors then
			f.selectionHighlight:SetVertexColor(r, g, b)
		else
			f.selectionHighlight:SetVertexColor(1, 1, 1)
		end
		if f.background then
			f.background:SetVertexColor(CompactUnitFrame_GetOptionCustomHealthBarColorBG(f):GetRGB())
		end
	end
	-- Runs one independent step of a refresh: a throw is reported (error frame, BugSack) but can't skip the steps after it
	local isolated = securecallfunction or function(fn, ...)
		local ok, err = pcall(fn, ...)
		if not ok then geterrorhandler()(err) end
	end
	-- CompactUnitFrame_UpdateHealth with our color in place of Blizzard's
	local function safeHealth(f)
		if not hasSecrets then return CompactUnitFrame_UpdateHealth(f) end
		local health = UnitHealth(f.displayedUnit)
		if f.optionTable.smoothHealthUpdates then
			if f.newUnit then
				f.healthBar:ResetSmoothedValue(health)
				f.newUnit = false
			else
				f.healthBar:SetSmoothedValue(health)
			end
		else
			f.healthBar:SetValue(health)
		end
		-- Its checks (e.g. UnitIsUnit with "target") can be secret in battlegrounds; a throw mustn't stop the redraw
		pcall(CompactUnitFrame_UpdateName, f)
		safeColor(f)
	end
	-- CompactUnitFrame_UpdateAll with our health update; temp max health loss is skipped, it clamps secret health
	local AFTER_HEALTH = { "UpdateMaxPower", "UpdatePower", "UpdatePowerColor", "UpdateAggroHighlight", "UpdateAggroFlash",
		"UpdateHealthBorder", "UpdateInRange", "UpdateDistance", "UpdateStatusText", "UpdateHealPrediction", "UpdateRoleIcon",
		"UpdateReadyCheck", "UpdateCenterStatusIcon", "UpdatePlayerLevelDiff", "UpdateWidgetSet", "UpdateLevel" }
	local function safeUpdateAll(f)
		if not hasSecrets then return CompactUnitFrame_UpdateAll(f) end
		CompactUnitFrame_UpdateInVehicle(f)
		CompactUnitFrame_UpdateVisible(f)
		if not UnitExists(f.displayedUnit) then return end
		pcall(CompactUnitFrame_UpdateMaxHealth, f)
		safeHealth(f)
		for _, name in ipairs(AFTER_HEALTH) do
			local fn = _G["CompactUnitFrame_" .. name]
			if fn then pcall(fn, f) end
		end
	end
	local update -- defined below; Blizzard's event handler falls back to it

	local hidden = CreateFrame("Frame")
	hidden:Hide()

	-- The raid-group template adds itself to parent.memberUnitFrames, so give it our own parent
	local holder = CreateFrame("Frame", nil, UIParent)
	holder:SetAllPoints()

	-- Positions live in the account-wide settings, not the per-character layout cache, so every character shares them
	local function savePos(f)
		local point, _, relPoint, x, y = f:GetPoint(1)
		db.positions = db.positions or {}
		db.positions[f:GetName()] = { point, relPoint, x, y }
		f:SetUserPlaced(false)
	end

	local function create(name, x, y, template)
		local f = CreateFrame("Button", name, holder, template)
		f.groupType = CompactRaidGroupTypeEnum.Party -- size/border/aura layout come from Edit Mode's Party Frames settings
		f:SetPoint("CENTER", UIParent, "CENTER", x, y) -- default spot; ignored once user-placed
		f:SetMovable(true)
		f:SetClampedToScreen(true)
		f:RegisterForDrag("LeftButton")
		-- In a row, dragging any of the three moves the player frame, which the others hang off
		local function mover(self)
			return db.alignRow and Addon.RaidFrames.player or self
		end
		f:SetScript("OnDragStart", function(self)
			if (IsShiftKeyDown() or EditModeManagerFrame:IsEditModeActive()) and not InCombatLockdown() then mover(self):StartMoving() end
		end)
		f:SetScript("OnDragStop", function(self)
			local m = mover(self)
			m:StopMovingOrSizing()
			savePos(m)
		end)

		f.editHighlight = f:CreateTexture(nil, "OVERLAY")
		f.editHighlight:SetAllPoints()
		f.editHighlight:SetColorTexture(0.2, 0.6, 1, 0.35)
		f.editHighlight:Hide()

		-- Sets attributes on this secure frame, blocked in combat; PLAYER_REGEN_ENABLED catches up.
		local updatePrivateAuras = f.UpdatePrivateAuras
		f.UpdatePrivateAuras = function(...)
			if not InCombatLockdown() then return updatePrivateAuras(...) end
		end

		if hasSecrets then
			-- Stored as f.OnEvent: CompactUnitFrame_SetUnit re-applies that, replacing a plain SetScript
			local onEvent = f:GetScript("OnEvent") or CompactUnitFrame_OnEvent
			f.OnEvent = function(self, ...)
				if not pcall(onEvent, self, ...) then update(self) end
			end
			f:SetScript("OnEvent", f.OnEvent)
			-- Replaces CompactUnitFrame_OnUpdate, so it stays registered every frame instead of only when dirty
			f.OnUpdate = function(self, elapsed)
				-- Health and power events stop reaching these frames in battlegrounds, so the bars are set every frame
				local unit = self.displayedUnit
				if unit and UnitExists(unit) then
					self.healthBar:SetMinMaxValues(0, UnitHealthMax(unit))
					self.healthBar:SetValue(UnitHealth(unit))
					if self.powerBar then
						self.powerBar:SetMinMaxValues(0, UnitPowerMax(unit))
						self.powerBar:SetValue(UnitPower(unit))
					end
				end
				if self.healthDirty then
					self.healthDirty = false
					safeHealth(self)
				end
				pcall(CompactUnitFrame_OnUpdate, self, elapsed)
			end
			CompactUnitFrame_CheckNeedsUpdate(f)
		end
		return f
	end

	local player = create("STPRaidPlayerFrame", -250, -150, "CompactRaidGroupUnitFrameTemplate")
	local target = create("STPRaidTargetFrame", 250, -150, "CompactRaidGroupUnitFrameTemplate")
	-- No auras on target of target: the game sends no aura events for "targettarget"
	local tot = create("STPRaidTargetTargetFrame", 420, -150, "CompactUnitFrameTemplate")
	-- Focus mirrors target of target: same size and scale, on the player's left
	local focus = create("STPRaidFocusFrame", -420, -150, "CompactUnitFrameTemplate")
	local watched = { [target] = "target", [tot] = "targettarget", [focus] = "focus" }
	Addon.RaidFrames.player = player

	-- Incoming heals and absorbs. Blizzard's version does math on secret health, so these are our own bars chained
	-- off the end of the health fill (like Grid2's): StatusBars take secret values, and the game's heal prediction
	-- calculator clamps them, so nothing here compares secrets.
	local predictCalc = CreateUnitHealPredictionCalculator()
	predictCalc:SetIncomingHealClampMode(0) -- missing health, plus the game's small overflow
	predictCalc:SetDamageAbsorbClampMode(0) -- missing health after incoming heals; "clamped" means the glow
	local predicted = {}

	local function addPrediction(f)
		local hb = f.healthBar
		local clip = CreateFrame("Frame", nil, f)
		clip:SetAllPoints(hb)
		clip:SetClipsChildren(true) -- anything past the bar's end is cut off
		clip:SetFrameLevel(f:GetFrameLevel() + 1)
		-- Name and health text above the new bars
		local textLayer = CreateFrame("Frame", nil, f)
		textLayer:SetAllPoints(f)
		textLayer:SetFrameLevel(f:GetFrameLevel() + 3)
		f.name:SetParent(textLayer)
		f.statusText:SetParent(textLayer)

		local function chainedBar(anchor, r, g, b, a)
			local bar = CreateFrame("StatusBar", nil, clip)
			bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
			bar:SetStatusBarColor(r, g, b, a)
			bar:SetPoint("TOPLEFT", anchor, "TOPRIGHT")
			bar:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT")
			bar:SetMinMaxValues(0, 1)
			bar:SetValue(0)
			return bar
		end
		local mine = chainedBar(hb:GetStatusBarTexture(), CUF_MY_HEAL_PREDICTION_COLOR:GetRGBA())
		local others = chainedBar(mine:GetStatusBarTexture(), CUF_OTHER_HEAL_PREDICTION_COLOR:GetRGBA())
		local absorb = chainedBar(others:GetStatusBarTexture(), 1, 1, 1, 0.55)
		local glow = clip:CreateTexture(nil, "OVERLAY")
		glow:SetAtlas("RaidFrame-Shield-Overshield")
		glow:SetBlendMode("ADD")
		glow:SetPoint("TOPLEFT", hb, "TOPRIGHT", -7, 0)
		glow:SetPoint("BOTTOMLEFT", hb, "BOTTOMRIGHT", -7, 0)
		glow:SetWidth(16)
		glow:SetAlpha(0)
		predicted[f] = { mine = mine, others = others, absorb = absorb, glow = glow }
	end

	-- Blizzard's shield look, copied from the frame's own (hidden) absorb textures: the fill, then its tiled stripes.
	-- Blizzard only fills those in during frame setup, so this runs from our setup function, once it finds them.
	local function applyShieldLook(f)
		local p = predicted[f]
		if not p or p.shieldDone then return end
		local ta, to = f.totalAbsorb, f.totalAbsorbOverlay
		local atlas, tex = ta and ta:GetAtlas(), ta and ta:GetTexture()
		if not (atlas or tex) then return end
		p.shieldDone = true
		local fill = p.absorb:GetStatusBarTexture()
		if atlas then fill:SetAtlas(atlas) else fill:SetTexture(tex) end
		p.absorb:SetStatusBarColor(1, 1, 1, 1)
		-- The stripes are an atlas (one piece of a larger sheet), so tile the atlas, not its file
		local stripesAtlas = to and to:GetAtlas()
		if stripesAtlas then
			local overlay = p.absorb:CreateTexture(nil, "ARTWORK", nil, 1)
			overlay:SetAllPoints(fill)
			overlay:SetAtlas(stripesAtlas)
			overlay:SetHorizTile(true)
			overlay:SetVertTile(true)
		end
	end

	local function updatePrediction(f)
		local p = predicted[f]
		if not p then return end
		local unit = f.displayedUnit or f.unit
		local bars = { p.mine, p.others, p.absorb }
		if not unit or not UnitExists(unit) then
			for _, bar in ipairs(bars) do bar:SetValue(0) end
			p.glow:SetAlpha(0)
			return
		end
		local ok = pcall(function()
			local width, maxHealth = f.healthBar:GetWidth(), UnitHealthMax(unit)
			UnitGetDetailedHealPrediction(unit, "player", predictCalc)
			local _, fromMe, fromOthers = predictCalc:GetIncomingHeals()
			local absorbs, overAbsorb = predictCalc:GetDamageAbsorbs()
			for _, bar in ipairs(bars) do
				bar:SetWidth(width) -- same scale as the health bar
				bar:SetMinMaxValues(0, maxHealth)
			end
			p.mine:SetValue(fromMe)
			p.others:SetValue(fromOthers)
			p.absorb:SetValue(absorbs)
			p.glow:SetAlphaFromBoolean(overAbsorb)
		end)
		if not ok then
			for _, bar in ipairs(bars) do bar:SetValue(0) end
			p.glow:SetAlpha(0)
		end
	end

	for _, f in ipairs({ player, target, tot, focus }) do addPrediction(f) end

	local predictEvents = CreateFrame("Frame")
	for _, event in ipairs({ "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEALTH", "UNIT_MAXHEALTH" }) do
		predictEvents:RegisterEvent(event)
	end
	predictEvents:RegisterEvent("PLAYER_TARGET_CHANGED")
	predictEvents:RegisterEvent("PLAYER_FOCUS_CHANGED")
	predictEvents:SetScript("OnEvent", function(_, event, unit)
		for f in pairs(predicted) do
			if not unit or f.unit == unit then updatePrediction(f) end
		end
	end)

	-- Player, target, target of target side by side, tops lined up
	local function applyAlign()
		if not db.alignRow then return end
		target:SetUserPlaced(false) -- placed relative to the player now, not saved on its own
		tot:SetUserPlaced(false)
		target:ClearAllPoints()
		target:SetPoint("TOPLEFT", player, "TOPRIGHT", db.alignGap, 0)
		tot:ClearAllPoints()
		tot:SetPoint("TOPLEFT", target, "TOPRIGHT", db.alignGap / tot:GetScale(), 0) -- offsets are in its own scale
		focus:SetUserPlaced(false)
		focus:ClearAllPoints()
		focus:SetPoint("TOPRIGHT", player, "TOPLEFT", -db.alignGap / focus:GetScale(), 0)
	end

	-- Pulsing rest glow, like the Blizzard player frame (PlayerFrame_UpdateStatus color)
	local restGlow = player:CreateTexture(nil, "OVERLAY")
	restGlow:SetAtlas("RaidFrame-AgroFrame")
	restGlow:SetAllPoints()
	restGlow:SetDesaturated(true)
	restGlow:SetVertexColor(1.0, 0.88, 0.25)
	restGlow:Hide()
	local pulse = restGlow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0.15)
	fade:SetDuration(0.5)
	local function updateResting()
		local resting = IsResting()
		restGlow:SetShown(resting)
		if resting then pulse:Play() else pulse:Stop() end
	end

	-- Own option tables with no re-layout on every update: the re-layout calls SetSize, blocked in combat
	local function makeSetup(options)
		-- Read through to Blizzard's live raid options (filled from CVars after load)
		setmetatable(options, { __index = function(_, k)
			local v = DefaultCompactUnitFrameOptions[k]
			-- "perc" and "losthealth" do math on secret health; fall back to the plain number
			if hasSecrets and k == "healthText" and (v == "perc" or v == "losthealth") then return "health" end
			return v
		end })
		options.updateAllSetupFunc = false -- false, not nil, so it doesn't fall through to Blizzard's
		options.fadeOutOfRange = false -- UnitInRange is secret on Forever
		-- The target highlight tests UnitIsUnit(unit, "target"), secret on Forever
		if hasSecrets then options.displaySelectionHighlight = false end
		return function(frame)
			DefaultCompactUnitFrameSetup(frame)
			-- Blizzard's ping match compares a GUID that's secret in battlegrounds; no ping icon beats an error per ping
			if hasSecrets and frame.pingIconFrame then
				frame.pingIconFrame:SetGUIDMatch(function(guid)
					local mine = frame.unit and UnitGUID(frame.unit)
					if issecretvalue(guid) or issecretvalue(mine) then return false end
					return guid == mine
				end)
			end
			applyShieldLook(frame)
			frame.updateAllSetupFunc = nil
			-- Blizzard's size comes from the character's Edit Mode layout, which can differ per character.
			-- Keep the first size seen account-wide so every character gets the same frames
			if not db.baseSize then db.baseSize = { frame:GetSize() } end
			local w, h = db.baseSize[1], db.baseSize[2]
			frame:SetSize(w * db.widthPct / 100, h * db.heightPct / 100)
			CompactUnitFrame_SetOptionTable(frame, options)
			-- Always show power, even with the raid "Display Power Bars" setting off. Mirrors DefaultCompactUnitFrameSetup.
			if frame.powerBar and not frame.powerBar:IsShown() then
				local border = EditModeManagerFrame:ShouldRaidFrameDisplayBorder(frame.groupType)
				frame.powerBar:GetStatusBarTexture():SetDrawLayer("BORDER")
				frame.powerBar:SetPoint("TOPLEFT", frame.healthBar, "BOTTOMLEFT", 0, border and -2 or 0)
				frame.powerBar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
				frame.powerBar:Show()
				frame.powerBarUsedHeight = 8
				frame.healthBar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 9)
				frame.TempMaxHealthLoss:SetShouldAdjustHealthBarAnchor(-1, 9)
				frame:SetPowerBarUsedHeight(8)
				frame:UpdatePrivateAuras(true)
			end
			if hasSecrets then
				-- Heal prediction compares secret health first; "max 0" makes it bail out early, so no heal/absorb overlay
				frame.healthBar.GetMinMaxValues = function() return 0, 0 end
				-- Bailing early skips Blizzard hiding these, which are shown by default
				for _, key in ipairs({ "myHealPrediction", "otherHealPrediction", "totalAbsorb", "totalAbsorbOverlay", "TotalAbsorbLeftShadow",
					"overAbsorbGlow", "myHealAbsorb", "myHealAbsorbOverlay", "myHealAbsorbLeftShadow", "myHealAbsorbRightShadow", "overHealAbsorbGlow" }) do
					if frame[key] then frame[key]:Hide() end
				end
			end
			-- Auras go in our own rows instead, so they can be placed inside/below/above
			CompactUnitFrame_SetMaxDebuffs(frame, 0)
			CompactUnitFrame_SetMaxBuffs(frame, 0)
		end
	end
	local playerSetup = makeSetup({})
	local targetSetup = makeSetup({ allowClassColorsForNPCs = false })

	-- Recolor when "Display Class Colors" or its color pickers change; next frame so Blizzard has updated first
	local function recolor()
		C_Timer.After(0, function()
			for _, f in ipairs({ player, target, tot, focus }) do
				if f.unit and UnitExists(f.unit) then safeColor(f) end
			end
		end)
	end
	for _, cvar in ipairs({ "raidFramesDisplayClassColor", "raidFramesHealthBarColor", "raidFramesHealthBarColorBG" }) do
		CVarCallbackRegistry:RegisterCallback(cvar, recolor, cvar) -- one owner can hold only one callback per event
	end

	local MAX_AURAS, GAP = 32, 3 -- MAX_AURAS: buttons made per row
	local function iconParts(b)
		local border = b:CreateTexture(nil, "BACKGROUND")
		border:SetPoint("TOPLEFT", -1, 1)
		border:SetPoint("BOTTOMRIGHT", 1, -1)
		border:SetColorTexture(0, 0, 0)
		local icon = b:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints()
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
		count:SetPoint("BOTTOMRIGHT", 2, -1)
		return border, icon, count
	end

	local AURA_GROUP = "auras"

	-- Time-left numbers come from the same Cooldown the container drives, so they work on secret auras too.
	-- The formatter prints whole seconds below the threshold and nothing above it.
	local formatters = {}
	local function countdownFormatter(threshold)
		if not formatters[threshold] then
			local fmt = C_StringUtil.CreateNumericRuleFormatter()
			fmt:SetBreakpoints({
				{ threshold = 0, step = 1, rounding = Enum.NumericRuleFormatRounding.Up, format = "%d" },
				{ threshold = threshold, format = "" },
			})
			formatters[threshold] = fmt
		end
		return formatters[threshold]
	end

	-- Blocked in combat on these buttons; refresh() reapplies afterwards
	local function applyCooldown(b)
		local cd = b.stpCooldown
		if not cd then return end
		local numbers = db.countdown > 0
		if db.spinner or numbers then
			if b:GetDurationCooldown() == nil then b:SetDurationCooldown(cd) end
			cd:SetDrawSwipe(db.spinner)
			cd:SetDrawEdge(db.spinner)
			cd:SetHideCountdownNumbers(not numbers)
			if numbers then cd:SetCountdownFormatter(countdownFormatter(db.countdown)) end
		else
			if b:GetDurationCooldown() ~= nil then b:ClearDurationCooldown() end
			cd:Clear()
			cd:Hide()
		end
	end
	local function addRow(f, key, filter)
		local row = CreateFrame("Frame", nil, f)
		row:SetFrameLevel(f:GetFrameLevel() + 5)
		row.key, row.filter, row.max = key, filter, MAX_AURAS
		row.sizeKey = f == target and TARGET_SIZE_KEYS[key] or key .. "Size"
		if hasSecrets then
			-- Addons can't read auras in combat on Forever; a container has secure code fill our buttons.
			-- Its buttons are locked to addon code once made, so a border can't be toggled per button
			row.containers = {}
			local function addContainer(helpfulBorders)
				local c = CreateFrame("AuraContainer", nil, row, "CustomAuraContainerTemplate")
				c:SetPoint("TOPLEFT")
				c:AddAuraGroup(AURA_GROUP, filter, {
					maxFrameCount = MAX_AURAS,
					initializeFrame = function(b)
						local size = row.size or 22
						b:SetSize(size, size)
						local border, icon, count = iconParts(b)
						b:SetIcon(icon)
						b:SetApplicationCount(count)
						local dispel = b:CreateTexture(nil, "BORDER")
						dispel:SetAllPoints(border)
						dispel:SetTexture("Interface\\Buttons\\WHITE8x8")
						b:AddDispelTypeTexture(dispel, { style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
							showWhenHelpful = helpfulBorders })
						-- Duration swipe; the container fills it from secure code, so it keeps working in combat
						local cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
						cd:SetAllPoints(icon)
						cd:SetReverse(true)
						cd:SetDrawEdge(true)
						cd:SetCountdownFont("NumberFontNormalSmall")
						b.stpCooldown = cd
						applyCooldown(b)
					end,
				})
				c:SetEnabled(true)
				table.insert(row.containers, c)
				return c
			end
			if f == target and key == "buffs" then
				-- Enemy buffs get a border (blue for Magic), friendly ones don't: two copies, updateAuras fades in one
				row.enemyContainer = addContainer(true)
				row.friendlyContainer = addContainer(false)
				row.friendlyContainer:SetAlpha(0)
			else
				addContainer(false)
			end
		else
			for i = 1, MAX_AURAS do
				local b = CreateFrame("Frame", nil, row)
				b.border, b.icon, b.count = iconParts(b)
				b:EnableMouse(true)
				b:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
					GameTooltip:SetUnitAura(f.unit, self.index, filter)
				end)
				b:SetScript("OnLeave", GameTooltip_Hide)
				b:Hide()
				row[i] = b
			end
		end
		f.auraRows = f.auraRows or {}
		table.insert(f.auraRows, row)
		return row
	end

	-- Weapon enchants (oils, stones, poisons) aren't auras, so the containers never see them.
	-- Plain icons placed ahead of the player's buffs, as Blizzard's buff frame does. Mirrors
	-- BuffFrameMixin:UpdateTemporaryEnchantmentBuffs.
	local ENCHANT_SLOTS = { [0] = 16, [1] = 17, [2] = 18 } -- Enum.WeaponSlot value -> inventory slot
	local function addEnchantButtons(row)
		row.enchants, row.enchantCount = {}, 0
		for i = 1, 3 do
			local b = CreateFrame("Frame", nil, row)
			b.border, b.icon, b.count = iconParts(b)
			b.border:SetColorTexture(0.5, 0, 0.8) -- Blizzard's purple temp-enchant border
			b:EnableMouse(true)
			b:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
				GameTooltip:SetInventoryItem("player", self.slot)
			end)
			b:SetScript("OnLeave", GameTooltip_Hide)
			b:Hide()
			row.enchants[i] = b
		end
	end

	local function updateAuras(f)
		for _, row in ipairs(f.auraRows) do
			if row.containers then
				if f.unit then
					for _, c in ipairs(row.containers) do
						isolated(function()
							c:SetUnit(f.unit)
							c:UpdateAllAuras()
						end)
					end
				end
				if row.enemyContainer then
					-- Whether we can attack the target can be a secret in combat: never test it in Lua (that throws),
					-- hand it straight to SetAlphaFromBoolean, which takes secrets
					isolated(function()
						local hostile = false
						if f.unit then hostile = UnitCanAttack("player", f.unit) end
						row.enemyContainer:SetAlphaFromBoolean(hostile, 1, 0)
						row.friendlyContainer:SetAlphaFromBoolean(hostile, 0, 1)
					end)
				end
			else
				for i, b in ipairs(row) do
					local aura = i <= row.max and f.unit and C_UnitAuras.GetAuraDataByIndex(f.unit, i, row.filter)
					if aura then
						b.index = i
						b.icon:SetTexture(aura.icon)
						b.count:SetText(aura.applications > 1 and aura.applications or "")
						if row.filter == "HARMFUL" then
							AuraUtil.SetAuraBorderColor(b.border, aura.dispelName)
						end
						b:Show()
					else
						b:Hide()
					end
				end
			end
		end
	end

	-- Rows sharing a position stack, buffs nearest the frame, then debuffs; each reserves maxRows lines.
	-- Inside: one baseline, player debuffs from the left and buffs from the right, target the reverse; wrapped lines go up.
	local function layout(f)
		local offsets = { below = 0, above = 0 } -- pixels already used by rows at that position
		local lineCount = db.maxRows
		local insideRows = 0
		for _, row in ipairs(f.auraRows) do
			if db[row.key] and db[row.key .. "Pos"] == "inside" then insideRows = insideRows + 1 end
		end
		for _, row in ipairs(f.auraRows) do
			local pos = db[row.key .. "Pos"]
			row:SetShown(db[row.key])
			if row:IsShown() then
				local size, gap = db[row.sizeKey], GAP
				local fromRight, up = false, false
				local perRow = db.perRow
				row:ClearAllPoints()
				if pos == "inside" then
					gap = 1
					local fit = floor((f:GetWidth() - 6 + gap) / (size + gap))
					perRow = min(perRow, insideRows > 1 and floor(fit / 2) or fit)
					local y = 2 + (f.powerBarUsedHeight or 0)
					fromRight, up = (row.key == "buffs") ~= (f == target), true
					if fromRight then
						row:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, y)
					else
						row:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 3, y)
					end
				else
					local used = offsets[pos]
					offsets[pos] = used + lineCount * (size + gap)
					if pos == "above" then
						up = true
						row:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, gap + used)
					else
						row:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 1, -gap - used)
					end
				end
				perRow = max(perRow, 1)
				row.max = min(MAX_AURAS, perRow * lineCount)
				row:SetSize(1, size)
				row.size = size
				local corner = (up and "BOTTOM" or "TOP") .. (fromRight and "RIGHT" or "LEFT")
				local skip = row.enchantCount or 0 -- slots taken by weapon enchants
				for i, b in ipairs(row.enchants or {}) do
					b:SetSize(size, size)
					b:ClearAllPoints()
					b:SetPoint(corner, row, corner, (fromRight and -1 or 1) * (i - 1) * (size + gap), 0)
				end
				for _, c in ipairs(row.containers or {}) do
					c:ClearAllPoints()
					c:SetPoint(corner, row, corner, (fromRight and -1 or 1) * skip * (size + gap), 0)
					c:SetFlowLayoutAnchorPoint(corner)
					c:SetFlowLayoutGrowthDirection(fromRight and AnchorUtil.FlowDirection.Left or AnchorUtil.FlowDirection.Right,
						up and AnchorUtil.FlowDirection.Up or AnchorUtil.FlowDirection.Down)
					-- Wraps once the next icon would pass perRow icons (AnchorUtil.ApplyFlowLayout counts spacing per icon)
					c:SetFlowLayoutMaximumLineSize(perRow * (size + gap) - gap + 0.5)
					-- Blizzard's own comparators: ExpirationOnly puts timed auras soonest-first, permanent ones last
					if db.sort == "default" then
						c:SetAuraGroupSortMethod(AURA_GROUP, AuraContainerSortMethod.Default, AuraContainerSortDirection.Normal)
					else
						c:SetAuraGroupSortMethod(AURA_GROUP, AuraContainerSortMethod.ExpirationOnly,
							db.sort == "latest" and AuraContainerSortDirection.Reverse or AuraContainerSortDirection.Normal)
					end
					c:SetAuraGroupMaxFrameCount(AURA_GROUP, row.max)
					c:SetAuraGroupLayout(AURA_GROUP, { elementSpacing = gap, lineSpacing = gap, elementWidth = size, elementHeight = size })
					-- The buttons are locked in combat; a size changed mid-fight applies on the next refresh
					if not InCombatLockdown() then
						for i = 1, c:GetAuraGroupFrameCount(AURA_GROUP) do
							local b = c:GetAuraGroupFrame(AURA_GROUP, i)
							b:SetSize(size, size)
							applyCooldown(b)
						end
					end
				end
				for i, b in ipairs(row) do
					local col, line = (i - 1) % perRow + skip, floor((i - 1) / perRow)
					b:SetSize(size, size)
					b:ClearAllPoints()
					b:SetPoint(corner, row, corner, (fromRight and -1 or 1) * col * (size + gap), (up and 1 or -1) * line * (size + gap))
				end
			end
		end
		f.belowHeight = offsets.below
		f.aboveHeight = offsets.above
	end

	-- Blizzard's target and focus cast bars, below or above our frames, clear of any aura rows on that side
	local castBars = {} -- [our frame] = Blizzard cast bar
	local function placeCastBars()
		for f, bar in pairs(castBars) do
			bar:ClearAllPoints()
			if db.castBarPos == "above" then
				local y = 18 + (f.aboveHeight or 0) -- the spell name hangs below the bar; clear it too
				bar:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 20, y) -- room for the spell icon on its left
				bar:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, y)
			else
				local y = -4 - (f.belowHeight or 0)
				bar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 20, y) -- room for the spell icon on its left
				bar:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -2, y)
			end
		end
	end

	-- Keeps a cast bar inside its untouched Blizzard frame (moved out, our code would run it tainted, and its
	-- cast checks can't take secrets) and empties that frame around it. Returns false if it has no cast bar.
	local function adoptCastBar(blizzFrame, f)
		local bar = blizzFrame.spellbar
		if not bar then return false end
		castBars[f] = bar
		-- With auras showing, Blizzard anchors the bar to its aura container, which locks out our anchoring.
		-- Nothing re-enables it (ConfigureAuraContainer only shows/hides)
		local auras = blizzFrame.GetAuraContainer and blizzFrame:GetAuraContainer()
		if auras then auras:SetEnabled(false) end
		for _, child in ipairs({ blizzFrame:GetChildren() }) do
			if child ~= bar then child:SetParent(hidden) end
		end
		for _, region in ipairs({ blizzFrame:GetRegions() }) do
			region:SetAlpha(0)
		end
		blizzFrame:EnableMouse(false)
		blizzFrame:Show()
		-- Its events are off, but Edit Mode can still hide it
		local function keepShown(self)
			if not InCombatLockdown() and not self:IsShown() then self:Show() end
		end
		hooksecurefunc(blizzFrame, "Hide", keepShown)
		hooksecurefunc(blizzFrame, "SetShown", keepShown)
		-- OnShow is bound to the mixin's AdjustPosition directly, so the method hook alone misses it
		hooksecurefunc(bar, "AdjustPosition", placeCastBars)
		bar:HookScript("OnShow", placeCastBars)
		return true
	end

	-- Raid target marker straddling the top edge, drawn over the health bar
	local marker = CreateFrame("Frame", nil, target)
	marker:SetFrameLevel(target:GetFrameLevel() + 6)
	marker:SetSize(18, 18)
	marker:SetPoint("CENTER", target, "TOP", 0, 0)
	marker.icon = marker:CreateTexture(nil, "OVERLAY")
	marker.icon:SetAllPoints()
	marker.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	local function updateMarker()
		local index = UnitExists(target.unit) and GetRaidTargetIndex(target.unit)
		-- A marked target's index can be secret; the sprite sheet takes secrets, so secret means "marked"
		local isSecret = hasSecrets and issecretvalue(index)
		if isSecret or index then SetRaidTargetIconTexture(marker.icon, index) end
		marker:SetShown(isSecret or index and true or false)
	end

	-- Target level in the top-right corner, colored like Blizzard's target frame
	target.level = target:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	target.level:SetPoint("TOPRIGHT", -3, -3)
	local function updateLevel()
		local unit, text = target.unit
		target.level:SetShown(db.level and UnitExists(unit))
		if target.level:IsShown() then
			local level = UnitLevel(unit)
			local elite = UnitClassification(unit)
			local color = UNIT_LEVEL_NON_ATTACKABLE
			if UnitCanAttack("player", unit) then color = GetCreatureDifficultyColor(level > 0 and level or 999) end
			text = (level > 0 and level or "??") .. ((elite == "elite" or elite == "rareelite" or elite == "worldboss") and "+" or "")
			target.level:SetText(text)
			target.level:SetTextColor(color.r, color.g, color.b)
		end
		-- Keep the name clear of it (only the default layout anchors the name to the right edge)
		if EditModeManagerFrame:GetRaidFrameAuraOrganizationType(target.groupType) == Enum.RaidAuraOrganizationType.Legacy then
			if target.level:IsShown() then
				target.name:SetPoint("TOPRIGHT", target.level, "TOPLEFT", -2, 0)
			else
				target.name:SetPoint("TOPRIGHT", -3, -3)
			end
		end
		updateMarker()
	end

	local sizePending = false
	local function refresh()
		for f in pairs(predicted) do updatePrediction(f) end -- widths follow size changes
		-- Size changes need SetSize on secure frames, blocked in combat
		if InCombatLockdown() then
			sizePending = true
		else
			sizePending = false
			tot:SetScale(db.totScale / 100)
			focus:SetScale(db.totScale / 100)
			applyAlign()
			playerSetup(player)
			update(player)
			for f in pairs(watched) do
				targetSetup(f)
				if UnitExists(f.unit) then update(f) end
			end
		end
		for _, f in ipairs({ player, target }) do
			layout(f)
			updateAuras(f)
		end
		placeCastBars()
		updateLevel()
	end
	Addon.RaidFrames.Refresh = refresh

	for _, f in ipairs({ player, target }) do
		local buffs = addRow(f, "buffs", "HELPFUL")
		if f == player then addEnchantButtons(buffs) end
		addRow(f, "debuffs", "HARMFUL")
	end

	local function updateEnchants()
		local row = player.auraRows[1]
		local n = 0
		for slotID = 0, 2 do
			local ok, enchants = pcall(C_Item.GetWeaponEnchantInfo, slotID)
			for _, e in ipairs(ok and enchants or {}) do
				if e.hasEnchant and n < #row.enchants then
					n = n + 1
					local b = row.enchants[n]
					b.slot = ENCHANT_SLOTS[slotID]
					b.icon:SetTexture(GetCVarBool("displayTemporaryEnchantIcon") and e.enchantIconID
						or GetInventoryItemTexture("player", b.slot))
					b.count:SetText(e.charges and e.charges > 1 and e.charges or "")
				end
			end
		end
		for i, b in ipairs(row.enchants) do b:SetShown(i <= n) end
		if n ~= row.enchantCount then
			row.enchantCount = n
			layout(player)
		end
	end
	local enchantEvents = CreateFrame("Frame")
	enchantEvents:RegisterEvent("WEAPON_ENCHANT_CHANGED")
	enchantEvents:RegisterEvent("WEAPON_SLOT_CHANGED")
	enchantEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
	-- pcall: if the game hides enchant data in combat, keep what's showing instead of erroring every second
	local function safeUpdateEnchants() pcall(updateEnchants) end
	enchantEvents:SetScript("OnEvent", safeUpdateEnchants)
	C_Timer.NewTicker(1, safeUpdateEnchants) -- catches expiry and charge changes

	local IN_COMBAT_STEPS = { "UpdateMaxPower", "UpdatePower", "UpdatePowerColor", "UpdateStatusText", "UpdateCenterStatusIcon" }

	-- UpdateAll calls Show/Hide, blocked in combat on these secure frames; RegisterUnitWatch handles visibility,
	-- so in combat refresh only what shows the unit's state
	function update(f)
		if not InCombatLockdown() then
			safeUpdateAll(f)
		elseif UnitExists(f.displayedUnit) then
			-- Same steps safeUpdateAll falls back to: each on its own pcall, so one secret throw doesn't skip the rest.
			-- Silent, as there: target of target runs this every frame
			pcall(CompactUnitFrame_UpdateMaxHealth, f)
			safeHealth(f)
			for _, name in ipairs(IN_COMBAT_STEPS) do
				pcall(_G["CompactUnitFrame_" .. name], f)
			end
		end
	end

	local function setup()
		CompactUnitFrame_SetUpFrame(player, playerSetup)
		CompactUnitFrame_SetUnit(player, "player")
		player:Show()
		PlayerFrame:UnregisterAllEvents()
		PlayerFrame:SetParent(hidden)

		for f, unit in pairs(watched) do
			CompactUnitFrame_SetUpFrame(f, targetSetup)
			CompactUnitFrame_SetUnit(f, unit)
			RegisterUnitWatch(f)
		end
		-- "targettarget" has no events; poll, combat-safe
		CreateFrame("Frame"):SetScript("OnUpdate", function() update(tot) updatePrediction(tot) end)

		for blizzFrame, f in pairs({ [TargetFrame] = target, [FocusFrame or hidden] = focus }) do
			if blizzFrame ~= hidden then
				blizzFrame:UnregisterAllEvents()
				if not adoptCastBar(blizzFrame, f) then blizzFrame:SetParent(hidden) end
			end
		end
		placeCastBars()
		if ComboFrame then -- keep combo points, they lived on the old target frame
			ComboFrame:SetParent(target)
			ComboFrame:ClearAllPoints()
			ComboFrame:SetPoint("BOTTOMRIGHT", target, "TOPRIGHT", 0, 2)
		end
	end

	EventRegistry:RegisterCallback("EditMode.Enter", function()
		player.editHighlight:Show()
		-- Preview yourself in the target frames so they can be moved without a target
		for f in pairs(watched) do
			f.editHighlight:Show()
			UnregisterUnitWatch(f)
			-- SetUnit runs Blizzard's full redraw, which can throw on secrets; the unit is set before that, so carry on
			pcall(CompactUnitFrame_SetUnit, f, "player")
			f:Show()
		end
		updateAuras(target)
		updateLevel()
	end, player)
	EventRegistry:RegisterCallback("EditMode.Exit", function()
		player.editHighlight:Hide()
		for f, unit in pairs(watched) do
			f.editHighlight:Hide()
			if not pcall(CompactUnitFrame_SetUnit, f, unit) then update(f) end
			RegisterUnitWatch(f)
		end
		updateAuras(target)
		updateLevel()
	end, player)

	local ev = CreateFrame("Frame")
	ev:RegisterEvent("PLAYER_LOGIN")
	ev:SetScript("OnEvent", function(self, event, unit)
		if event == "UNIT_AURA" then
			updateAuras(player)
			updateAuras(target)
			return
		end
		if event == "UNIT_LEVEL" then
			isolated(updateLevel)
			return
		end
		if event == "RAID_TARGET_UPDATE" then
			updateMarker()
			return
		end
		if event == "PLAYER_UPDATE_RESTING" then
			updateResting()
			return
		end
		if event == "PLAYER_FOCUS_CHANGED" then
			if focus.unit == "focus" then update(focus) end
			return
		end
		if event == "PLAYER_TARGET_CHANGED" then
			if target.unit == "target" then
				-- Health and power first, as Blizzard and Raid Style Frames do. Each step isolated: they're independent,
				-- and a throw in one (secret values in combat) must not leave the others showing the old target
				isolated(update, target)
				isolated(target.UpdatePrivateAuras, target, true) -- aura display only listens to UNIT_AURA, so rebuild it
				isolated(updateAuras, target)
				isolated(updateLevel)
			end
			return
		end
		if event == "PLAYER_REGEN_ENABLED" and target.unit then -- set up already: catch up on what combat skipped
			target:UpdatePrivateAuras(true)
			-- Full redraw and level color: in combat only the secret-safe parts of these could run
			if UnitExists(target.unit) then isolated(update, target) end
			isolated(updateLevel)
			if sizePending then refresh() end
			return
		end
		if InCombatLockdown() then -- /reload mid-combat: protected frames can't change yet
			self:RegisterEvent("PLAYER_REGEN_ENABLED")
			return
		end
		self:UnregisterAllEvents()
		for _, f in ipairs({ player, target, tot, focus }) do
			local p = db.positions and db.positions[f:GetName()]
			if p then
				f:SetUserPlaced(false)
				f:ClearAllPoints()
				f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
			elseif f:IsUserPlaced() then
				savePos(f) -- first login since this change: adopt this character's old saved spot
			end
		end
		setup()
		self:RegisterEvent("PLAYER_TARGET_CHANGED")
		self:RegisterEvent("PLAYER_FOCUS_CHANGED")
		if not hasSecrets then self:RegisterUnitEvent("UNIT_AURA", "player", "target") end
		self:RegisterUnitEvent("UNIT_LEVEL", "player", "target")
		self:RegisterEvent("RAID_TARGET_UPDATE")
		self:RegisterEvent("PLAYER_UPDATE_RESTING")
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		refresh()
		updateResting()
	end)
end

function Addon.InitRaidFrames(ns)
	db = ns
	-- Sizes used to be split by position (inside / below-above); keep the one for where each group sits now
	for _, key in ipairs({ "buffs", "debuffs" }) do
		local inside = db[key .. "SizeInside"] or db.iconSizeInside
		local outside = db[key .. "Size"] ~= Addon.RaidFramesDefaults[key .. "Size"] and db[key .. "Size"] or db.iconSize
		local chosen = db[key .. "Pos"] == "inside" and inside or outside
		if chosen then db[key .. "Size"] = chosen end
		db[key .. "SizeInside"] = nil
	end
	db.iconSize, db.iconSizeInside = nil, nil
	for key, targetKey in pairs(TARGET_SIZE_KEYS) do
		db[targetKey] = db[targetKey] or db[key .. "Size"]
	end
	if not db.enabled then
		return
	end
	if C_AddOns.IsAddOnLoaded("RaidStyleFrames") then
		print("|cff33ff99SecondaryToolsPlus|r: Raid Style Frames is also enabled; disable it to use STP's raid-style frames.")
		return
	end
	Build()
end
