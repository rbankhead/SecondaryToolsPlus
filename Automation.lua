-- Quest, gossip, vendor and party-invite automation, behaving like Leatrix Plus's versions of the same options.

local Addon = SecondaryToolsPlus

local db -- SecondaryToolsPlusDB.automation, set by Addon.InitAutomation

Addon.AutomationDefaults = {
	quests = true,
	questRegular = true,
	questDaily = true,
	questWeekly = true,
	questCompleted = true,
	questRequireKey = false, -- true: automate only while the override key is held; false: holding it pauses automation
	questKey = 1, -- 1 Shift, 2 Alt, 3 Ctrl, 4 Cmd
	gossip = true,
	sellJunk = true,
	sellSummary = true,
	sellNoGreyGear = false,
	sellExclusions = "",
	repair = true,
	repairGuild = true,
	repairSummary = true,
	partyFriends = true,
	friendsGuild = true,
	friendsCommunities = false,
}

Addon.Automation = { showItemIDs = false }

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage(text, 1.0, 0.85, 0.0)
end

local function npcID()
	local guid = UnitGUID("npc")
	if not guid or not canaccessvalue(guid) then return end
	local id = select(6, strsplit("-", guid))
	return id and tonumber(id)
end

----------------------------------------------------------------------------
-- Friends: character friends, Battle.net friends, and optionally online guild and community members.
-- Matched by name without realm.
----------------------------------------------------------------------------

local function sameName(a, b)
	return a and (strsplit("-", a, 2)) == b
end

local function isFriend(name)
	if not name then return end
	C_FriendList.ShowFriends()
	name = strsplit("-", name, 2)
	for i = 1, C_FriendList.GetNumFriends() do
		local info = C_FriendList.GetFriendInfoByIndex(i)
		if info and sameName(info.name, name) then return true end
	end
	for i = 1, BNGetNumFriends() do
		for j = 1, C_BattleNet.GetFriendNumGameAccounts(i) do
			local account = C_BattleNet.GetFriendGameAccountInfo(i, j)
			if account and account.clientProgram == "WoW" and account.characterName == name then return true end
		end
	end
	if db.friendsGuild then
		for i = 1, GetNumGuildMembers() do
			local gName, _, _, _, _, _, _, _, online, _, _, _, _, mobile = GetGuildRosterInfo(i)
			if online and not mobile and sameName(gName, name) then return true end
		end
	end
	if db.friendsCommunities then
		for _, club in pairs(C_Club.GetSubscribedClubs()) do
			if club.clubType == Enum.ClubType.Character then
				local members = CommunitiesUtil.GetMemberInfo(club.clubId, CommunitiesUtil.GetMemberIdsSortedByName(club.clubId))
				for _, member in pairs(members) do
					if member and member.presence and member.presence ~= Enum.ClubMemberPresence.Offline
						and member.presence ~= Enum.ClubMemberPresence.OnlineMobile and sameName(member.name, name) then
						return true
					end
				end
			end
		end
	end
end

----------------------------------------------------------------------------
-- Party invites
----------------------------------------------------------------------------

-- Accepting would drop a Dungeon Finder or raid queue
local function inLFGQueue()
	for _, category in pairs({ LE_LFG_CATEGORY_LFD, LE_LFG_CATEGORY_LFR, LE_LFG_CATEGORY_RF, LE_LFG_CATEGORY_SCENARIO, LE_LFG_CATEGORY_FLEXRAID }) do
		if GetLFGMode(category) then return true end
	end
end

local function onPartyInvite(name)
	if not isFriend(name) or inLFGQueue() then return end
	AcceptGroup()
	-- The popup declines on hide unless marked accepted
	StaticPopup_ForEachShownDialog(function(dialog)
		if dialog.which == "PARTY_INVITE" or dialog.which == "PARTY_INVITE_XREALM" then
			dialog.inviteAccepted = 1
			StaticPopup_Hide(dialog.which)
		end
	end)
	local session = QuestSessionManager and QuestSessionManager.ConfirmInviteToGroupReceivedDialog
	local confirm = session and session.ButtonContainer and session.ButtonContainer.Confirm
	if confirm and confirm:IsShown() then confirm:Click() end
