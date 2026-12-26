-- ## endpoints
-- Utility for presenting MIDI,
-- grid and arc endpoints as
-- script parameters. This is a demo
-- script to monitor events on the
-- screen. Do check out the
-- parameter page.
-- Enc 1 = page select.
--
-- Nick Rothwell, nick@cassiel.com.

-- Development: purge lib on reload, to avoid caching:

for k, _ in pairs(package.loaded) do
    if k:find("endpoints.", 1, true) == 1 then
        print("purge " .. k)
        package.loaded[k] = nil
    end
end

-- local ports = require "endpoints.lib.endpoints"
local ports = include "lib/endpoints"
local UI = require "ui"

local pages = UI.Pages.new(1, #ports.pageNames)

--[[
    Callback configuration for MIDI input.
    No script action, but endpoints will
    flash the on-screen LED.
    just flash the on-screen LED block,
    ignore any MIDI payload.
]]

local function midi_config(key, name)
    return {
        name=name,
        event=function(_) end
    }
end

--[[
    Configuration for grids (respond to "key"
    by lighting on-device LED).
]]

local function grid_config(key, name)
    return {
        name=name,
        key=function (x, y, state)
            -- fire_led(key)
            if ports.endpoints.grids then
                local dev = ports.endpoints.grids[key]
                dev:led(x, y, ((state == 1) and 15 or 0))
                dev:refresh()
            else
                print("no endpoint for " .. key)
            end
        end
    }
end

--[[
    Configuration for arc. We track a cursor position
    and encoder press up/down.
]]

local function arc_config(key, name)
    local curr_pos = { }        --  table of current positions
    local key_down = { }        --  table of T/F for pressed

    local function refresh()
        -- Refresh four rings (always):
        local dev = ports.endpoints.arcs[key]
        dev:all(0)

        for i = 1, 4 do
            local level = (key_down[i] and 15 or 4)
            dev:led(i, (curr_pos[i] or 1), level)
        end

        dev:refresh()
    end

    return {
        name=name,
        delta=function (n, d)
            -- fire_led(key)
            if ports.endpoints.arcs then
                local p = curr_pos[n] or 1
                -- Damned Lua 1-base:
                p = ((p + d - 1) % 64) + 1
                curr_pos[n] = p
                refresh()
            else
                print("no endpoint for " .. key)
            end
        end,
        key=function (n, z)
            -- fire_led(key)
            if ports.endpoints.arcs then
                key_down[n] = (z == 1)
                refresh()
            else
                print("no endpoint for " .. key)
            end
        end
    }
end

--[[
    Group our demo configs under `config` for convenience.
    We take them apart in `init()`.
]]

local config = {
    --[[
        For MIDI we have three app-level endpoints for which
        we're indexing as "keys", "pads" and "knobs". We
        indicate MIDI activity from them (we aren't
        yet sending anything in this demo).

        For grids we have m64 and m128: we respond to presses
        by lighting the buttons.

        We declare a single arc. We track encoder turn and
        press for each ring with a single-LED indicator.
        
        Make sure map key and id match for each entry.
    ]]

    midi={
        keys=midi_config("keys", "Keyboard"),
        pads=midi_config("pads", "Drum Pads"),
        knobs=midi_config("knobs", "Controller Box")
    },
    grids={
        m64=grid_config("m64", "Grid 64"),
        m128=grid_config("m128", "Grid 128")
    },
    arcs={
        arc=arc_config("arc", "My Arc")
    }
}

function init()
    ports.setup_midi(pages, "Demo", config.midi)
    ports.setup_grids(pages, "Demo", config.grids)
    ports.setup_arcs(pages, "Demo", config.arcs)
    
    params:default()        --  Recall default setup.
end

--[[
    We only do encoder 1, and only for page selection.
]]

function enc(n, d)
    if n == 1 then
        pages:set_index_delta(d, false)
        redraw()
    end
end

function redraw()
    ports.redraw()
end

--[[ Local Variables:    ]]
--[[ lua-indent-level: 4 ]]
--[[ End:                ]]
