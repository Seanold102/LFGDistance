-- LFGDistance: static data and tuning values.
-- Zone names are enUS. Coordinates are 0-1 map positions on that zone's map.
-- Everything here is a fallback or a tuning knob. The addon prefers live game
-- data (zone maps, flight masters, dungeon entrances) when the client provides it.

local _, ns = ...

ns.Config = {
    -- Movement speeds in yards per second.
    RUN_SPEED      = 7.0,   -- on foot
    MOUNT_SPEED    = 11.2,  -- 60% mount, level 40+
    MOUNT_LEVEL    = 40,

    -- Flight paths. FLIGHT_SPEED is an estimate; check it with /lfgd test.
    USE_FLIGHT          = true,
    FLIGHT_SPEED        = 30.0,
    FLIGHT_DETOUR       = 1.20, -- flight routes curve around terrain
    FLIGHT_OVERHEAD_MIN = 0.5,  -- talking to the flight master, takeoff, landing

    -- Straight-line distance undercounts real paths over hills and around walls.
    GROUND_DETOUR = 1.35,

    -- Boats and zeppelins share one value. Minutes = average wait plus ride.
    BOAT_MIN = 5,
    TRAM_MIN = 2,

    -- Rating thresholds in minutes.
    NEAR_MIN   = 5,
    MEDIUM_MIN = 12,

    -- Display.
    SHOW_MODES = true,  -- "(flight, boat)" after the time
    SHOW_LOGIN = true,  -- version and command list in chat on login
}

-- Dungeon entrances. Used when the client does not return entrance pins.
-- names: lowercase strings matched against the Group Finder activity name.
ns.Dungeons = {
    -- Original dungeons
    { names = { "ragefire chasm" },                         zone = "Orgrimmar",            x = 0.52, y = 0.58 },
    { names = { "wailing caverns" },                        zone = "The Barrens",          x = 0.46, y = 0.36 },
    { names = { "deadmines" },                              zone = "Westfall",             x = 0.42, y = 0.72 },
    { names = { "shadowfang keep" },                        zone = "Silverpine Forest",    x = 0.45, y = 0.68 },
    { names = { "blackfathom deeps" },                      zone = "Ashenvale",            x = 0.14, y = 0.14 },
    { names = { "stockade", "stormwind stockade" },         zone = "Stormwind City",       x = 0.40, y = 0.54 },
    { names = { "gnomeregan" },                             zone = "Dun Morogh",           x = 0.24, y = 0.38 },
    { names = { "razorfen kraul" },                         zone = "The Barrens",          x = 0.42, y = 0.90 },
    { names = { "scarlet monastery" },                      zone = "Tirisfal Glades",      x = 0.83, y = 0.33 },
    { names = { "razorfen downs" },                         zone = "The Barrens",          x = 0.49, y = 0.94 },
    { names = { "uldaman" },                                zone = "Badlands",             x = 0.42, y = 0.12 },
    { names = { "zul'farrak", "zulfarrak" },                zone = "Tanaris",              x = 0.39, y = 0.20 },
    { names = { "maraudon" },                               zone = "Desolace",             x = 0.29, y = 0.62 },
    { names = { "atal'hakkar", "sunken temple" },           zone = "Swamp of Sorrows",     x = 0.70, y = 0.55 },
    { names = { "blackrock depths", "blackrock spire" },    zone = "Searing Gorge",        x = 0.35, y = 0.84 },
    { names = { "dire maul" },                              zone = "Feralas",              x = 0.59, y = 0.44 },
    { names = { "scholomance" },                            zone = "Western Plaguelands",  x = 0.69, y = 0.73 },
    { names = { "stratholme" },                             zone = "Eastern Plaguelands",  x = 0.31, y = 0.15 },

    -- WoW: Forever dungeons. Positions are rough until the client confirms them.
    { names = { "hall of thanes" },                         zone = "Ironforge",            x = 0.50, y = 0.50 },
    { names = { "ruins of lordaeron" },                     zone = "Tirisfal Glades",      x = 0.62, y = 0.68 },
    { names = { "excavation site" },                        zone = "Wetlands",             x = 0.38, y = 0.47 },
    { names = { "city of dalaran", "dalaran" },             zone = "Alterac Mountains",    x = 0.19, y = 0.78 },
    { names = { "drowned city" },                           zone = "Stranglethorn Vale",   x = 0.24, y = 0.30 },
    { names = { "krol'dok", "kroldok" },                    zone = "Riverglades" },
    { names = { "alcaz prison" },                           zone = "Dustwallow Marsh",     x = 0.76, y = 0.17 },
    { names = { "blackmaw hold" },                          zone = "Azshara" },
    { names = { "shaper's terrace", "shapers terrace" },    zone = "Un'Goro Crater",       x = 0.50, y = 0.15 },
}

-- Boats, zeppelins and the tram. Travel minutes come from BOAT_MIN and TRAM_MIN.
-- faction: "Alliance", "Horde" or "Neutral". oneway = true for loop routes.
-- A stop without x and y uses the zone's center.
ns.Transports = {
    -- Alliance
    { faction = "Alliance", kind = "boat", a = { "Stormwind City", 0.22, 0.56 },   b = { "Darkshore", 0.32, 0.43 } },
    { faction = "Alliance", kind = "tram", a = { "Stormwind City", 0.65, 0.31 },   b = { "Ironforge", 0.76, 0.51 } },
    { faction = "Alliance", kind = "boat", a = { "Darkshore", 0.32, 0.43 },        b = { "Wetlands", 0.05, 0.60 },            oneway = true },
    { faction = "Alliance", kind = "boat", a = { "Wetlands", 0.05, 0.60 },         b = { "Hillsbrad Foothills", 0.52, 0.58 }, oneway = true },
    { faction = "Alliance", kind = "boat", a = { "Hillsbrad Foothills", 0.52, 0.58 }, b = { "Darkshore", 0.32, 0.43 },        oneway = true },
    { faction = "Alliance", kind = "boat", a = { "Wetlands", 0.05, 0.60 },         b = { "Dustwallow Marsh", 0.71, 0.56 } },
    { faction = "Alliance", kind = "boat", a = { "Teldrassil", 0.56, 0.90 },       b = { "Darkshore", 0.32, 0.43 } },
    { faction = "Alliance", kind = "boat", a = { "Feralas", 0.31, 0.43 },          b = { "Feralas", 0.43, 0.43 } },
    -- Horde
    { faction = "Horde",    kind = "zeppelin", a = { "Durotar", 0.51, 0.13 },          b = { "Tirisfal Glades", 0.61, 0.59 } },
    { faction = "Horde",    kind = "zeppelin", a = { "Durotar", 0.51, 0.13 },          b = { "Stranglethorn Vale", 0.31, 0.29 } },
    { faction = "Horde",    kind = "zeppelin", a = { "Tirisfal Glades", 0.61, 0.59 },  b = { "Stranglethorn Vale", 0.31, 0.29 } },
    -- Neutral
    { faction = "Neutral",  kind = "boat", a = { "The Barrens", 0.63, 0.39 },      b = { "Stranglethorn Vale", 0.26, 0.73 } },
    { faction = "Neutral",  kind = "boat", a = { "Tanaris", 0.67, 0.23 },          b = { "Riverglades" } },
}
