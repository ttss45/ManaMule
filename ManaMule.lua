-- ManaMule: a mage food/water trade helper.
--
-- 1. When a trade window opens on a mage, it puts conjured water and/or food in the trade,
--    based on the trade partner's class (the same rules ForeverConsumables uses by default).
-- 2. It counts the conjured water and food you hand over in trades that actually complete,
--    per player, and shows "Fed by you:  120 water, 40 food (7 trades)" in that player's tooltip.
local ADDON_NAME, ns = ...

local _, PLAYER_CLASS = UnitClass("player")
local IS_MAGE = PLAYER_CLASS == "MAGE"

local BLUE = { 0.25, 0.78, 0.92 }
local PREFIX = "|cff40c7ebManaMule|r: "

-- How much each class gets per trade. Conjured water and food stack to 20; a trade has 6 slots.
local CLASS_RULES = {
    PRIEST  = { water = 60, food = 20 },
    MAGE    = { water = 40, food = 20 },
    WARLOCK = { water = 40, food = 20 },
    DRUID   = { water = 40, food = 20 },
    PALADIN = { water = 40, food = 20 },
    SHAMAN  = { water = 40, food = 20 },
    HUNTER  = { water = 20, food = 40 },
    WARRIOR = { water = 0,  food = 40 },
    ROGUE   = { water = 0,  food = 40 },
}

-- Conjured items, best rank last.
local WATER_RANKS = { 5350, 2288, 2136, 3772, 8077, 8078, 8079 }
local FOOD_RANKS  = { 5349, 1113, 1114, 1487, 8075, 8076, 22895 }

local KIND = {} -- [itemID] = "water" | "food"
for _, id in ipairs(WATER_RANKS) do KIND[id] = "water" end
for _, id in ipairs(FOOD_RANKS) do KIND[id] = "food" end

local function print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

-- Midnight-era clients can hand addons "secret" values. Never store or compare them.
local function safe(v)
    if v == nil then return false end
    if issecretvalue and issecretvalue(v) then return false end
    return true
end

local function number(n)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

local function plural(n, one, many)
    return number(n) .. " " .. (n == 1 and one or many)
end

---------------------------------------------------------------------------------------------------
-- Saved data: ManaMuleDB.players[key] = { name, class, water, food, trades, last }
-- key is the player's GUID ("Player-...") when the game shows it, otherwise "name:<lowercase name>".
---------------------------------------------------------------------------------------------------
local function db()
    ManaMuleDB = type(ManaMuleDB) == "table" and ManaMuleDB or {}
    ManaMuleDB.players = type(ManaMuleDB.players) == "table" and ManaMuleDB.players or {}
    return ManaMuleDB
end

---------------------------------------------------------------------------------------------------
-- Names. WoW Forever characters are "First Last"; some APIs only give the first part, and names
-- from other realms carry "-Realm". Compare leniently, the way ForeverConsumables does.
---------------------------------------------------------------------------------------------------
local function cleanName(name)
    if not safe(name) or type(name) ~= "string" then return nil end
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    name = name:match("^%s*(.-)%s*$")
    name = name:match("^([^%-]+)") or name
    return name ~= "" and name or nil
end

local function firstPart(name)
    return name and (name:match("^(%S+)") or name)
end

local function sameName(a, b)
    a, b = cleanName(a), cleanName(b)
    if not a or not b then return false end
    if a:lower() == b:lower() then return true end
    -- "Jaina" matches "Jaina Proudmoore", but two different full names never match.
    local aShort, bShort = not a:find("%s"), not b:find("%s")
    return (aShort or bShort) and firstPart(a):lower() == firstPart(b):lower()
end

local function unitName(unit)
    local ok, name = pcall(GetUnitName, unit, true)
    if ok and safe(name) and name and name ~= "" then return name end
    ok, name = pcall(UnitName, unit)
    if ok and safe(name) and name and name ~= "" then return name end
end

local function unitGUID(unit)
    local ok, guid = pcall(UnitGUID, unit)
    if ok and safe(guid) and type(guid) == "string" and guid:find("^Player%-") then return guid end
end

---------------------------------------------------------------------------------------------------
-- Who is the trade partner?
---------------------------------------------------------------------------------------------------
local CLASS_FROM_NAME = {} -- localized class name -> token, e.g. "Priester" -> "PRIEST"
for token, male in pairs(LOCALIZED_CLASS_NAMES_MALE or {}) do CLASS_FROM_NAME[male:lower()] = token end
for token, female in pairs(LOCALIZED_CLASS_NAMES_FEMALE or {}) do CLASS_FROM_NAME[female:lower()] = token end

local function classToken(token, localized)
    if safe(token) and type(token) == "string" and CLASS_RULES[token:upper()] then return token:upper() end
    if safe(localized) and type(localized) == "string" then return CLASS_FROM_NAME[localized:lower()] end
