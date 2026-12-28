--[[
    Support for MIDI, grid and arc ports from script's parameter setup
    (rather than using indices and the global port list).
    The script is expected to provide device "role" keys x names
    (such as "grid" x "Grid input", "daw" x "To DAW" -
    or device keys like "wavestate", "modwave" which
    make sense to the script).

    Argument: table of:
        key -> table of {name: long name ... + appropriate callbacks}

    Result returned: table of:
        key -> (endpoint index, for transmission)
        NB: this returned table is mutable, if params change!

    Side-effect: parameters registered in PARAMETERS page.
]]

--[[
    We support MIDI devices, grids and arcs as three configurations,
    but functionally these differ only in the name of the built-in
    table of virtual devices, and the names of the callbacks.

    dev_table: "midi", "grid", "arc".
    callback_fns: ["event"], ["key"], ["key, "delta"].
]]

--[[
    `endpoints` will be populated as `{midi=xxx, arcs=xxx, grids=xxx}`
    where each `xxx` is a table from short name to a norns-native
    endpoint. This is how we transmit.
]]

local device_group = require "endpoints.lib.device-group"

-- TEMPORARY:
-- local inspect = require "inspect"

local M = {
    pageNames = {"MIDI", "Grids", "Arcs"},
    devGroupNames = {"midi", "grids", "arcs"},
    endpoints = { }
}

--[[
    A table which specifies which activity "LEDs"
    are on because of device input. No entry == off.
    These are common across all display pages.
]]

local leds_on = { }

local function led_level(key)
    -- print("leds_on[" .. key .. "] = " .. (leds_on[key] and "T" or "F"))
    return (leds_on[key] and 15 or 1)
end

--[[
    "Fire" an on-screen LED: turn it on for a fraction of a second.
    (It might be an LED that's not on the current page,
    but we redraw anyway.) Coroutine IDs mapped from
    endpoint short name (key).
]]

local coroutine_ids = { }

local function fire_led(key)
    -- Kill any existing "off"-timer:
    local cr = coroutine_ids[key]
    if cr then clock.cancel(cr) end

    -- Timer for the "on" ... "off":
    coroutine_ids[key] = clock.run(
        function ()
            leds_on[key] = true
            M.redraw()
            clock.sleep(0.1)
            leds_on[key] = false
            M.redraw()
        end
    )
end

local function setup_devices(dev_table, callback_fns, callbacks)
    --[[
        Set up endpoints via virtual ports. We're building a map
        from application keys to virtual port indices; it's possible
        to swap other devices into these ports after the fact.
    ]]

    --[[
        Map from keys to vport indices (mutable!):
    ]]
    local keys_to_ids = { }

    --[[
        Similar: map keys directly to devices (we return this). There's
        no intermediate processing here, like there needs to be with
        event handers which would be much harder to dynamically patch.
    ]]
    local keys_to_devices = { }

    -- Arrays indexed by vport:
    local devices = { }
    local vnames = { }

    for i = 1, #dev_table.vports do
        --[[
            The result of [midi/grid/arc].connect() still seems to be related to
            virtual slot: swap in a different "device" in system settings
            and that new device kicks in.
        ]]
        devices[i] = dev_table.connect(i)

        --[[
            The trim is mainly for the parameter page. (Perhaps we should
            have a second table with longer names for the script page.)
            The names don't update if system device assignments change:
            the script will need to be reloaded.
        ]]
        table.insert(
            vnames,
            "port "..i..": "..util.trim_string_to_width(devices[i].name, 40)
        )

        --[[
            Event handling: given an id, callback if a key maps to that id.
            Fiddly because we might have the same id as a target for multiple
            keys (especially when manually configuring the script) so we
            can't just maintain a reverse table. We do it by iterating
            through the original.

            Depending on the type of device we're configuring (midi/grid/arc)
            the callback field is different. Arcs have two callbacks.
        ]]
        for _, cb_name in ipairs(callback_fns) do
            devices[i][cb_name] =
                function (...) -- !!!!!!! varargs!
                    local arg = {...}
                    -- print("PORT [" .. i .. "]")
                    --[[
                        This is a filter: we see input from all active ports,
                        but have to select according to our param. We may
                        get multiple matches.
                    ]]
                    for key, id in pairs(keys_to_ids) do
                        if i == id then
                            local f = callbacks[key][cb_name]
                            -- Ignore if we've not provided a callback:
                            if f then f(table.unpack(arg)) end
                            -- On-screen monitor regardless:
                            fire_led(key)
                        end
                    end
                end
        end
    end

    --[[
        When establishing the params we force alphabetical order.
        We can't rely on the key order in callbacks anyway,
        and we need consistency for our unit tests(!).
    ]]
    local keys = { }
    for k, _ in pairs(callbacks) do
        table.insert(keys, k)
    end
    table.sort(keys)

    for i, k in ipairs(keys) do
        keys_to_ids[k] = i
        keys_to_devices[k] = devices[i]
        params:add_option(k, callbacks[k].name, vnames, i)
        params:set_action(
            k,
            function(n)
                keys_to_ids[k] = n
                keys_to_devices[k] = devices[n]
            end
        )
    end

    -- This one helps with unit tests(!):
    keys_to_devices._ids = keys_to_ids
    return keys_to_devices
end

--[[
    Redraw: `index` here is for our own pages,
    from 1, not the script's pages as a whole.

    Assume the screen has been cleared and
    the page tabs drawn. We don't do the
    `screen.update()` here.
]]
function M.redraw()
    local function sorted_keys(t)
        local result = { }
        for k, _ in pairs(t) do
            table.insert(result, k)
        end
        table.sort(result)
        return result
    end

    screen.clear()
    M.pages:redraw()          -- Display the page tabs.

    local idx = M.pages.index
    local title = M.pageNames[idx]
    screen.move(128, 5)
    screen.level(15)
    screen.text_right(title)

    local groupName = M.devGroupNames[idx]
    local ep = M.endpoints[groupName]

    local y = 15

    --[[
        Let's sort the keys, mainly for consistency. We're showing
        the long names, which themselves might not be in order.
    ]]

    for i, k in ipairs(sorted_keys(ep)) do
        local v = ep[k]
        if not k:find("_", 1, true) then    -- Ignore "_ids" etc.
            screen.level(led_level(k))
            screen.rect(3, y - 5, 4, 13)
            screen.fill()

            local id = ep._ids[k]
            screen.level(3)
            screen.move(10, y)
            screen.text(M.config[groupName][k].name)
            -- print(">>> " .. config.midi[k].name .. ": " .. v.name .. " [" .. id .. "]")
            y = y + 8

            screen.move(10, y)
            screen.level(5)
            screen.text("[" .. id .. "]")
            screen.move(25, y)
            screen.level(15)
            screen.text(v.name)
            y = y + 12
        end
    end

    screen.update()
end

local function setup_type(app_name, dev_table, callback_fns, callbacks)
    params:add_separator(app_name)
    return setup_devices(dev_table, callback_fns, callbacks)
end

function M.setup_midi_OLD(pages, app_name, callbacks)
    M.pages = pages
    -- print("midi inside setup_midi", inspect(midi))
    M.endpoints.midi = setup_type(app_name .. " [MIDI]", midi, {"event"}, callbacks)

    -- Hack: a way of finding the names.
    M.config = M.config or { }
    M.config.midi = callbacks
end

function M.setup_midi(pages, app_name, callbacks)
    return device_group.DeviceGroup.new(app_name, "midi", midi, callbacks)
end

function M.setup_grids_OLD(pages, app_name, callbacks)
    M.pages = pages
    -- print("grid inside setup_grids", inspect(grid))
    M.endpoints.grids = setup_type(app_name .. " [grids]", grid, {"key"}, callbacks)
    M.config = M.config or { }
    M.config.grids = callbacks
end

function M.setup_grids(pages, app_name, callbacks)
    return device_group.DeviceGroup.new(app_name, "grids", grid, callbacks)
end

function M.setup_arcs_OLD(pages, app_name, callbacks)
    M.pages = pages
    -- print("arc inside setup_arcs", inspect(arc))
    M.endpoints.arcs = setup_type(app_name .. " [arcs]", arc, {"key", "delta"}, callbacks)
    M.config = M.config or { }
    M.config.arcs = callbacks
end

function M.setup_arcs(pages, app_name, callbacks)
    return device_group.DeviceGroup.new(app_name, "arcs", arc, callbacks)
end

return M

--[[ Local Variables:    ]]
--[[ lua-indent-level: 4 ]]
--[[ End:                ]]