end

----------------------------------------------------------------------------
-- Quests
----------------------------------------------------------------------------

-- Automation here has consequences (one-time choices, currency hand-ins)
local BLOCKED_NPCS = {}
for _, id in ipairs({ 15192, 119388, 6566, 45400, 18166, 55402, 6294, 109227, 99183, 114719, 111243, 87391, 88570,
	142063, 141584, 142994, 142995, 142993, 142998, 143004, 143005, 143007, 143008, 142685, 142700, 142997, 142970,
	142969, 142973, 142977, 142981, 142157, 142158, 142975, 142983, 142992, 142159, 193110 }) do
	BLOCKED_NPCS[id] = true
end
-- Only their quest picking is skipped: the items they take have other uses
local BLOCKED_PICK_NPCS = { [87706] = true, [70022] = true, [12944] = true, [87393] = true, [10307] = true }

local function npcBlocked(picking)
	local id = npcID()
	return id and (BLOCKED_NPCS[id] or (picking and BLOCKED_PICK_NPCS[id]))
end

local BLOCKED_QUESTS = { [43923] = true, [43924] = true, [43925] = true, [71162] = true, [71165] = true, [71138] = true,
	[71178] = true, [71157] = true, [71161] = true }
-- Catch and Release quests and the fish each needs 20 of, bank included
local FISH_QUESTS = { [70199] = 194730, [70200] = 194966, [70201] = 194967, [70202] = 194968, [70203] = 194969, [70935] = 194970 }

local function questBlocked(questID)
	local fish = FISH_QUESTS[questID]
	return BLOCKED_QUESTS[questID] or (fish and C_Item.GetItemCount(fish, true, true, true) < 20)
end

-- Item hand-in quests: pick only when you hold enough. The single-item ones step aside at 10, for the 10-item version.
local function questRequirementsMet(questID)
	local count = C_Item.GetItemCount
	if questID == 62293 then return count(180720) >= 25 end
	if questID == 62292 then return count(183200) >= 25 end
	if questID == 10325 or questID == 10326 then return count(29425) >= 10 end
	if questID == 10655 or questID == 10828 then return count(30809) >= 1 and count(30809) < 10 end
	if questID == 10654 or questID == 10827 then return count(30809) >= 10 end
	if questID == 10412 or questID == 10415 then return count(29426) >= 10 end
	if questID == 10659 or questID == 10822 then return count(30810) >= 1 and count(30810) < 10 end
	if questID == 10658 or questID == 10823 then return count(30810) >= 10 end
	return true
end

local function isAccountBound(itemID)
	local data = C_TooltipInfo.GetItemByID(itemID)
	for _, line in ipairs(data and data.lines or {}) do
		local text = line.leftText
		if text and (text == ITEM_BNETACCOUNTBOUND or text == ITEM_BIND_TO_BNETACCOUNT or text == ITEM_BIND_TO_ACCOUNT
			or text == ITEM_ACCOUNTBOUND) then
			return true
		end
	end
end

-- Turn-ins that take currency, a crafting reagent, an account-bound item or gold are left to you
local function turnInCostsSomething()
	local gold = GetQuestMoneyToGet()
	if gold and gold > 0 then return true end
	for i = 1, 6 do
		local item = _G["QuestProgressItem" .. i]
		if item and item:IsShown() and item.type == "required" then
			if item.objectType == "currency" then return true end
			if item.objectType == "item" then
				local name, _, _, _, _, itemID = GetQuestItemInfo("required", i)
				if name and itemID and (select(17, C_Item.GetItemInfo(itemID)) or isAccountBound(itemID)) then return true end
			end
		end
	end
end

