-- SecondaryToolsPlus settings: a parent page plus one subpage per feature.
-- Hand-built with plain CreateFrame + stock templates, registered via
-- Settings.RegisterCanvasLayoutCategory/Subcategory. Not the Settings-system
-- initializers: Settings.RegisterProxySetting + Settings.CreateCheckbox/
-- CreateDropdown is CONFIRMED BROKEN on this client (a checkbox's write never
-- reached its saved value in-game).

local Addon = SecondaryToolsPlus

local Options = {}
Addon.Options = Options

local category
local panel
local pages = {} -- feature pages in menu order, also listed in the in-combat window

----------------------------------------------------------------------------
-- Shared widget helpers (ported from the original SwingTimerBuffTracking
-- options panel, the only one of the five that needed anything beyond plain
-- checkboxes/dropdowns).
----------------------------------------------------------------------------

local function MakeCheck(parent, text, onClick)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	local label = c.Text or c.text or c:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:ClearAllPoints()
	label:SetPoint("LEFT", c, "RIGHT", 2, 1)
	label:SetText(text)
	c:SetScript("OnClick", function(self)
		onClick(self:GetChecked() and true or false)
	end)
	return c
end

local filling = false -- true while a page fills its controls from saved settings: no onChange then

local function MakeSlider(parent, label, minValue, maxValue, step, onChange)
	local s = CreateFrame("Slider", nil, parent, "UISliderTemplateWithLabels")
	s:SetWidth(220)
	s:SetHeight(17)
	s:SetMinMaxValues(minValue, maxValue)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)
	s.Text:SetText(label)
	s.Low:SetText(tostring(minValue))
	s.High:SetText(tostring(maxValue))

	local valueText = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	valueText:SetPoint("LEFT", s, "RIGHT", 12, 0)
	s.valueText = valueText

	s:SetScript("OnValueChanged", function(self, value)
		value = math.floor(value + 0.5)
		valueText:SetText(tostring(value))
		if not filling then
			onChange(value)
		end
	end)

	return s
end

local function MakeRadioDropdown(parent, width, items, isSelected, setSelected)
	local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dropdown:SetWidth(width)
	dropdown:SetupMenu(function(_, rootDescription)
		for _, item in ipairs(items) do
			local radio = rootDescription:CreateRadio(item.label, isSelected, setSelected, item.value)
			radio:SetTitleAndTextTooltip(item.label, item.tooltip)
		end
	end)
	return dropdown
end

local function MakeSection(scrollChild, y, title, description)
	local header = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	header:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	header:SetText(title)

	local divider = scrollChild:CreateTexture(nil, "ARTWORK")
	divider:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
	divider:SetPoint("RIGHT", scrollChild, "RIGHT", -16, 0)
	divider:SetHeight(1)
	if divider.SetColorTexture then
		divider:SetColorTexture(1, 1, 1, 0.2)
	end

	y = y - 26

	if description then
		local desc = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		desc:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		desc:SetPoint("RIGHT", scrollChild, "RIGHT", -16, 0)
		desc:SetJustifyH("LEFT")
		desc:SetText(description)
		y = y - 20
	end

	return y - 8
end

----------------------------------------------------------------------------
-- Panel assembly
----------------------------------------------------------------------------

local function MakePage(name, description)
	local page = CreateFrame("Frame")
	page.name = name

	local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(name)

	local subtitle = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	subtitle:SetPoint("RIGHT", page, "RIGHT", -16, 0)
	subtitle:SetJustifyH("LEFT")
	subtitle:SetText(description)

	local scrollFrame = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
	scrollFrame:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", -2, -12)
	scrollFrame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -28, 16)

	local scrollChild = CreateFrame("Frame", nil, scrollFrame)
	scrollChild:SetWidth(560)
	scrollFrame:SetScrollChild(scrollChild)

	-- Content follows the page's width; the scroll bar shows only when the content doesn't fit
	scrollFrame:HookScript("OnSizeChanged", function(_, width) scrollChild:SetWidth(width) end)
	local bar = scrollFrame.ScrollBar
	if bar then
		local function updateBar()
			local scrollable = scrollFrame:GetVerticalScrollRange() > 1
			bar:SetShown(scrollable)
			if not scrollable then scrollFrame:SetVerticalScroll(0) end
		end
		scrollFrame:HookScript("OnScrollRangeChanged", updateBar)
		scrollFrame:HookScript("OnShow", updateBar)
	end

	return page, scrollChild
