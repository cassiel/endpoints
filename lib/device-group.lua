--[[
    A gradual refacturing: encapsulate the management of a group
    of devices (MIDI, grids, arcs) into one object.
]]

local DeviceGroup = { }
DeviceGroup.__index = DeviceGroup

local function fire_led(self, key)
    -- Kill any existing "off"-timer:
    local cr = self.coroutine_ids[key]
    if cr then clock.cancel(cr) end

    -- Timer for the "on" ... "off":
    self.coroutine_ids[key] = clock.run(
        function ()
            self.leds_on[key] = true
            M.redraw()
            clock.sleep(0.1)
            self.leds_on[key] = false
            M.redraw()
        end
    )
end

--[[
    Connect to all device slots. Returns array
    of devices.
]]
local function connect_all(api)
    local result = { }

    for i = 1, #api.vports do
        table.insert(result, api.connect(i))
    end

    return result
end

--[[
    Build out names for device selection.
]]
local function selection_names(devices)
    local result = { }

    for i = 1, #devices do
        table.insert(
            result,
            "port "..i..": "..util.trim_string_to_width(devices[i].name, 40)
        )
    end

    return result
end

local function sorted_endpoint_names(callbacks)
    --[[
        When establishing the params we force alphabetical order
        on our endpoints.
        We can't rely on the key order in callbacks anyway,
        and we need consistency for our unit tests(!).
    ]]
    local keys = { }
    for k, _ in pairs(callbacks) do
        table.insert(keys, k)
    end
    table.sort(keys)

    return keys
end

--[[
    Create a new management object for a class of devices
    (MIDI, grids, arcs) - also side-effects to plant
    parameters.
]]

--[[
    Set up parameter machinery.
    Returns: map from key to device index.
]]

local function setup_parameters(app_name, group_name, devices, callbacks)
    local keys_to_idxs = { }

    params:add_separator(app_name .. " [" .. group_name .. "]")

    local ep_names = sorted_endpoint_names(callbacks)

    for i, k in ipairs(ep_names) do
        keys_to_idxs[k] = i
        params:add_option(k, callbacks[k].name, selection_names(devices), i)
        params:set_action(
            k,
            function(n)
                keys_to_idxs[k] = n
            end
        )
    end

    return keys_to_idxs
end

function DeviceGroup.new(app_name, group_name, api, callbacks)
    local result = {
        api = api,                       -- norns API: midi / grid / arc
        coroutine_ids = { },
        leds_on = { }
    }

    local devices = connect_all(api)
    local keys_to_idxs = setup_parameters(app_name, group_name, devices, callbacks)

    --[[
        Iterate over the endpoint keys. For each one, establish each of
        its callbacks.
    ]]

    for k, i in pairs(keys_to_idxs) do
        dev = devices[i]
        callback_set = callbacks[k]

        for fname, fn in pairs(callback_set) do
            if fname ~= "name" then
                dev[fname] =
                    function (...)
                        local arg = {...}
                        fn(table.unpack(arg))
                        fire_led(result, k)
                    end
            end
        end

        result[k] = dev
    end

    return setmetatable(result, DeviceGroup)
end

return {
    DeviceGroup = DeviceGroup
}

--[[ Local Variables:    ]]
--[[ lua-indent-level: 4 ]]
--[[ End:                ]]
