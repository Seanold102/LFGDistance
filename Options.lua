-- LFGDistance: settings page under Esc > Options > AddOns, built with the
-- game's own Settings framework. Values save to LFGDistanceDB.settings.

local ADDON, ns = ...
local C = ns.Config

local category

local function Formatter(decimals, suffix)
    local fmt = "%." .. decimals .. "f" .. (suffix or "")
    return function(value) return string.format(fmt, value) end
end

-- Each entry: key in ns.Config, label, tooltip, and for sliders min, max, step, decimals.
local SECTIONS = {
    { title = "Movement", items = {
        { key = "RUN_SPEED",   label = "Run speed (yd/s)",   min = 5, max = 10, step = 0.1, dec = 1,
          tip = "Speed on foot. The default run speed is 7 yards per second." },
        { key = "MOUNT_SPEED", label = "Mount speed (yd/s)", min = 9, max = 16, step = 0.1, dec = 1,
          tip = "Speed for players at or above the mount level. A 60% mount is 11.2." },
        { key = "MOUNT_LEVEL", label = "Mount level",        min = 1, max = 60, step = 1,   dec = 0,
          tip = "Players at this level or higher are assumed to be mounted." },
    }},
    { title = "Flight Paths", items = {
        { key = "USE_FLIGHT",          label = "Use flight paths",
          tip = "Include flight paths when estimating travel time. Assumes every flight path is known." },
        { key = "FLIGHT_SPEED",        label = "Flight speed (yd/s)",       min = 15, max = 50, step = 0.5,  dec = 1,
          tip = "Speed of a flight path in yards per second." },
        { key = "FLIGHT_DETOUR",       label = "Flight route detour",       min = 1,  max = 2,  step = 0.05, dec = 2,
          tip = "Multiplier on straight-line flight distance. Flight routes curve around terrain." },
        { key = "FLIGHT_OVERHEAD_MIN", label = "Takeoff and landing (min)", min = 0,  max = 2,  step = 0.1,  dec = 1,
          tip = "Fixed minutes added to every flight for the flight master, takeoff and landing." },
    }},
    { title = "Path Weights", items = {
        { key = "GROUND_DETOUR", label = "Ground detour",             min = 1, max = 2,  step = 0.05, dec = 2,
          tip = "Multiplier on straight-line ground distance. Real paths go around hills and walls." },
        { key = "BOAT_MIN",      label = "Boat and zeppelin (min)",   min = 1, max = 10, step = 0.5,  dec = 1,
          tip = "Average wait plus ride time for one boat or zeppelin trip." },
        { key = "TRAM_MIN",      label = "Tram (min)",                min = 1, max = 5,  step = 0.5,  dec = 1,
          tip = "Wait plus ride time for the Deeprun Tram." },
    }},
    { title = "Display", items = {
        { key = "NEAR_MIN",   label = "Near threshold (min)",   min = 1, max = 15, step = 1, dec = 0,
          tip = "Travel times at or below this show as Near, in green." },
        { key = "MEDIUM_MIN", label = "Medium threshold (min)", min = 5, max = 30, step = 1, dec = 0,
          tip = "Travel times at or below this show as Medium, in yellow. Longer times show as Far, in red." },
        { key = "SHOW_MODES", label = "Show route type",
          tip = "Show the travel types after the time, for example (flight, boat)." },
        { key = "SHOW_LOGIN", label = "Show login message",
          tip = "Show the version and command list in chat when you log in." },
    }},
}

function ns.SetupOptions(saved)
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then
        return
    end

    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("LFGDistance")
    local allSettings = {}

    for _, section in ipairs(SECTIONS) do
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(section.title))
        for _, item in ipairs(section.items) do
            local default = ns.Defaults[item.key]
            local varType = type(default) == "boolean" and Settings.VarType.Boolean or Settings.VarType.Number
            local setting = Settings.RegisterAddOnSetting(category, "LFGDISTANCE_" .. item.key, item.key,
                saved, varType, item.label, default)

            setting:SetValueChangedCallback(function(_, value)
                C[item.key] = value
                ns.ClearCache()
            end)

            if varType == Settings.VarType.Boolean then
                Settings.CreateCheckbox(category, setting, item.tip)
            else
                local options = Settings.CreateSliderOptions(item.min, item.max, item.step)
                options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, Formatter(item.dec))
                Settings.CreateSlider(category, setting, options, item.tip)
            end
            table.insert(allSettings, { setting = setting, default = default })
        end
    end

    layout:AddInitializer(CreateSettingsButtonInitializer("Reset all values", "Reset to defaults", function()
        for _, s in ipairs(allSettings) do s.setting:SetValue(s.default) end
        print("|cff33ccffLFGDistance:|r settings reset to defaults.")
    end, "Restore every LFGDistance setting to its default value.", true))

    Settings.RegisterAddOnCategory(category)
end

function ns.OpenOptions()
    if category then
        Settings.OpenToCategory(category:GetID())
    else
        print("|cff33ccffLFGDistance:|r settings page unavailable in this client.")
    end
end