end

-- Each feature gets its own page under the SecondaryToolsPlus entry
local function FinishPage(page, scrollChild, y, refreshers)
	scrollChild:SetHeight(math.abs(y) + 24)
	local function fill()
		filling = true
		for _, refresh in ipairs(refreshers) do
			pcall(refresh)
		end
		filling = false
	end
	-- Pages start shown, so the first OnShow never fires: fill now, and on every later show
	fill()
	page:Hide()
	page:SetScript("OnShow", fill)
	table.insert(pages, page)
	Settings.RegisterCanvasLayoutSubcategory(category, page, page.name)
end

function Options:Init()
	if category then
		return
	end

	panel = CreateFrame("Frame")
	panel.name = Addon.name

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(Addon.name)

	local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	subtitle:SetText("Pick a feature under SecondaryToolsPlus in the list on the left.")

	category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)

	do
		local page, scrollChild = MakePage("Class Colors", "Colors the player and target health bars by class.")
		local y = -8
		local refreshers = {}

		local function ClassColorsDb()
			return Addon.db and Addon.db.classColors
		end

		local ccEnable = MakeCheck(scrollChild, "Enabled", function(value)
			ClassColorsDb().enabled = value
			Addon.ClassColors.ApplyEnabled()
		end)
		ccEnable:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		y = y - 30

		local ccBrightness = MakeSlider(scrollChild, "Brightness boost (%)", 0, 100, 5, function(value)
			ClassColorsDb().brightness = value
			Addon.ClassColors.ApplyEnabled()
		end)
		ccBrightness:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y)
		y = y - 50

		table.insert(refreshers, function()
			local d = ClassColorsDb()
			if d then
				ccEnable:SetChecked(d.enabled)
				ccBrightness:SetValue(d.brightness)
			end
		end)

		FinishPage(page, scrollChild, y, refreshers)
	end

	do
		local page, scrollChild = MakePage("Hide Blizzard UI", "Visibility of Blizzard UI pieces Edit Mode can't hide. Everything shows while Edit Mode is open. Hidden icons can still be hovered and clicked.")
		local y = -8
		local refreshers = {}

		local function HiddenBarsDb()
			return Addon.db and Addon.db.hiddenBars
		end

		local MODE_ITEMS = {
			{ label = "Visible", value = "visible", tooltip = "Always shown." },
			{ label = "On Mouseover", value = "mouseover", tooltip = "Hidden until you mouse over it." },
			{ label = "Hidden", value = "hidden", tooltip = "Always hidden. Still shown while Edit Mode is active, so you can reposition it." },
		}

		local bagLabel = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		bagLabel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		bagLabel:SetText("Bag bar visibility")
		y = y - 20

		local bagDropdown = MakeRadioDropdown(scrollChild, 300, MODE_ITEMS,
			function(value) return HiddenBarsDb() and value == HiddenBarsDb().bagBarMode end,
			function(value)
				HiddenBarsDb().bagBarMode = value
				Addon.HiddenBars.UpdateVisibility()
			end)
		bagDropdown:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 18, y)
		y = y - 34

		local microLabel = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		microLabel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		microLabel:SetText("Micro menu visibility")
		y = y - 20

		local microDropdown = MakeRadioDropdown(scrollChild, 300, MODE_ITEMS,
			function(value) return HiddenBarsDb() and value == HiddenBarsDb().microMenuMode end,
			function(value)
				HiddenBarsDb().microMenuMode = value
				Addon.HiddenBars.UpdateVisibility()
			end)
		microDropdown:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 18, y)
		y = y - 34

		for _, item in ipairs({ { key = "buffsMode", label = "Player buffs visibility" }, { key = "debuffsMode", label = "Player debuffs visibility" } }) do
			local label = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
			label:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
			label:SetText(item.label)
			y = y - 20

			local dropdown = MakeRadioDropdown(scrollChild, 300, MODE_ITEMS,
				function(value) return HiddenBarsDb() and value == HiddenBarsDb()[item.key] end,
				function(value)
					HiddenBarsDb()[item.key] = value
					Addon.HiddenBars.UpdateVisibility()
				end)
			dropdown:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 18, y)
			y = y - 34
		end

		FinishPage(page, scrollChild, y, refreshers)
	end

	do
		local page, scrollChild = MakePage("Chat & Damage Meter", "Mirrors the Damage Meter in the bottom-right corner, matching chat's size, split evenly into the number of windows below.")
		local y = -8
		local refreshers = {}

		local function ChatDmDb()
			return Addon.db and Addon.db.chatDamageMeter
		end

		local function MaxWindowCount()
			return (DamageMeter and DamageMeter.GetMaxSessionWindowCount and DamageMeter:GetMaxSessionWindowCount()) or 3
		end

		local windowCountItems = {}
		for i = 1, 3 do -- built against this client's confirmed max (3); harmless if it's ever lower
			windowCountItems[i] = {
				label = (i == 1) and "1 window" or (i .. " windows"),
				value = i,
				tooltip = "Mirror the Damage Meter as " .. i .. (i == 1 and " window." or " equal-width windows side by side."),
			}
		end

		local windowCountLabel = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		windowCountLabel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		windowCountLabel:SetText("Damage Meter window count")
		y = y - 20

		local windowCountDropdown = MakeRadioDropdown(scrollChild, 300, windowCountItems,
			function(value) return ChatDmDb() and value == ChatDmDb().damageMeterWindowCount end,
			function(value)
				if value > MaxWindowCount() then
					value = MaxWindowCount()
				end
				ChatDmDb().damageMeterWindowCount = value
				Addon.ChatDamageMeter.MirrorToChat()
			end)
		windowCountDropdown:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 18, y)
		y = y - 34

		FinishPage(page, scrollChild, y, refreshers)
	end

	do
		local page, scrollChild = MakePage("Tooltip Tweaks", "Cursor-following and per-line visibility for player tooltips. Cursor-following is always on.")
		local y = -8
		local refreshers = {}

		local function TooltipDb()
			return Addon.db and Addon.db.tooltip
		end

		local ttTarget = MakeCheck(scrollChild, "Show target in tooltip", function(value)
			TooltipDb().showMouseoverTarget = value
		end)
		ttTarget:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		y = y - 26

		local ttGuild = MakeCheck(scrollChild, "Show guild line", function(value)
			TooltipDb().showGuildLine = value
		end)
		ttGuild:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		y = y - 26

		local ttLevel = MakeCheck(scrollChild, "Show level/race line", function(value)
			TooltipDb().showLevelLine = value
		end)
		ttLevel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		y = y - 26

		local ttClass = MakeCheck(scrollChild, "Show class line", function(value)
			TooltipDb().showClassLine = value
		end)
		ttClass:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		y = y - 26

		local ttFaction = MakeCheck(scrollChild, "Show faction line", function(value)
			TooltipDb().showFactionLine = value
		end)
		ttFaction:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		y = y - 26

		table.insert(refreshers, function()
			local d = TooltipDb()
			if not d then
				return
			end
			ttTarget:SetChecked(d.showMouseoverTarget)
			ttGuild:SetChecked(d.showGuildLine)
			ttLevel:SetChecked(d.showLevelLine)
			ttClass:SetChecked(d.showClassLine)
			ttFaction:SetChecked(d.showFactionLine)
		end)

		FinishPage(page, scrollChild, y, refreshers)
	end

	do
		local page, scrollChild = MakePage("Click Targeting", "Target a unit by holding a modifier and left-clicking its unit frame. Changes made in combat apply when combat ends.")
		local y = -8
		local refreshers = {}

		local function ClickTargetDb()
			return Addon.db and Addon.db.clickTarget
		end

		for _, item in ipairs({ { key = "shift", label = "Shift + left-click targets" }, { key = "ctrl", label = "Ctrl + left-click targets" }, { key = "alt", label = "Alt + left-click targets" } }) do
			local check = MakeCheck(scrollChild, item.label, function(value)
				ClickTargetDb()[item.key] = value
				Addon.ClickTarget.ApplyAll()
			end)
			check:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
			y = y - 26

			table.insert(refreshers, function()
				local d = ClickTargetDb()
				if d then
					check:SetChecked(d[item.key])
				end
			end)
		end

		FinishPage(page, scrollChild, y, refreshers)
	end

	Options:BuildRaidFramesPanel()
	Options:BuildAutomationPanel()
	Settings.RegisterAddOnCategory(category)