local KEY_DOWN = { IsShiftKeyDown, IsAltKeyDown, IsControlKeyDown, IsMetaKeyDown }

local function overrideKeyDown()
	local isDown = KEY_DOWN[db.questKey]
	return isDown and isDown() and true or false
end

local function acceptsAny()
	return db.questRegular or db.questDaily or db.questWeekly
end

local function wantsFrequency(frequency)
	return (frequency ~= Enum.QuestFrequency.Default or db.questRegular)
		and (frequency ~= Enum.QuestFrequency.Daily or db.questDaily)
		and (frequency ~= Enum.QuestFrequency.Weekly or db.questWeekly)
end

-- Colored or <bracketed> gossip lines are story choices (skip-ahead and the like); purple Darkmoon lines aren't
local function hasStoryOption()
	for _, option in ipairs(C_GossipInfo.GetOptions()) do
		local text = option.name
		if text and (strupper(text):find("|C") or strupper(text):find("<")) and not text:find("FF0008E8") then return true end
	end
end

local function pickQuest(event)
	if not (UnitExists("npc") or QuestFrameGreetingPanel:IsShown()) then return end
	if hasStoryOption() or npcBlocked(true) then return end
	if event == "QUEST_GREETING" then
		if db.questCompleted then
			for i = 1, GetNumActiveQuests() do
				local title, isComplete = GetActiveTitle(i)
				if title and isComplete then return SelectActiveQuest(i) end
			end
		end
		if acceptsAny() then
			for i = 1, GetNumAvailableQuests() do
				local title, isComplete = GetAvailableTitle(i)
				if title and not isComplete then
					local _, frequency = GetAvailableQuestInfo(i)
					if wantsFrequency(frequency) then return SelectAvailableQuest(i) end
				end
			end
		end
	else
		if db.questCompleted then
			for _, quest in ipairs(C_GossipInfo.GetActiveQuests()) do
				if quest.title and quest.isComplete and quest.questID then return C_GossipInfo.SelectActiveQuest(quest.questID) end
			end
		end
		if acceptsAny() then
			for _, quest in ipairs(C_GossipInfo.GetAvailableQuests()) do
				if wantsFrequency(quest.frequency) and quest.questID and not questBlocked(quest.questID)
					and questRequirementsMet(quest.questID) then
					return C_GossipInfo.SelectAvailableQuest(quest.questID)
				end
			end
		end
	end
end

local function onQuestEvent(event, arg1)
	if event == "QUEST_FINISHED" then
		for i = 1, 6 do
			local item = _G["QuestProgressItem" .. i]
			if item and item:IsShown() then item:Hide() end
		end
		return
	end
	if overrideKeyDown() ~= db.questRequireKey then return end

	if event == "QUEST_DETAIL" then
		if not acceptsAny() then return end
		if not db.questRegular and not QuestIsDaily() and not QuestIsWeekly() then return end
		if not db.questDaily and QuestIsDaily() then return end
		if not db.questWeekly and QuestIsWeekly() then return end
		if npcBlocked() then return end
		-- The game may have accepted it already; then just close the window
		if QuestGetAutoAccept() then CloseQuest() else AcceptQuest() end
	elseif event == "QUEST_ACCEPT_CONFIRM" then
		if db.questRegular then
			ConfirmAcceptQuest()
			StaticPopup_Hide("QUEST_ACCEPT")
		end
	elseif event == "QUEST_PROGRESS" then
		if IsQuestCompletable() and db.questCompleted and not npcBlocked() and not turnInCostsSomething() then CompleteQuest() end
	elseif event == "QUEST_COMPLETE" then
		-- A choice of rewards is left to you
		if db.questCompleted and not npcBlocked() and not turnInCostsSomething() and GetNumQuestChoices() <= 1 then
			GetQuestReward(GetNumQuestChoices())
		end
	elseif event == "QUEST_AUTOCOMPLETE" then
		if db.questCompleted then
			local index = C_QuestLog.GetLogIndexForQuestID(arg1)
			local info = index and C_QuestLog.GetInfo(index)
			if info and info.isAutoComplete then
				C_QuestLog.SetSelectedQuest(C_QuestLog.GetQuestIDForLogIndex(index))
				ShowQuestComplete(C_QuestLog.GetSelectedQuest())
			end
		end
	elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then
		pickQuest(event)
	end
