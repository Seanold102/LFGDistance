-- LFGDistance: adds each player's zone and an estimated travel time to the
-- selected dungeon in the Group Finder search entry tooltip.

local ADDON, ns = ...
local C = ns.Config

-- Defaults are the Data.lua values, captured before saved settings apply.
ns.Defaults = {}
for k, v in pairs(C) do ns.Defaults[k] = v end

local PREFIX = "|cff33ccffLFGDistance:|r "
local GOLD, GREEN, YELLOW, RED, GREY = "|cffffd100", "|cff20ff20", "|cffffff00", "|cffff3030", "|cff9d9d9d"

local FP_NEUTRAL  = Enum.FlightPathFaction and Enum.FlightPathFaction.Neutral  or 0
local FP_HORDE    = Enum.FlightPathFaction and Enum.FlightPathFaction.Horde    or 1
local FP_ALLIANCE = Enum.FlightPathFaction and Enum.FlightPathFaction.Alliance or 2

local db                 -- saved settings, set on ADDON_LOADED
local index              -- map data, built on first use
local routeCache = {}    -- "from|to|faction|speed" -> minutes, modes
local whoCache = {}      -- player name -> { area = zone, time = GetTime() }
local WHO_TTL = 300
local pendingWho         -- name we sent a /who for

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

local function Print(msg) print(PREFIX .. msg) end

-- Values can be secret while the chat messaging lockdown is active.
-- Secret values can be displayed but not compared, so treat them as unknown.
local function Usable(v)
    if v == nil then return false end
    if issecretvalue and issecretvalue(v) then return false end
    return true
end

local function Norm(s)
    if type(s) ~= "string" then return "" end
    s = s:lower():gsub("[%-:,%.]", " "):gsub("%s+", " ")
    return (s:gsub("^ ", ""):gsub(" $", ""))
end

local function ShortName(name)
    return (name:gsub("%-.*$", ""))
end

local function WorldPos(mapID, x, y)
    local ok, continentID, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x or 0.5, y or 0.5))
    if ok and continentID and pos then
        local wx, wy = pos:GetXY()
        return { c = continentID, x = wx, y = wy }
    end
end

local function Dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-------------------------------------------------------------------------------
-- Map index: zones, flight masters, dungeon entrances, transports
-------------------------------------------------------------------------------

local function BuildIndex()
    local idx = { zones = {}, numZones = 0, taxi = {}, dungeons = {}, transports = {}, gameEntrances = 0, missingZones = {} }

    local worldID = C_Map.GetFallbackWorldMapID and C_Map.GetFallbackWorldMapID()
    local continents = worldID and C_Map.GetMapChildrenInfo(worldID, Enum.UIMapType.Continent, true) or {}

    for _, cont in ipairs(continents) do
        for _, z in ipairs(C_Map.GetMapChildrenInfo(cont.mapID, Enum.UIMapType.Zone, true) or {}) do
            local key = Norm(z.name)
            if not idx.zones[key] then
                local p = WorldPos(z.mapID)
                if p then
                    p.mapID, p.name = z.mapID, z.name
                    idx.zones[key] = p
                    idx.numZones = idx.numZones + 1
                end
            end
        end
        if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then
            for _, n in ipairs(C_TaxiMap.GetTaxiNodesForMap(cont.mapID) or {}) do
                local px, py = n.position:GetXY()
                local p = WorldPos(cont.mapID, px, py)
                if p then
                    p.faction, p.name = n.faction, n.name
                    table.insert(idx.taxi, p)
                end
            end
        end
    end

    -- Dungeon entrances from the game, if the client exposes them.
    if C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap then
        for _, z in pairs(idx.zones) do
            local ok, list = pcall(C_EncounterJournal.GetDungeonEntrancesForMap, z.mapID)
            if ok and type(list) == "table" then
                for _, e in ipairs(list) do
                    local px, py = e.position:GetXY()
                    local p = WorldPos(z.mapID, px, py)
                    if p then
                        p.zoneName = z.name
                        table.insert(idx.dungeons, { key = Norm(e.name), point = p, source = 1 })
                        idx.gameEntrances = idx.gameEntrances + 1
                    end
                end
            end
        end
    end

    -- Fallback entrances from Data.lua.
    for _, d in ipairs(ns.Dungeons) do
        local z = idx.zones[Norm(d.zone)]
        local p = z and WorldPos(z.mapID, d.x, d.y)
        if p then
            p.zoneName = z.name
            for _, n in ipairs(d.names) do
                table.insert(idx.dungeons, { key = Norm(n), point = p, source = 2 })
            end
        else
            idx.missingZones[d.zone] = true
        end
    end
    -- Game data first, then longer (more specific) names first.
    table.sort(idx.dungeons, function(a, b)
        if a.source ~= b.source then return a.source < b.source end
        return #a.key > #b.key
    end)

    -- Transports.
    local function Stop(s)
        local z = idx.zones[Norm(s[1])]
        if not z then idx.missingZones[s[1]] = true return nil end
        return WorldPos(z.mapID, s[2], s[3])
    end
    for _, t in ipairs(ns.Transports) do
        local a, b = Stop(t.a), Stop(t.b)
        if a and b then
            table.insert(idx.transports, { a = a, b = b, faction = t.faction, oneway = t.oneway, kind = t.kind or "boat" })
        end
    end

    return idx
