# LFGDistance

A World of Warcraft: Forever addon that shows how far each player in the Group Finder is from the dungeon they queued for.

Players sometimes list for a dungeon while they are on the other side of the world. LFGDistance puts their current zone and an estimated travel time in the Group Finder tooltip, so you can see that before you invite them.

## What it shows

Hover any listing in the Group Finder. The tooltip gets these extra lines:

```
Travel to: Excavation Site: Wetlands
Location: Durotar  Far ~21 min (zeppelin)
```

- **Travel to** is the dungeon used for the estimate. If a listing has several dungeons, the addon uses the one that matches your Activity dropdown.
- **Location** is the player's current zone, followed by a rating and an estimated travel time.
  - **Near** (green): 5 minutes or less by default
  - **Medium** (yellow): 12 minutes or less by default
  - **Far** (red): more than 12 minutes
- **Route type** in parentheses lists the flight paths, boats, zeppelins or tram used in the fastest route.
- **Groups** of up to 5 show one line per member. Larger groups show the leader plus a count, such as `Far away: 2 of 8 members`.

## Installation

1. Download the latest `LFGDistance_vX.Y.Z.zip`.
2. Unzip it into your WoW: Forever AddOns folder, so the path ends in `Interface\AddOns\LFGDistance\LFGDistance.toc`.
3. Restart the game, or type `/reload` if it is already running.
4. On login, chat shows the version and the list of commands.

Requires the WoW: Forever client, interface version 16001.

## Settings

Open the settings page from **Esc > Options > AddOns > LFGDistance**, or type `/lfgd config`.

| Section | Setting | Default | What it does |
|---|---|---|---|
| Movement | Run speed (yd/s) | 7.0 | Speed on foot |
| | Mount speed (yd/s) | 11.2 | Speed for players at or above the mount level (60% mount) |
| | Mount level | 40 | Players at this level or higher are treated as mounted |
| Flight Paths | Use flight paths | On | Include flight paths in the estimate |
| | Flight speed (yd/s) | 30.0 | Speed of a flight path |
| | Flight route detour | 1.20 | Multiplier for curved flight routes |
| | Takeoff and landing (min) | 0.5 | Fixed time added to every flight |
| Path Weights | Ground detour | 1.35 | Multiplier for real paths around hills and walls |
| | Boat and zeppelin (min) | 5.0 | Average wait plus ride time for one trip |
| | Tram (min) | 2.0 | Wait plus ride time for the Deeprun Tram |
| Display | Near threshold (min) | 5 | Times at or below this show as Near |
| | Medium threshold (min) | 12 | Times at or below this show as Medium |
| | Show route type | On | Show "(flight, boat)" after the time |
| | Show login message | On | Show the version and commands in chat on login |

Changes apply on the next tooltip hover. **Reset to defaults** at the bottom of the page restores every value. Settings are saved per account.

## Slash commands

| Command | What it does |
|---|---|
| `/lfgd config` | Open the settings page |
| `/lfgd test <zone>` | Estimate travel from a zone to the dungeon selected in the Activity dropdown, at levels 30 and 40 |
| `/lfgd dump` | Print raw zone and dungeon data for the current search results |
| `/lfgd status` | Rebuild map data and print how many zones, flight masters and transports were found |
| `/lfgd debug` | Toggle error messages in chat |
| `/lfgd help` | Show the command list |

**Alt-click a listing** to look up its leader with `/who` when the zone shows as unknown. The game only allows `/who` lookups from a click or key press, so this can't run automatically on hover.

## How the estimate works

1. **Player position.** The Group Finder reports each player's current zone. The addon places them at the center of that zone. Players inside a dungeon are placed at its entrance.
2. **Dungeon position.** Entrance positions come from the game's map data when the client provides them, with a built-in table as a fallback.
3. **Fastest route.** The addon compares every combination of:
   - running or riding, based on the player's level
   - flight paths their faction can use
   - boats, zeppelins and the tram, including the new Forever routes: Stormwind Harbor to Auberdine, the Menethil, Southshore and Auberdine loop, and Tanaris to the Riverglades
4. **Rating.** The total time is compared to the Near and Medium thresholds.

Zone layouts and flight masters are read from the game, so the addon covers new zones without code changes.

## Limitations

- **Zone-level accuracy.** The game does not report exact positions for players outside your group, so a player at the edge of a large zone can be a few minutes off.
- **Flight paths.** The estimate assumes the player knows every flight path for their faction. Low-level characters often don't.
- **Hearthstones and class teleports** are not included.
- **Entrance positions** for Krol'dok Stronghold and Blackmaw Hold use the zone center until the game's own entrance data replaces them. Dock positions are approximate.
- **English client only.** Zone and dungeon names are matched in English.
- **Hidden values.** While the game's chat messaging lockdown is active, player data can be hidden from addons. The tooltip then shows "hidden right now" instead of an error.

## Files

| File | Purpose |
|---|---|
| `LFGDistance.toc` | Addon metadata, version and load order |
| `Data.lua` | Default settings, dungeon entrances and transport routes |
| `Core.lua` | Map data, route calculation, tooltip lines, `/who` lookup and slash commands |
| `Options.lua` | Settings page under Esc > Options > AddOns |
| `Icon.tga` | Icon shown in the AddOn List |

## Version history

| Version | Changes |
|---|---|
| 1.0.1 | Releases publish to CurseForge automatically. Nothing changes in game |
| 1.0.0 | AddOn List icon and README |
| 0.3.0 | Settings page with sliders and toggles, reset to defaults, `/lfgd config` |
| 0.2.0 | Login message with version and command list, `/lfgd help` |
| 0.1.0 | First release: zone, rating and travel time in the Group Finder tooltip |