end

----------------------------------------------------------------------------
-- Gossip: a lone option is picked while Alt is held, or always at service NPCs (AutomationNPCs.lua) unless Shift is held
----------------------------------------------------------------------------

local function pickLoneOption(withoutAlt)
	if not withoutAlt and not IsAltKeyDown() then return end
	local options = C_GossipInfo.GetOptions()
	if not (options and #options == 1 and options[1]) then return end
	if C_GossipInfo.GetNumAvailableQuests() > 0 or C_GossipInfo.GetNumActiveQuests() > 0 then return end
	if options[1].gossipOptionID then
		C_GossipInfo.SelectOption(options[1].gossipOptionID)
	elseif GossipFrame and GossipFrame:IsShown() then
		GossipFrame:SelectGossipOption(1)
	end
end

local function onGossip()
	local id = not IsShiftKeyDown() and npcID()
	pickLoneOption(id and Addon.AutomationServiceNPCs[id])
end

----------------------------------------------------------------------------
-- Repair. Shift held skips it.
----------------------------------------------------------------------------

local function repair()
	if IsShiftKeyDown() or not CanMerchantRepair() then return end
	local cost, canRepair = GetRepairAllCost()
	if not canRepair then return end
	if db.repairGuild and IsInGuild() and CanGuildBankRepair() then
		-- Guild funds first; the second call pays from your own gold if the guild's daily limit ran out
		RepairAllItems(1)
	end
	RepairAllItems()
	if db.repairSummary then say("Repaired for " .. C_CurrencyInfo.GetCoinText(cost) .. ".") end
end

----------------------------------------------------------------------------
-- Sell junk. Shift held skips it. Sells in passes 0.2s apart until a pass finds nothing (or 500 passes).
----------------------------------------------------------------------------

-- The game says these can be sold but the vendor refuses them
local ALWAYS_KEEP = { 200590, 200593, 200594, 200595, 200596, 200592, 200606, 228431 }

local exclusions = {} -- item IDs: grey ones are kept, white ones are sold

local function parseExclusions()
	wipe(exclusions)
	for _, id in ipairs(ALWAYS_KEEP) do exclusions[id] = true end
	db.sellExclusions = (db.sellExclusions or ""):gsub("[^,%d]", "")
	for _, id in ipairs({ strsplit(",", db.sellExclusions) }) do
		id = tonumber(id)
		if id then exclusions[id] = true end
	end
end
Addon.Automation.ParseExclusions = function() parseExclusions() end

local SELL_PASSES = 500
local sellEvents = CreateFrame("Frame")
local sellTicker, passesLeft, earned = nil, 0, 0
local banner

local function stopSelling()
	if sellTicker then sellTicker:Cancel() end
	sellTicker = nil
	if banner then banner:Hide() end
	sellEvents:UnregisterEvent("ITEM_LOCKED")
	sellEvents:UnregisterEvent("UI_ERROR_MESSAGE")
end

local function sellPass()
	local firstPass = passesLeft == SELL_PASSES
	local sold = 0
	for bag = 0, 5 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local link = C_Container.GetContainerItemLink(bag, slot)
			if link then
				local _, _, quality, _, _, _, _, _, _, _, price, classID = C_Item.GetItemInfo(link)
				local itemID = GetItemInfoFromHyperlink(link)
				if itemID and exclusions[itemID] then
					if quality == 0 then
						quality, price = nil, 0
					elseif quality == 1 then
						quality = 0
					end
				end
				-- Unbound grey gear can be kept for the auction house
				if quality == 0 and db.sellNoGreyGear and (classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor)
					and not C_Item.IsBound(ItemLocation:CreateFromBagAndSlot(bag, slot)) then
					quality = nil
				end
				if quality == 0 and price ~= 0 then
					sold = sold + 1
					if not MerchantFrame:IsShown() then return stopSelling() end
					local count = C_Container.GetContainerItemInfo(bag, slot).stackCount
					C_Container.UseContainerItem(bag, slot)
					if firstPass then earned = earned + price * count end
				end
			end
		end
	end
	if sold == 0 or passesLeft == 1 then
		stopSelling()
		if earned > 0 and db.sellSummary then say("Sold junk for " .. C_CurrencyInfo.GetCoinText(earned) .. ".") end
	end
	passesLeft = passesLeft - 1
end

local function makeBanner()
	banner = CreateFrame("Frame", nil, MerchantFrame)
	banner:SetPoint("BOTTOMLEFT", 4, 4)
	banner:SetSize(160, 22)
	banner:SetToplevel(true)
	banner:Hide()
	local bg = banner:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.1, 0.1, 0.1, 1)
	local text = banner:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	text:SetAllPoints()
	text:SetText("SELLING JUNK")