end

local function GetIndex()
    if not index then index = BuildIndex() end
    return index
end

local function FindDungeon(name)
    local n = Norm(name)
    if n == "" then return nil end
    for _, d in ipairs(GetIndex().dungeons) do
        if n:find(d.key, 1, true) or (#n >= 5 and d.key:find(n, 1, true)) then
            return d
        end
    end
end

-- A player's reported area: a zone, or a dungeon if they are inside one.
local function FindLocation(area)
    local z = GetIndex().zones[Norm(area)]
    if z then return z end
    local d = FindDungeon(area)
    return d and d.point
end

-------------------------------------------------------------------------------
-- Routing: shortest time over running, flight paths and transports
-------------------------------------------------------------------------------

local MODE_LABEL = { flight = "flight", boat = "boat", zeppelin = "zeppelin", tram = "tram" }

local function Route(from, to, faction, level)
    local speed = (level and level >= C.MOUNT_LEVEL) and C.MOUNT_SPEED or C.RUN_SPEED
    local key = string.format("%s:%.0f,%.0f|%s:%.0f,%.0f|%s|%s", from.c, from.x, from.y, to.c, to.x, to.y, faction, speed)
    local hit = routeCache[key]
    if hit then return hit[1], hit[2] end

    local idx = GetIndex()
    local myFP = (faction == "Horde") and FP_HORDE or FP_ALLIANCE

    local nodes = { { p = from }, { p = to } }
    for _, t in ipairs(C.USE_FLIGHT and idx.taxi or {}) do
        if t.faction == FP_NEUTRAL or t.faction == myFP then
            table.insert(nodes, { p = t, taxi = true })
        end
    end
    local out = {}
    for _, tr in ipairs(idx.transports) do
        if tr.faction == "Neutral" or tr.faction == faction then
            local legCost = (tr.kind == "tram") and C.TRAM_MIN or C.BOAT_MIN
            table.insert(nodes, { p = tr.a }); local ia = #nodes
            table.insert(nodes, { p = tr.b }); local ib = #nodes
            out[ia] = out[ia] or {}; table.insert(out[ia], { to = ib, cost = legCost, kind = tr.kind })
            if not tr.oneway then
                out[ib] = out[ib] or {}; table.insert(out[ib], { to = ia, cost = legCost, kind = tr.kind })
            end
        end
    end

    local n = #nodes
    local dist, prev, mode, done = {}, {}, {}, {}
    for i = 1, n do dist[i] = math.huge end
    dist[1] = 0

    local function Relax(u, v, cost, m)
        local d = dist[u] + cost
        if d < dist[v] then dist[v], prev[v], mode[v] = d, u, m end
    end

    while true do
        local u, best = nil, math.huge
        for i = 1, n do
            if not done[i] and dist[i] < best then u, best = i, dist[i] end
        end
        if not u or u == 2 then break end
        done[u] = true
        local pu = nodes[u].p
        for v = 1, n do
            if not done[v] then
                local pv = nodes[v].p
                if pu.c == pv.c then
                    local d = Dist(pu, pv)
                    Relax(u, v, d * C.GROUND_DETOUR / speed / 60, "ground")
                    if nodes[u].taxi and nodes[v].taxi then
                        Relax(u, v, C.FLIGHT_OVERHEAD_MIN + d * C.FLIGHT_DETOUR / C.FLIGHT_SPEED / 60, "flight")
                    end
                end
            end
        end
        for _, e in ipairs(out[u] or {}) do
            if not done[e.to] then Relax(u, e.to, e.cost, e.kind) end
        end
    end

    -- Collect the modes used, in travel order.
    local modes, seen, v = {}, {}, 2
    while prev[v] do
        local label = MODE_LABEL[mode[v]]
        if label and not seen[label] then seen[label] = true; table.insert(modes, 1, label) end
        v = prev[v]
    end

    routeCache[key] = { dist[2], modes }
    return dist[2], modes
end

-------------------------------------------------------------------------------
-- Tooltip content
-------------------------------------------------------------------------------

local function Rating(minutes)
    if minutes == math.huge then return RED .. "Unreachable|r" end
    if minutes <= C.NEAR_MIN then return GREEN .. "Near|r" end
    if minutes <= C.MEDIUM_MIN then return YELLOW .. "Medium|r" end
    return RED .. "Far|r"
end

local function TimeText(minutes, modes)
    if minutes == math.huge then return "" end
    local t = minutes < 1 and "<1 min" or string.format("~%d min", math.floor(minutes + 0.5))
    if C.SHOW_MODES and #modes > 0 then t = t .. " (" .. table.concat(modes, ", ") .. ")" end
    return t
end

-- The dungeon the user cares about: the listing's activity that matches the
-- Activity dropdown, or the listing's first activity.
local function TargetActivityName(info)
    local ids = info.activityIDs
    if type(ids) ~= "table" or #ids == 0 then return nil end
    local chosen = ids[1]
    local dd = LFGBrowseFrame and LFGBrowseFrame.ActivityDropdown
    local selected = dd and dd.selectedValues
    if type(selected) == "table" and #selected > 0 then
        for _, id in ipairs(ids) do
            if tContains(selected, id) then chosen = id break end
        end
    end
    local a = C_LFGList.GetActivityInfoTable(chosen)
    return a and a.fullName
end

local function PlayerArea(p)
    if not p then return nil end
    if Usable(p.areaName) and p.areaName ~= "" then return p.areaName end
    if Usable(p.name) then
        local w = whoCache[ShortName(p.name)]
        if w and GetTime() - w.time < WHO_TTL then return w.area, true end
    end
end

-- Returns a display line for one player, and their travel minutes.
local function PlayerLine(p, dungeon, faction, label)
    if not p then return nil end
    if (p.areaName ~= nil and not Usable(p.areaName)) then
        return GOLD .. label .. "|r " .. GREY .. "hidden right now|r", nil
    end
    local area, fromWho = PlayerArea(p)
    if not area then
        return GOLD .. label .. "|r " .. GREY .. "unknown (Alt-click to /who)|r", nil
    end
    local where = area .. (fromWho and GREY .. " (/who)|r" or "")
    local from = FindLocation(area)
    if not from or not dungeon then
        return GOLD .. label .. "|r " .. where, nil
    end
    local minutes, modes = Route(from, dungeon.point, faction, Usable(p.level) and p.level or nil)
    return GOLD .. label .. "|r " .. where .. "  " .. Rating(minutes) .. " " .. TimeText(minutes, modes), minutes
end

local function BuildLines(resultID)
    local info = C_LFGList.GetSearchResultInfo(resultID)
    if not info then return {} end

    local faction = UnitFactionGroup("player")
    if Usable(info.leaderFactionGroup) then
        faction = (info.leaderFactionGroup == 0) and "Horde" or "Alliance"
    end

    local lines = {}
    local actName = TargetActivityName(info)
    local dungeon = actName and FindDungeon(actName)
    if actName then
        table.insert(lines, GOLD .. "Travel to:|r " .. actName .. (dungeon and "" or GREY .. " (entrance unknown)|r"))
    end

    local numMembers = Usable(info.numMembers) and info.numMembers or 1
    if numMembers <= 1 then
        local line = PlayerLine(C_LFGList.GetSearchResultLeaderInfo(resultID), dungeon, faction, "Location:")
        if line then table.insert(lines, line) end
    elseif numMembers <= 5 then
        for i = 1, numMembers do
            local p = C_LFGList.GetSearchResultPlayerInfo(resultID, i)
            local label = (p and Usable(p.name)) and (ShortName(p.name) .. ":") or ("Member " .. i .. ":")
            local line = PlayerLine(p, dungeon, faction, label)
            if line then table.insert(lines, line) end
        end
    else
        local line = PlayerLine(C_LFGList.GetSearchResultLeaderInfo(resultID), dungeon, faction, "Leader:")
        if line then table.insert(lines, line) end
        local far, known = 0, 0
        for i = 1, math.min(numMembers, 40) do
            local _, minutes = PlayerLine(C_LFGList.GetSearchResultPlayerInfo(resultID, i), dungeon, faction, "")
            if minutes then
                known = known + 1
                if minutes > C.MEDIUM_MIN then far = far + 1 end
            end
        end
        if known > 0 then
            table.insert(lines, GOLD .. "Far away:|r " .. far .. " of " .. known .. " members")
        end
    end
    return lines
end

-------------------------------------------------------------------------------
-- Tooltip rendering
-------------------------------------------------------------------------------

local fontStrings = {}

local function Render(tt, lines)
    for _, fs in ipairs(fontStrings) do fs:Hide() end
    if #lines == 0 then return end

    local height, width = 0, 0
    for i, text in ipairs(lines) do
        local fs = fontStrings[i]
        if not fs then
            fs = tt:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            fs:SetJustifyH("LEFT")
            fontStrings[i] = fs
        end
        fs:SetText(text)
        fs:ClearAllPoints()
        fs:Show()
        height = height + fs:GetStringHeight() + 2
        width = math.max(width, fs:GetStringWidth())
    end

    -- Stack the lines upward from the bottom edge, then grow the tooltip.
    for i = #lines, 1, -1 do
        if i == #lines then
            fontStrings[i]:SetPoint("BOTTOMLEFT", tt, "BOTTOMLEFT", 11, 10)
        else
            fontStrings[i]:SetPoint("BOTTOMLEFT", fontStrings[i + 1], "TOPLEFT", 0, 2)
        end
    end
    tt:SetHeight(tt:GetHeight() + height + 8)
    if width + 22 > tt:GetWidth() then tt:SetWidth(width + 22) end
end

local function OnTooltipShown(tt, resultID)
    local ok, err = pcall(function() Render(tt, BuildLines(resultID)) end)
    if not ok then
        for _, fs in ipairs(fontStrings) do fs:Hide() end
        if db and db.debug then Print("tooltip error: " .. tostring(err)) end
    end
end

-------------------------------------------------------------------------------
-- /who fallback: Alt-click a listing to look up the leader's zone.
-- SendWho needs a hardware event, so it can only run from a click.
-------------------------------------------------------------------------------

local function OnEntryClick(entry, button)
    if button ~= "LeftButton" or not IsAltKeyDown() or not entry.resultID then return end
    local leader = C_LFGList.GetSearchResultLeaderInfo(entry.resultID)
    if not leader or not Usable(leader.name) then return end
    pendingWho = ShortName(leader.name)
    C_FriendList.SendWho('n-"' .. pendingWho .. '"')
    Print("Looking up " .. pendingWho .. "...")
end

local function HookEntry(frame)
    if frame and not frame.lfgdHooked and frame.HookScript then
        frame:HookScript("OnClick", OnEntryClick)
        frame.lfgdHooked = true
    end
end

local function StoreWho(name, area)
    if not pendingWho or not Usable(name) or not Usable(area) then return end
    if ShortName(name) == pendingWho and area ~= "" then
        whoCache[pendingWho] = { area = area, time = GetTime() }
        Print(pendingWho .. " is in " .. area .. ". Hover the listing again.")
        pendingWho = nil
    end
end

-------------------------------------------------------------------------------
-- Setup
-------------------------------------------------------------------------------

local function OnGroupFinderLoaded()
    if type(LFGBrowseSearchEntryTooltip_UpdateAndShow) ~= "function" then
        Print("Group Finder tooltip function not found. The addon is inactive.")
        return
    end
    hooksecurefunc("LFGBrowseSearchEntryTooltip_UpdateAndShow", OnTooltipShown)

    local box = LFGBrowseFrame and LFGBrowseFrame.ScrollBox
    if box and ScrollUtil and ScrollUtil.AddAcquiredFrameCallback then
        box:ForEachFrame(function(frame) HookEntry(frame) end)
        ScrollUtil.AddAcquiredFrameCallback(box, function(_, frame) HookEntry(frame) end, ADDON, false)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("WHO_LIST_UPDATE")
events:RegisterEvent("CHAT_MSG_SYSTEM")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        LFGDistanceDB = LFGDistanceDB or {}
        db = LFGDistanceDB
        db.settings = db.settings or {}
        for k, v in pairs(db.settings) do
            if ns.Defaults[k] ~= nil and type(v) == type(ns.Defaults[k]) then C[k] = v end
        end
        if ns.SetupOptions then ns.SetupOptions(db.settings) end
        EventUtil.ContinueOnAddOnLoaded("Blizzard_GroupFinder_VanillaStyle", OnGroupFinderLoaded)
    elseif event == "PLAYER_LOGIN" then
        if C.SHOW_LOGIN then ns.PrintWelcome() end
    elseif event == "WHO_LIST_UPDATE" and pendingWho then
        for i = 1, C_FriendList.GetNumWhoResults() or 0 do
            local w = C_FriendList.GetWhoInfo(i)
            if w then StoreWho(w.fullName, w.area) end
        end
    elseif event == "CHAT_MSG_SYSTEM" and pendingWho and Usable(arg1) then
        -- One to three /who results arrive as system messages ending in " - Zone".
        if arg1:find(pendingWho, 1, true) then
            StoreWho(pendingWho, arg1:match(".* %- (.+)$"))
        end
    end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

local function CmdDump()
    if not C_LFGList.GetFilteredSearchResults then return end
    local _, results = C_LFGList.GetFilteredSearchResults()
    if not results or #results == 0 then
        Print("No search results. Open the Group Finder and search first.")
        return
    end
    for i = 1, math.min(#results, 8) do
        local id = results[i]
        local info = C_LFGList.GetSearchResultInfo(id)
        local leader = C_LFGList.GetSearchResultLeaderInfo(id)
        local name = leader and leader.name
        local area = leader and leader.areaName
        local act = info and TargetActivityName(info)
        local dungeon = act and FindDungeon(act)
        print(string.format("%d. name=%s areaName=%s activity=%s entrance=%s",
            i,
            Usable(name) and name or "<secret/nil>",
            area == nil and "<nil>" or (Usable(area) and ("'" .. area .. "'") or "<secret>"),
            act or "<nil>",
            dungeon and (dungeon.point.zoneName .. (dungeon.source == 1 and " [game]" or " [table]")) or "<no match>"))
    end
end

local function CmdStatus()
    index = nil
    wipe(routeCache)
    local idx = GetIndex()
    Print(string.format("zones=%d flightMasters=%d gameEntrances=%d transports=%d/%d",
        idx.numZones, #idx.taxi, idx.gameEntrances, #idx.transports, #ns.Transports))
    local missing = {}
    for z in pairs(idx.missingZones) do table.insert(missing, z) end
    if #missing > 0 then Print("Zone names not found: " .. table.concat(missing, ", ")) end
end

local function CmdTest(zone)
    local from = FindLocation(zone)
    if not from then Print("Unknown zone: " .. zone) return end
    local dd = LFGBrowseFrame and LFGBrowseFrame.ActivityDropdown
    local id = dd and dd.selectedValues and dd.selectedValues[1]
    local a = id and C_LFGList.GetActivityInfoTable(id)
    local dungeon = a and FindDungeon(a.fullName)
    if not dungeon then Print("Pick a dungeon in the Group Finder Activity dropdown first.") return end
    for _, lvl in ipairs({ 30, 40 }) do
        local m, modes = Route(from, dungeon.point, UnitFactionGroup("player"), lvl)
        Print(string.format("%s -> %s at level %d: %s %s", from.name or zone, a.fullName, lvl, Rating(m), TimeText(m, modes)))
    end
end

local function GetVersion()
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMeta and getMeta(ADDON, "Version")) or "?"
end

local function PrintHelp()
    print("  /lfgd dump - show raw zone data for the current search results")
    print("  /lfgd status - rebuild map data and show counts")
    print("  /lfgd test <zone> - estimate travel from a zone to the selected dungeon")
    print("  /lfgd config - open the settings page")
    print("  /lfgd debug - toggle error messages")
    print("  /lfgd help - show this list")
    print("  Alt-click a listing to /who its leader when the zone is unknown.")
end

function ns.PrintWelcome()
    Print("v" .. GetVersion() .. " loaded. Hover a Group Finder listing to see travel time.")
    PrintHelp()
end

SLASH_LFGDISTANCE1 = "/lfgd"
SlashCmdList.LFGDISTANCE = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "dump" then
        CmdDump()
    elseif cmd == "status" then
        CmdStatus()
    elseif cmd == "test" and rest ~= "" then
        CmdTest(rest)
    elseif cmd == "config" or cmd == "options" then
        if ns.OpenOptions then ns.OpenOptions() else Print("Settings page unavailable in this client.") end
    elseif cmd == "debug" then
        db.debug = not db.debug
        Print("debug " .. (db.debug and "on" or "off"))
    else
        PrintHelp()
    end
end

-- Called by Options.lua when a setting changes.
function ns.ClearCache() wipe(routeCache) end

-- Exposed for testing and for other addons.
ns.Route, ns.FindLocation, ns.FindDungeon, ns.GetIndex = Route, FindLocation, FindDungeon, GetIndex