end

function Options:BuildAutomationPanel()
	local page, scrollChild = MakePage("Automation", "Quests, gossip, vendors and party invites, as in Leatrix Plus.")
	local y = -8
	local refreshers = {}
	local checks = {}

	local function Db()
		return Addon.db and Addon.db.automation
	end

	local function addChecks(items)
		for _, item in ipairs(items) do
			local check = MakeCheck(scrollChild, item.label, function(value)
				Db()[item.key] = value
			end)
			check:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", item.indent and 40 or 16, y)
			checks[item.key] = check
			y = y - 30
		end
	end

	y = MakeSection(scrollChild, y, "Enable")
	addChecks({
		{ key = "quests", label = "Automate quests" },
		{ key = "gossip", label = "Automate gossip (Alt picks a lone option; service NPCs without Alt)" },
		{ key = "sellJunk", label = "Sell junk automatically (hold Shift at a merchant to skip)" },
		{ key = "repair", label = "Repair automatically (hold Shift at a merchant to skip)" },
		{ key = "partyFriends", label = "Accept party invites from friends (not while queued)" },
		{ key = "friendsGuild", label = "Treat online guild members as friends" },
		{ key = "friendsCommunities", label = "Treat online community members as friends" },
	})
	y = y - 10

	y = MakeSection(scrollChild, y, "Quests", "Quests that take gold, currency, a crafting reagent or an account-bound item aren't turned in, nor ones with a choice of rewards.")
	addChecks({
		{ key = "questRegular", label = "Accept regular quests" },
		{ key = "questDaily", label = "Accept daily quests" },
		{ key = "questWeekly", label = "Accept weekly quests" },
		{ key = "questCompleted", label = "Turn in completed quests" },
		{ key = "questRequireKey", label = "Automate only while the override key is held (unticked: holding it pauses automation)" },
	})
	local keyLabel = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	keyLabel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	keyLabel:SetText("Override key")
	y = y - 20
	local keyDropdown = MakeRadioDropdown(scrollChild, 160, {
		{ label = "Shift", value = 1 }, { label = "Alt", value = 2 }, { label = "Ctrl", value = 3 }, { label = "Cmd (Mac)", value = 4 },
	}, function(value) return Db() and Db().questKey == value end, function(value) Db().questKey = value end)
	keyDropdown:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 18, y)
	y = y - 40

	y = MakeSection(scrollChild, y, "Sell Junk")
	addChecks({
		{ key = "sellSummary", label = "Show vendor summary in chat" },
		{ key = "sellNoGreyGear", label = "Exclude all unbound grey gear" },
	})
	local exLabel = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	exLabel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	exLabel:SetText("Exclusions: item IDs separated by commas. Grey ones are kept, white ones are sold.")
	y = y - 22
	exLabel:SetPoint("RIGHT", scrollChild, "RIGHT", -16, 0)
	exLabel:SetJustifyH("LEFT")
	local exBox = CreateFrame("EditBox", nil, scrollChild, "InputBoxTemplate")
	exBox:SetSize(420, 22)
	exBox:SetAutoFocus(false)
	exBox:SetMaxLetters(2000)
	exBox:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 24, y)
	exBox:SetScript("OnTextChanged", function(self, userInput)
		if not userInput then return end
		Db().sellExclusions = self:GetText()
		Addon.Automation.ParseExclusions()
	end)
	exBox:SetScript("OnEditFocusLost", function(self) self:SetText(Db().sellExclusions) end)
	exBox:SetScript("OnEnterPressed", exBox.ClearFocus)
	-- Hover: what each listed item is and what happens to it
	exBox:SetScript("OnEnter", function(self)
		local groups, order = {}, { "Keep", "Sell", "Duplicates", "Cannot be sold", "Incompatible" }
		local seen = {}
		for _, id in ipairs({ strsplit(",", ((Db().sellExclusions or ""):gsub("[^,%d]", ""))) }) do
			id = tonumber(id)
			local link, quality, price
			if id then
				local _
				_, link, quality, _, _, _, _, _, _, _, price = C_Item.GetItemInfo(id)
			end
			if link and price then
				local group
				if seen[id] then
					group = "Duplicates"
				elseif price == 0 then
					group = "Cannot be sold"
				elseif quality == 0 then
					group = "Keep"
				elseif quality == 1 then
					group = "Sell"
				else
					group = "Incompatible"
				end
				seen[id] = true
				groups[group] = groups[group] or {}
				table.insert(groups[group], link .. " (" .. id .. ")")
			end
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Exclusions")
		local any = false
		for _, group in ipairs(order) do
			if groups[group] then
				any = true
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(group)
				for _, line in ipairs(groups[group]) do GameTooltip:AddLine(line) end
			end
		end
		if not any then GameTooltip:AddLine("Nothing to see here.", 1, 1, 1) end
		GameTooltip:Show()
	end)
	exBox:SetScript("OnLeave", GameTooltip_Hide)
	y = y - 36

	y = MakeSection(scrollChild, y, "Repair")
	addChecks({
		{ key = "repairGuild", label = "Repair using guild funds if available" },
		{ key = "repairSummary", label = "Show repair summary in chat" },
	})

	table.insert(refreshers, function()
		local d = Db()
		if d then
			for key, check in pairs(checks) do check:SetChecked(d[key]) end
			exBox:SetText(d.sellExclusions or "")
		end
	end)

	FinishPage(page, scrollChild, y, refreshers)
	page:HookScript("OnShow", function() Addon.Automation.showItemIDs = true end)
	page:HookScript("OnHide", function() Addon.Automation.showItemIDs = false end)