end

sellEvents:SetScript("OnEvent", function(_, event, _, message)
	if event == "MERCHANT_SHOW" then
		if not db.sellJunk then return end
		sellEvents:RegisterEvent("UI_ERROR_MESSAGE")
		earned = 0
		if IsShiftKeyDown() then return end
		if sellTicker then sellTicker:Cancel() end
		if not banner then makeBanner() end
		passesLeft = SELL_PASSES
		sellTicker = C_Timer.NewTicker(0.2, sellPass, SELL_PASSES)
		sellEvents:RegisterEvent("ITEM_LOCKED")
	elseif event == "ITEM_LOCKED" then
		banner:Show()
		sellEvents:UnregisterEvent("ITEM_LOCKED")
	elseif event == "MERCHANT_CLOSED" then
		stopSelling()
	elseif event == "UI_ERROR_MESSAGE" then
		if message == ERR_VENDOR_DOESNT_BUY or message == ERR_TOO_MUCH_GOLD then stopSelling() end
	end
end)
sellEvents:RegisterEvent("MERCHANT_SHOW")
sellEvents:RegisterEvent("MERCHANT_CLOSED")

-- Blizzard's own sell-junk button would do the same job
if MerchantSellAllJunkButton then
	MerchantSellAllJunkButton:HookScript("OnShow", function(self)
		if db and db.sellJunk then self:Hide() end
	end)
end

-- Item IDs in item tooltips while the Automation settings page is open, for the exclusions list
TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
	if tooltip ~= GameTooltip or not Addon.Automation.showItemIDs then return end
	local _, link = tooltip:GetItem()
	local itemID = link and GetItemInfoFromHyperlink(link)
	if itemID then tooltip:AddLine("Item ID: " .. itemID) end
end)

----------------------------------------------------------------------------

local events = CreateFrame("Frame")
for _, event in ipairs({ "QUEST_DETAIL", "QUEST_ACCEPT_CONFIRM", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING",
	"QUEST_AUTOCOMPLETE", "QUEST_FINISHED", "GOSSIP_SHOW", "MERCHANT_SHOW", "PARTY_INVITE_REQUEST" }) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, arg1)
	if not db then return end
	if event == "PARTY_INVITE_REQUEST" then
		if db.partyFriends then onPartyInvite(arg1) end
		return
	end
	if event == "MERCHANT_SHOW" then
		if db.repair then repair() end
		return
	end
	if event == "GOSSIP_SHOW" and db.gossip then onGossip() end
	if db.quests then onQuestEvent(event, arg1) end
end)

function Addon.InitAutomation(ns)
	db = ns
	db.guildRepair, db.partyGuild = nil, nil -- names from the first version of this file
	parseExclusions()
end
