--[[
    A gradual refacturing: encapsulate the management of a group
    of devices (MIDI, grids, arcs) into one object.
]]

local DeviceGroup = { }
DeviceGroup.__index = DeviceGroup

--[[
    Create a new management object for a class of devices
    (MIDI, grids, arcs) - also side-effects to plant
    parameters.
]]

function DeviceGroup.new(app_name, group_name, lib, cb_names, callbacks)
    local result = {
        lib = lib                       -- norns API: midi / grid / arc
    }

    params:add_separator(app_name .. " [" .. group_name .. "]")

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
        Similar: map keys directly to devices. There's
        no intermediate processing here, like there needs to be with
        event handers which would be much harder to dynamically patch.
    ]]
    local keys_to_devices = { }

    -- Arrays indexed by vport:
    local devices = { }
    local vnames = { }

    for i = 1, #lib.vports do
        --[[
            The result of [midi/grid/arc].connect() still seems to be related to
            virtual slot: swap in a different "device" in system settings
            and that new device kicks in.
        ]]
        devices[i] = lib.connect(i)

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
        for _, cb_name in ipairs(cb_names) do
            devices[i][cb_name] =
                --[[
                    Is there a better way of doing varargs? Grid/arc callbacks
                    take two arguments.
                ]]
                function (a, b, c) -- !!!!!!! varargs!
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
                            if f then f(a, b, c) end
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
    result.keys_to_devices = keys_to_devices

    return setmetatable(result, DeviceGroup)
end

return {
    DeviceGroup = DeviceGroup
}


--[[ Local Variables:    ]]
--[[ lua-indent-level: 4 ]]
--[[ End:                ]]