end

function Options:BuildRaidFramesPanel()
	local sub, scrollChild = MakePage("Raid-Style Frames", "Replaces the player, target, target-of-target and focus frames with raid-style frames sized by Edit Mode's Party Frames. Shift+drag or Edit Mode to move.")

	local y = -8
	local refreshers = {}

	local function Db()
		return Addon.db and Addon.db.raidFrames
	end

	local function Set(key, value)
		Db()[key] = value
		Addon.RaidFrames.Refresh()
	end

	y = MakeSection(scrollChild, y, "General")

	local rfEnable = MakeCheck(scrollChild, "Enabled (/reload to apply)", function(value)
		Db().enabled = value
	end)
	rfEnable:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	y = y - 26

	local rfLevel = MakeCheck(scrollChild, "Show target level", function(value)
		Set("level", value)
	end)
	rfLevel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	y = y - 34

	y = MakeSection(scrollChild, y, "Size", "Percent of Edit Mode's Party Frames size. Changes made in combat apply when it ends.")

	local rfWidth = MakeSlider(scrollChild, "Width (%)", 50, 250, 5, function(value)
		Set("widthPct", value)
	end)
	rfWidth:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
	y = y - 60

	local rfHeight = MakeSlider(scrollChild, "Height (%)", 50, 250, 5, function(value)
		Set("heightPct", value)
	end)
	rfHeight:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
	y = y - 60

	local rfTotScale = MakeSlider(scrollChild, "Target-of-target and focus scale (%)", 30, 100, 5, function(value)
		Set("totScale", value)
	end)
	rfTotScale:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
	y = y - 60

	y = MakeSection(scrollChild, y, "Layout", "In a row, dragging any of them moves them all. Unticking needs a /reload to put them back.")

	local rfAlign = MakeCheck(scrollChild, "Focus, player, target and target-of-target in a row", function(value)
		Set("alignRow", value)
	end)
	rfAlign:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	y = y - 30

	local rfGap = MakeSlider(scrollChild, "Gap between frames", 0, 60, 1, function(value)
		Set("alignGap", value)
	end)
	rfGap:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
	y = y - 60

	y = MakeSection(scrollChild, y, "Cast Bars", "Target and focus cast bars. They stay clear of any buff and debuff rows on the same side.")

	local castBarLabel = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	castBarLabel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	castBarLabel:SetText("Cast bar position")
	y = y - 20

	local rfCastBarPos = MakeRadioDropdown(scrollChild, 120, {
		{ label = "Below", value = "below", tooltip = "Under the frame." },
		{ label = "Above", value = "above", tooltip = "Over the frame." },
	}, function(value) return Db() and value == Db().castBarPos end,
		function(value) Set("castBarPos", value) end)
	rfCastBarPos:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 18, y)
	y = y - 34

	y = MakeSection(scrollChild, y, "Buffs and Debuffs",
		"Inside the frame they share one line: player has debuffs left and buffs right, target the reverse.")

	local AURA_POS_ITEMS = {
		{ label = "Inside", value = "inside", tooltip = "Inside the frame, as many as fit across." },
		{ label = "Below", value = "below", tooltip = "Under the frame." },
		{ label = "Above", value = "above", tooltip = "Over the frame." },
	}

	local rfAuraChecks = {}
	for _, key in ipairs({ "buffs", "debuffs" }) do
		local check = MakeCheck(scrollChild, "Show " .. key, function(value)
			Set(key, value)
		end)
		check:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
		rfAuraChecks[key] = check

		local posKey = key .. "Pos"
		local dropdown = MakeRadioDropdown(scrollChild, 120, AURA_POS_ITEMS,
			function(value) return Db() and value == Db()[posKey] end,
			function(value) Set(posKey, value) end)
		dropdown:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 160, y)
		y = y - 34
	end

	local rfPerRow = MakeSlider(scrollChild, "Icons per row", 1, 16, 1, function(value)
		Set("perRow", value)
	end)
	rfPerRow:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
	y = y - 60

	local rfMaxRows = MakeSlider(scrollChild, "Max rows", 1, 4, 1, function(value)
		Set("maxRows", value)
	end)
	rfMaxRows:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
	y = y - 60

	local sortLabel = scrollChild:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	sortLabel:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	sortLabel:SetText("Sort icons")
	y = y - 20

	local rfSort = MakeRadioDropdown(scrollChild, 220, {
		{ label = "Default", value = "default", tooltip = "Blizzard's order: yours first, then important ones, then oldest first." },
		{ label = "Time left: soonest first", value = "soonest", tooltip = "Shortest time left first. Ones that never expire go last." },
		{ label = "Time left: longest first", value = "latest", tooltip = "Longest time left first. Ones that never expire go first." },
	}, function(value) return Db() and value == Db().sort end,
		function(value) Set("sort", value) end)
	rfSort:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 18, y)
	y = y - 34

	local rfSpinner = MakeCheck(scrollChild, "Duration swipe on icons", function(value)
		Set("spinner", value)
	end)
	rfSpinner:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 16, y)
	y = y - 30

	local rfCountdown = MakeSlider(scrollChild, "Show seconds left below (0 = off)", 0, 60, 1, function(value)
		Set("countdown", value)
	end)
	rfCountdown:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
	y = y - 60

	local rfSizeSliders = {}
	for _, s in ipairs({
		{ key = "buffsSize", label = "Player buff icon size", min = 8, max = 48 },
		{ key = "debuffsSize", label = "Player debuff icon size", min = 8, max = 48 },
		{ key = "targetBuffsSize", label = "Target buff icon size", min = 8, max = 48 },
		{ key = "targetDebuffsSize", label = "Target debuff icon size", min = 8, max = 48 },
	}) do
		local slider = MakeSlider(scrollChild, s.label, s.min, s.max, 1, function(value)
			Set(s.key, value)
		end)
		slider:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 20, y - 10)
		rfSizeSliders[s.key] = slider
		y = y - 60
	end

	table.insert(refreshers, function()
		local d = Db()
		if d then
			rfEnable:SetChecked(d.enabled)
			rfLevel:SetChecked(d.level)
			rfWidth:SetValue(d.widthPct)
			rfHeight:SetValue(d.heightPct)
			rfTotScale:SetValue(d.totScale)
			rfAlign:SetChecked(d.alignRow)
			rfGap:SetValue(d.alignGap)
			rfAuraChecks.buffs:SetChecked(d.buffs)
			rfAuraChecks.debuffs:SetChecked(d.debuffs)
			rfSpinner:SetChecked(d.spinner)
			rfCountdown:SetValue(d.countdown)
			rfPerRow:SetValue(d.perRow)
			rfMaxRows:SetValue(d.maxRows)
			for key, slider in pairs(rfSizeSliders) do
				slider:SetValue(d[key])
			end
		end
	end)

	FinishPage(sub, scrollChild, y, refreshers)