end

local function tradeFrameName()
    local fs = TradeFrameRecipientNameText
    return fs and fs.GetText and cleanName(fs:GetText())
end

local PARTNER_UNITS = { "npc", "trade", "target", "mouseover", "focus" }
for i = 1, 4 do PARTNER_UNITS[#PARTNER_UNITS + 1] = "party" .. i end
for i = 1, 40 do PARTNER_UNITS[#PARTNER_UNITS + 1] = "raid" .. i end

-- Returns { name, guid, class }; any of them may be nil if the game doesn't tell us.
local function findPartner()
    local name = tradeFrameName()
    local partner = { name = name }

    for _, unit in ipairs(PARTNER_UNITS) do
        -- Without a name from the trade frame, only the trade units themselves can be trusted.
        local usable = name or unit == "npc" or unit == "trade"
        if usable and UnitExists(unit) and UnitIsPlayer(unit) then
            local uName = unitName(unit)
            if uName and (not name or sameName(uName, name)) then
                local _, token = UnitClass(unit)
                partner.name = cleanName(name or uName)
                partner.guid = unitGUID(unit)
                partner.class = classToken(token)
                if partner.class then return partner end
            end
        end
    end
    if not name then return partner end

    -- Not in sight or in the group: try the guild roster and the friends list.
    if GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, GetNumGuildMembers() or 0 do
            local gName, _, _, _, gClass, _, _, _, _, _, gToken = GetGuildRosterInfo(i)
            if gName and sameName(gName, name) then
                partner.class = classToken(gToken, gClass)
                if partner.class then return partner end
            end
        end
    end
    if C_FriendList and C_FriendList.GetNumFriends then
        for i = 1, C_FriendList.GetNumFriends() or 0 do
            local info = C_FriendList.GetFriendInfoByIndex(i)
            if info and info.name and sameName(info.name, name) then
                partner.class = classToken(nil, info.className)
                if partner.class then return partner end
            end
        end
    end

    -- Someone we've fed before: their class is saved.
    for key, rec in pairs(db().players) do
        if rec.name and sameName(rec.name, name) and rec.class then
            partner.class = rec.class
            partner.guid = partner.guid or (key:find("^Player%-") and key) or nil
            return partner
        end
    end
    return partner
end

---------------------------------------------------------------------------------------------------
-- Filling the trade
---------------------------------------------------------------------------------------------------
local function bagSlots(bag)
    return C_Container.GetContainerNumSlots(bag) or 0
end

-- Free stacks of one item in the bags, biggest first.
local function stacksOf(itemID)
    local out = {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, bagSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked then
                out[#out + 1] = { bag = bag, slot = slot, count = info.stackCount or 1 }
            end
        end
    end
    table.sort(out, function(a, b) return a.count > b.count end)
    return out
end

local function freeTradeSlot(from)
    for slot = from, 6 do
        if not GetTradePlayerItemLink(slot) then return slot end
    end
end

-- Puts up to `wanted` of the given ranks (best first) into the trade. Returns how many went in
-- and the next trade slot to try.
local function place(ranks, wanted, tradeSlot)
    local placed = 0
    for r = #ranks, 1, -1 do
        for _, stack in ipairs(stacksOf(ranks[r])) do
            local left = wanted - placed
            if left <= 0 then return placed, tradeSlot end
            tradeSlot = freeTradeSlot(tradeSlot)
            if not tradeSlot then return placed, 7 end

            local take = math.min(left, stack.count)
            ClearCursor()
            if take < stack.count then
                C_Container.SplitContainerItem(stack.bag, stack.slot, take)
            else
                C_Container.PickupContainerItem(stack.bag, stack.slot)
            end
            if pcall(ClickTradeButton, tradeSlot) then
                placed = placed + take
                tradeSlot = tradeSlot + 1
            else
                ClearCursor()
            end
        end
    end
    return placed, tradeSlot
end

local function fill(partner)
    local rule = CLASS_RULES[partner.class]
    if not rule or (rule.water <= 0 and rule.food <= 0) then return end

    local slot = 1
    local water, food = 0, 0
    if rule.water > 0 then water, slot = place(WATER_RANKS, rule.water, slot) end
    if rule.food > 0 and slot <= 6 then food, slot = place(FOOD_RANKS, rule.food, slot) end
    ClearCursor()

    local who = partner.name or "?"
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[partner.class]
    if color then who = color:WrapTextInColorCode(who) end
    print(("%s: %d water, %d food."):format(who, water, food))
    if water < rule.water or food < rule.food then
        print(("Not enough conjured supplies (wanted %d water, %d food)."):format(rule.water, rule.food))
    end
end

---------------------------------------------------------------------------------------------------
-- Counting: what's in my side of the trade right now, saved only when the trade completes.
---------------------------------------------------------------------------------------------------
local trade -- { serial, partner, water, food } for the trade in progress (or just closed)
local serial = 0

local function snapshot()
    if not trade then return end
    local water, food = 0, 0
    for slot = 1, 6 do
        local link = GetTradePlayerItemLink(slot)
        local id = safe(link) and link and tonumber(link:match("item:(%d+)"))
        local kind = id and KIND[id]
        if kind then
            local _, _, quantity = GetTradePlayerItemInfo(slot)
            quantity = safe(quantity) and tonumber(quantity) or 0
            if kind == "water" then water = water + quantity else food = food + quantity end
        end
    end
    trade.water, trade.food = water, food
end

-- Finds the player's record, merging a name-only record into the GUID record when we learn it.
local function recordFor(partner)
    local players = db().players
    local nameKey = partner.name and ("name:" .. partner.name:lower())
    if not partner.guid then
        if not nameKey then return nil end
        for key, rec in pairs(players) do
            if key:find("^Player%-") and rec.name and sameName(rec.name, partner.name) then return rec end
        end
        players[nameKey] = players[nameKey] or { water = 0, food = 0, trades = 0 }
        return players[nameKey]
    end
    local rec = players[partner.guid] or { water = 0, food = 0, trades = 0 }
    players[partner.guid] = rec
    local old = nameKey and players[nameKey]
    if old then
        rec.water, rec.food = rec.water + (old.water or 0), rec.food + (old.food or 0)
        rec.trades = rec.trades + (old.trades or 0)
        players[nameKey] = nil
    end
    return rec
end

local function tradeCompleted()
    local t = trade
    trade = nil
    if not t or (t.water + t.food) <= 0 then return end
    local rec = recordFor(t.partner)
    if not rec then return end
    rec.name = t.partner.name or rec.name
    rec.class = t.partner.class or rec.class
    rec.water = rec.water + t.water
    rec.food = rec.food + t.food
    rec.trades = rec.trades + 1
    rec.last = time()
    print(("Counted %d water, %d food for %s. Total: %s water, %s food over %s."):format(t.water, t.food,
        rec.name or "?", number(rec.water), number(rec.food), plural(rec.trades, "trade", "trades")))
end

---------------------------------------------------------------------------------------------------
-- Trade events
---------------------------------------------------------------------------------------------------
local RETRY = { 0.1, 0.2, 0.35, 0.55, 0.8, 1.2 } -- class info can show up a moment after the trade

local function onTradeShow()
    serial = serial + 1
    local mine = serial
    trade = { serial = mine, partner = { name = tradeFrameName() }, water = 0, food = 0 }
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end

    local attempt = 0
    local function try()
        if not trade or trade.serial ~= mine or not TradeFrame or not TradeFrame:IsShown() then return end
        attempt = attempt + 1
        local partner = findPartner()
        if partner.name then trade.partner = partner end
        if partner.class then
            if IS_MAGE and not InCombatLockdown() then fill(partner) end
        elseif RETRY[attempt] then
            C_Timer.After(RETRY[attempt], try)
        elseif IS_MAGE then
            print(("Couldn't tell %s's class, so the trade wasn't filled."):format(partner.name or "the trade partner"))
        end
    end
    try()
end

local function isTradeComplete(messageType, message)
    if safe(messageType) and LE_GAME_ERR_TRADE_COMPLETE and messageType == LE_GAME_ERR_TRADE_COMPLETE then
        return true
    end
    return safe(message) and ERR_TRADE_COMPLETE and message == ERR_TRADE_COMPLETE
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "TRADE_SHOW" then
        onTradeShow()
    elseif event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
        if not trade or not TradeFrame or not TradeFrame:IsShown() then return end
        if not trade.partner.class then
            local partner = findPartner()
            if partner.name then trade.partner = partner end
        end
        -- Once I've accepted, my items can't change without the game resetting my accept, so the
        -- snapshot is frozen (see the AcceptTrade hook below): the trade slots emptying out as the
        -- trade completes must not count as me taking the items back.
        if event == "TRADE_ACCEPT_UPDATE" then
            local playerAccepted = ...
            if not (safe(playerAccepted) and (playerAccepted == 1 or playerAccepted == true)) then
                trade.frozen = false -- my accept was reset; items may change again
            end
        end
        if not trade.frozen then snapshot() end
    elseif event == "TRADE_CLOSED" then
        -- "Trade complete" can arrive just before or just after the window closes; keep the last
        -- snapshot a moment so either order works, then forget it.
        local t = trade
        if t then
            C_Timer.After(3, function() if trade == t then trade = nil end end)
        end
    elseif event == "UI_INFO_MESSAGE" then
        if isTradeComplete(...) then tradeCompleted() end
    elseif event == "PLAYER_LOGIN" then
        db().debug = nil -- left over from a temporary tooltip recorder in an unreleased build
    end
end)
for _, event in ipairs({ "PLAYER_LOGIN", "TRADE_SHOW", "TRADE_CLOSED", "TRADE_PLAYER_ITEM_CHANGED",
                         "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE" }) do
    frame:RegisterEvent(event)
end

-- Freeze the snapshot the moment I click Trade. If the other player accepted first, my click
-- completes the trade at once and the game may never send an "I accepted" update, so waiting
-- for TRADE_ACCEPT_UPDATE would read the slots after they've already been emptied.
hooksecurefunc("AcceptTrade", function()
    if trade and not trade.frozen and TradeFrame and TradeFrame:IsShown() then
        snapshot()
        trade.frozen = true
    end
end)

---------------------------------------------------------------------------------------------------
-- Tooltip: "Fed by you:  120 water, 40 food (7 trades)"
---------------------------------------------------------------------------------------------------
local function lookup(guid, name)
    local players = ManaMuleDB and ManaMuleDB.players
    if not players then return nil end
    if guid and players[guid] then return players[guid] end
    if not name then return nil end
    local byName = players["name:" .. name:lower()]
    if byName then return byName end
    -- A GUID record whose GUID we can't see right now (e.g. hidden in an instance).
    if not guid then
        for key, rec in pairs(players) do
            if key:find("^Player%-") and rec.name and sameName(rec.name, name) then return rec end
        end
    end
end

local function statsText(rec)
    return ("%s water, %s food (%s)"):format(number(rec.water), number(rec.food),
        plural(rec.trades, "trade", "trades"))
end

-- The line is added right away, in the same pass that builds the tooltip. Player tooltips are
-- rebuilt continually while hovered; adding the line a frame later (as TooltipCursor does for mobs,
-- to land after Questie) left every rebuild one frame without it, so the tooltip flickered between
-- two sizes. Questie adds nothing to player tooltips, so there's nothing to wait for here.
-- "added" makes sure the line goes in once per build even if the post-call runs twice.
--
-- Hovering a raid frame, the game first builds the tooltip with the unit hidden (a secret value),
-- then rebuilds it for "mouseover" a moment later. Skipping the first build made the tooltip jump
-- from short to tall on every hover, so when the unit is hidden we go by the GUID in the tooltip
-- data or, failing that, the name on the tooltip's first line.
local added = false

local function addLine(tooltip, data)
    if added then return end
    local guid = data and safe(data.guid) and type(data.guid) == "string" and data.guid or nil
    local name
    local _, unit = tooltip:GetUnit()
    if safe(unit) and unit then
        local isPlayer = UnitIsPlayer(unit)
        if safe(isPlayer) and not isPlayer then return end
        guid = guid or unitGUID(unit)
        name = cleanName(unitName(unit))
    end
    if guid and not guid:find("^Player%-") then return end -- an NPC, pet, etc.
    if not guid and not name then
        local first = _G[tooltip:GetName() .. "TextLeft1"]
        name = first and cleanName(first:GetText())
    end
    local rec = lookup(guid, name)
    if not rec or (rec.water + rec.food) <= 0 then return end
    added = true
    tooltip:AddDoubleLine("Fed by you:", statsText(rec), BLUE[1], BLUE[2], BLUE[3], 1, 1, 1)
    tooltip:Show() -- resize to fit the new line
end

GameTooltip:HookScript("OnTooltipCleared", function() added = false end)

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip, data)
        if tooltip ~= GameTooltip then return end
        local ok, err = pcall(addLine, tooltip, data)
        if not ok then geterrorhandler()(err) end
    end)
end

---------------------------------------------------------------------------------------------------
-- /mule: totals and the top 10 players you've fed.
---------------------------------------------------------------------------------------------------
SLASH_MANAMULE1 = "/mule"
SLASH_MANAMULE2 = "/manamule"
SlashCmdList.MANAMULE = function()
    local list, water, food, trades = {}, 0, 0, 0
    for _, rec in pairs(db().players) do
        list[#list + 1] = rec
        water, food, trades = water + rec.water, food + rec.food, trades + rec.trades
    end
    print(("You've given %s water and %s food to %s in %s."):format(number(water), number(food),
        plural(#list, "player", "players"), plural(trades, "trade", "trades")))
    table.sort(list, function(a, b) return a.water + a.food > b.water + b.food end)
    for i = 1, math.min(10, #list) do
        local rec = list[i]
        local who = rec.name or "?"
        local color = rec.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[rec.class]
        if color then who = color:WrapTextInColorCode(who) end
        print(("%d. %s: %s"):format(i, who, statsText(rec)))
    end
end