end

----------------------------------------------------------------------------
-- The /stp window. Addon code can't open Blizzard's Settings panel in combat,
-- so /stp shows the same pages in our own plain window instead (borrowed
-- while it's open, handed back to the Settings panel when it closes).
----------------------------------------------------------------------------

local window, windowContent, shownPage
local pageButtons = {}

local function ShowWindowPage(page)
	if shownPage and shownPage ~= page and shownPage:GetParent() == windowContent then
		shownPage:Hide()
	end
	if page:GetParent() ~= windowContent then
		page.stpHome = { parent = page:GetParent(), points = {} }
		for i = 1, page:GetNumPoints() do
			page.stpHome.points[i] = { page:GetPoint(i) }
		end
		page:SetParent(windowContent)
	end
	page:ClearAllPoints()
	page:SetAllPoints(windowContent)
	page:Show()
	shownPage = page
	for _, b in ipairs(pageButtons) do
		b:SetSelected(b.page == page)
	end
end

-- Put borrowed pages back where the Settings panel left them
local function ReturnPages()
	for _, page in ipairs(pages) do
		if page:GetParent() == windowContent then
			page:Hide()
			page:SetParent(page.stpHome.parent)
			page:ClearAllPoints()
			for _, p in ipairs(page.stpHome.points) do
				page:SetPoint(unpack(p))
			end
		end
	end
end

-- Built from Blizzard's own Settings window template and list textures, so it matches the game's options screen
local MIN_W, MIN_H = 700, 440
local LIST_W = 190

-- Size and spot are remembered across sessions
local function SaveGeometry()
	local point, _, relPoint, x, y = window:GetPoint(1)
	Addon.db.optionsWindow = { w = window:GetWidth(), h = window:GetHeight(), point = point, relPoint = relPoint, x = x, y = y }
end

local function MakeNavButton(parent, page)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(LIST_W, 30)
	b.page = page

	b.selected = b:CreateTexture(nil, "BACKGROUND")
	b.selected:SetAtlas("Options_List_Active")
	b.selected:SetAllPoints()
	local highlight = b:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAtlas("Options_List_Hover")
	highlight:SetAllPoints()

	local label = b:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", 10, 0)
	label:SetPoint("RIGHT", -6, 0)
	label:SetJustifyH("LEFT")
	label:SetText(page.name)

	function b:SetSelected(selected)
		self.selected:SetShown(selected)
	end
	b:SetScript("OnClick", function() ShowWindowPage(page) end)
	b:SetSelected(false)
	return b
end

local function BuildWindow()
	window = CreateFrame("Frame", "SecondaryToolsPlusOptionsWindow", UIParent, "SettingsFrameTemplate")
	window:Hide()
	window:SetFrameStrata("DIALOG")
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:SetResizable(true)
	if window.SetResizeBounds then
		window:SetResizeBounds(MIN_W, MIN_H)
	elseif window.SetMinResize then
		window:SetMinResize(MIN_W, MIN_H)
	end
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", function()
		window:StopMovingOrSizing()
		SaveGeometry()
	end)
	window:SetScript("OnHide", function()
		window:StopMovingOrSizing()
		ReturnPages()
	end)
	window.NineSlice.Text:SetText(Addon.name)
	window.NineSlice.Text:SetJustifyH("CENTER")
	-- The template's own click goes through HideUIPanel, which does nothing for windows it doesn't manage
	window.ClosePanelButton:SetScript("OnClick", function() window:Hide() end)
	tinsert(UISpecialFrames, window:GetName()) -- Escape closes it

	local saved = Addon.db and Addon.db.optionsWindow
	if saved then
		window:SetSize(math.max(saved.w, MIN_W), math.max(saved.h, MIN_H))
		window:SetPoint(saved.point, UIParent, saved.relPoint, saved.x, saved.y)
	else
		window:SetSize(880, 600)
		window:SetPoint("CENTER")
	end

	-- Feature list on the left, like the game's options categories
	for i, page in ipairs(pages) do
		local b = MakeNavButton(window, page)
		b:SetPoint("TOPLEFT", 22, -58 - (i - 1) * 30)
		pageButtons[i] = b
	end

	local divider = window:CreateTexture(nil, "ARTWORK")
	divider:SetColorTexture(0.5, 0.5, 0.5, 0.6)
	divider:SetWidth(1)
	divider:SetPoint("TOPLEFT", 22 + LIST_W + 6, -56)
	divider:SetPoint("BOTTOMLEFT", 22 + LIST_W + 6, 48)

	windowContent = CreateFrame("Frame", nil, window)
	windowContent:SetPoint("TOPLEFT", 22 + LIST_W + 14, -44)
	windowContent:SetPoint("BOTTOMRIGHT", -16, 48)

	local done = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
	done:SetSize(96, 22)
	done:SetPoint("BOTTOMRIGHT", -30, 16)
	done:SetText(DONE)
	done:SetScript("OnClick", function() window:Hide() end)

	-- Resize grip, bottom-right corner
	local grip = CreateFrame("Button", nil, window)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -6, 6)
	grip:SetFrameLevel(windowContent:GetFrameLevel() + 20)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		window:StopMovingOrSizing()
		SaveGeometry()
	end)
end

local function OpenWindow()
	if not window then
		BuildWindow()
	end
	window:Show()
	ShowWindowPage(shownPage or pages[#pages]) -- last one used, else Raid-Style Frames
end

-- Always our own window, in or out of combat, so /stp looks the same either way
function Options:Open()
	if not category then
		return
	end
	OpenWindow()
end

SLASH_SECONDARYTOOLSPLUS1 = "/stp"
SlashCmdList["SECONDARYTOOLSPLUS"] = function()
	Options:Open()
end
