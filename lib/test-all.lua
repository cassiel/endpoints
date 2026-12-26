-- -*- lua-indent-level: 4; -*-
-- Unit testing.

-- Print errors before LuaUnit filters their stack traces.
local original_xpcall = xpcall

xpcall = function(fn, handler, ...)
    return original_xpcall(fn, function(err)
                               io.stderr:write(debug.traceback(tostring(err), 2), "\n")
                               return handler(err)
    end, ...)
end


local lu = require "luaunit"
local inspect = require "inspect"

local ports = require "endpoints.lib.endpoints"
local device_group = require "endpoints.lib.device-group"

local function setup_common()
    clock = { }
    function clock.run(_) end
    function clock.cancel(_) end
end

test_Start = { }

function test_Start.testStart()
    lu.assertEquals(1, 1)
    lu.assertEquals({1, 2}, {1, 2})
    lu.assertEquals({A=1, B=2}, {B=2, A=1})
end

test_Config = { }

function test_Config:setUp()
    setup_common()

    midi = { }
    midi.vports = { "...", "...", "..." }
    midi.devices = { }

    function midi.connect(i)
        midi.devices[i] =
            midi.devices[i] or {
                name="midi.connected(" .. i .. ")",
                send=function (self, x) end
            }
        return midi.devices[i]
    end
end

function test_Config:tearDown()
end

function test_Config:testConfigPresent()
    ports.setup_midi(
        pages,
        "TestApp",
        {
            port_a = {
                name="Port A",
                event=function(_) end
            }
        }
    )

    lu.assertEquals(ports.config.midi.port_a.name, "Port A")
end

test_Endpoint = { }

function test_Endpoint:setUp()
    setup_common()

    self.log = { }
    local log = self.log

    --[[
        Mock out the norns MIDI library:
    ]]
    midi = { }

    --[[
        All remembered devices. It's not clear that these
        values are ever examined in user code - we just
        do a `midi.connect()` based on index.
    ]]
    midi.vports = { "...", "...", "..." }
    midi.devices = { }

    function midi.connect(i)
        midi.devices[i] =
            midi.devices[i] or {
                name="midi.connected(" .. i .. ")",
                send=function (self, x)
                    table.insert(log, "midi.send {" .. table.concat(x, ", ") .. "}")
                end
            }
        return midi.devices[i]
    end

    util = { }

    function util.trim_string_to_width(str, w)
        lu.assertNotNil(str)
        return str
    end

    params = { }

    -- TODO: in the docs this is id * label.
    function params:add_separator(header)
        table.insert(log, "add_separator " .. header)
    end

    function params:add_option(id, name, options, default)
        table.insert(log, "add_option " .. id .. " " .. name .. " " .. inspect.inspect(options) .. " " .. default)
    end

    function params:set_action(id, callback)
        table.insert(log, "set_action " .. id)

        self.actions = self.actions or { }
        self.actions[id] = callback
    end

    pages = { }
end

function test_Endpoint:tearDown()
end

function test_Endpoint:testSetup()
    ports.setup_midi(pages, "TestApp", {
        port_a = {
            name="Port A",
            event=function (x)
                table.insert(self.log, "event.A")
            end
        },
        port_z = {
            name="Port Z",
            event=function (x)
                table.insert(self.log, "event.Z")
            end
        },
        port_b = {
            name="Port B",
            event=function (x)
                table.insert(self.log, "event.B")
            end
        }
    })

    --[[
        Here we're expecting user ports in order - we enforce
        that when we scan.
    ]]
    lu.assertEquals(
        self.log,
        {
            "add_separator TestApp [MIDI]",
            'add_option port_a Port A { "port 1: midi.connected(1)", "port 2: midi.connected(2)", "port 3: midi.connected(3)" } 1',
            "set_action port_a",
            'add_option port_b Port B { "port 1: midi.connected(1)", "port 2: midi.connected(2)", "port 3: midi.connected(3)" } 2',
            "set_action port_b",
            'add_option port_z Port Z { "port 1: midi.connected(1)", "port 2: midi.connected(2)", "port 3: midi.connected(3)" } 3',
            "set_action port_z"
        }
    )
    lu.assertEquals(ports.endpoints.midi._ids, {port_a=1, port_b=2, port_z=3})
end

function test_Endpoint:testParamChange()
    ports.setup_midi(pages, "TestApp", {
                         port_a = {
                             name="Port A",
                             event=function (x)
                                 table.insert(self.log, "event.A")
                             end
                         }
    })

    local callback = params.actions.port_a
    callback(99)

    lu.assertEquals(ports.endpoints.midi._ids, {port_a=99})
end

function test_Endpoint:testEvent()
    ports.setup_midi(pages, "TestApp", {
                         port_a = {
                             name="Port A",
                             event=function (x)
                                 table.insert(self.log, "event.A: " .. x)
                             end
                         }
    })

    -- Flip port_a to virtual slot 3:
    params.actions.port_a(3)

    dev = midi.connect(3)
    dev.event("MIDI-IN")

    lu.assertEquals(
        self.log,
        {
            "add_separator TestApp [MIDI]",
            'add_option port_a Port A { "port 1: midi.connected(1)", "port 2: midi.connected(2)", "port 3: midi.connected(3)" } 1',
            "set_action port_a",
            "event.A: MIDI-IN"
        }
    )
end

function test_Endpoint:testTransmitNoParamChange()
    ports.setup_midi(
        pages,
        "TestApp",
        {
            port_a = {
                name="Port A",
                event=function (x)
                    table.insert(self.log, "UNEXPECTED")
                end
            }
        }
    )

    dev = midi.connect(1)
    ports.endpoints.midi.port_a:send{7, 8, 9}

    lu.assertEquals(
        self.log,
        {
            "add_separator TestApp [MIDI]",
            'add_option port_a Port A { "port 1: midi.connected(1)", "port 2: midi.connected(2)", "port 3: midi.connected(3)" } 1',
            "set_action port_a",
            "midi.send {7, 8, 9}"
        }
    )

end

function test_Endpoint:testTransmitWithParamChange()
    ports.setup_midi(
        pages,
        "TestApp",
        {
            port_a = {
                name="Port A",
                event=function(x)
                    table.insert(self.log, "UNEXPECTED")
                end
            }
        }
    )

    -- Flip port_a to virtual slot 3:
    params.actions.port_a(3)

    dev = midi.connect(3)
    ports.endpoints.midi.port_a:send{7, 8, 9}

    lu.assertEquals(
        self.log,
        {
            "add_separator TestApp [MIDI]",
            'add_option port_a Port A { "port 1: midi.connected(1)", "port 2: midi.connected(2)", "port 3: midi.connected(3)" } 1',
            "set_action port_a",
            "midi.send {7, 8, 9}"
        }
    )
end

test_ArcGroup = { }

function test_ArcGroup:setUp()
    setup_common()

    self.log = { }
    local log = self.log

    --[[
        Similar to MIDI.
    ]]
    arc = { }

    arc.vports = { "...", "..." }
    arc.devices = { }

    function arc.connect(i)
        arc.devices[i] =
            arc.devices[i] or {
                name="arc.connected(" .. i .. ")",
                led=function (self, ring, x, val)
                    table.insert(log, "arc.led {r=" .. ring .. " x=" .. x .. " v=" .. val .. "}")
                end
            }
        return arc.devices[i]
    end

    util = { }

    function util.trim_string_to_width(str, w)
        lu.assertNotNil(str)
        return str
    end

    params = { }

    -- TODO: in the docs this is id * label.
    function params:add_separator(header)
        table.insert(log, "add_separator " .. header)
    end

    function params:add_option(id, name, options, default)
        table.insert(log, "add_option " .. id .. " " .. name .. " " .. inspect.inspect(options) .. " " .. default)
    end

    function params:set_action(id, callback)
        table.insert(log, "set_action " .. id)

        self.actions = self.actions or { }
        self.actions[id] = callback
    end
end

function test_ArcGroup:tearDown()
end

function test_ArcGroup:testSetup()
    ports.setup_arcs(
        pages,
        "ArcApp",
        {
            arc_port = {
                name="Arc 4",
                key=function (n, z)
                    table.insert(self.log, "key n=" .. n .. " z=" .. z)
                end,
                delta=function (n, d)
                    table.insert(self.log, "key n=" .. n .. " d=" .. d)
                end
            }
        }
    )

    lu.assertEquals(
        self.log,
        {
            "add_separator ArcApp [arcs]",
            'add_option arc_port Arc 4 { "port 1: arc.connected(1)", "port 2: arc.connected(2)" } 1',
            "set_action arc_port"
        }
    )
    -- lu.assertEquals(result._ids, {arc_port=1})
    lu.assertEquals(ports.endpoints.arcs._ids, {arc_port=1})
end

function test_ArcGroup:testTransmitToArc()
    ports.setup_arcs(
        pages,
        "ArcApp",
        {
            arc_port = {name="Arc 4"}
        }
    )

    ports.endpoints.arcs.arc_port:led(1, 20, 15)

    lu.assertEquals(
        self.log,
        {
            "add_separator ArcApp [arcs]",
            'add_option arc_port Arc 4 { "port 1: arc.connected(1)", "port 2: arc.connected(2)" } 1',
            "set_action arc_port",
            "arc.led {r=1 x=20 v=15}"
        }
    )
end

function test_ArcGroup:testReceiveFromArc()
    local callbacks = {
        arc_port={
            name="Arc 4",
            delta=function (n, d)
                table.insert(self.log, "arc callback n=" .. n .. " d=" .. d)
            end
        }
    }

    ports.setup_arcs(pages, "ArcApp", callbacks)

    arc.devices[1].key(1, 1)    -- Should be ignored - no callback.
    arc.devices[1].delta(1, 5)

    lu.assertEquals(
        self.log,
        {
            "add_separator ArcApp [arcs]",
            'add_option arc_port Arc 4 { "port 1: arc.connected(1)", "port 2: arc.connected(2)" } 1',
            "set_action arc_port",
            "arc callback n=1 d=5"
        }
    )
end

test_GridGroup = { }

function test_GridGroup:setUp()
    setup_common()

    self.log = { }
    local log = self.log

    --[[
        Similar to MIDI.
    ]]
    grid = { }

    grid.vports = { "...", "..." }
    grid.devices = { }

    function grid.connect(i)
        grid.devices[i] =
            grid.devices[i] or {
                name="grid.connected(" .. i .. ")",
                led=function (self, x, y, state)
                    table.insert(log, "grid.led {x=" .. x .. " y=" .. y .. " state=" .. state .. "}")
                end
            }
        return grid.devices[i]
    end

    util = { }

    function util.trim_string_to_width(str, w)
        lu.assertNotNil(str)
        return str
    end

    params = { }

    -- TODO: in the docs this is id * label.
    function params:add_separator(header)
        table.insert(log, "add_separator " .. header)
    end

    function params:add_option(id, name, options, default)
        table.insert(log, "add_option " .. id .. " " .. name .. " " .. inspect.inspect(options) .. " " .. default)
    end

    function params:set_action(id, callback)
        table.insert(log, "set_action " .. id)

        self.actions = self.actions or { }
        self.actions[id] = callback
    end
end

function test_GridGroup:tearDown()
end

function test_GridGroup:testSetup()
    ports.setup_grids(
        pages,
        "GridApp",
        {
            grid_port = {
                name="Grid 4",
                key=function (x, y, state)
                    table.insert(self.log, "key x=" .. x .. " y=" .. y .. " state=" .. state)
                end
            }
    })

    lu.assertEquals(
        self.log,
        {
            "add_separator GridApp [grids]",
            'add_option grid_port Grid 4 { "port 1: grid.connected(1)", "port 2: grid.connected(2)" } 1',
            "set_action grid_port"
        }
    )
    lu.assertEquals(ports.endpoints.grids._ids, {grid_port=1})
end

function test_GridGroup:testTransmitToGrid()
    ports.setup_grids(
        pages,
        "GridApp",
        {
            grid_port = {name="Grid 4"}
        }
    )

    ports.endpoints.grids.grid_port:led(1, 20, 15)

    lu.assertEquals(
        self.log,
        {
            "add_separator GridApp [grids]",
            'add_option grid_port Grid 4 { "port 1: grid.connected(1)", "port 2: grid.connected(2)" } 1',
            "set_action grid_port",
            "grid.led {x=1 y=20 state=15}"
        }
    )
end

function test_GridGroup:testReceiveFromGrid()
    ports.setup_grids(
        pages,
        "GridApp",
        {
            grid_port = {
                name="Grid 4",
                key=function (x, y, state)
                    table.insert(self.log, "grid callback x=" .. x .. " y=" .. y .. " state=" .. state)
                end
            }
        }
    )

    grid.devices[1].key(1, 2, 15)

    lu.assertEquals(
        self.log,
        {
            "add_separator GridApp [grids]",
            'add_option grid_port Grid 4 { "port 1: grid.connected(1)", "port 2: grid.connected(2)" } 1',
            "set_action grid_port",
            "grid callback x=1 y=2 state=15"
        }
    )
end

test_DeviceGroup = { }

function test_DeviceGroup:setUp()
    self.log = { }
    local log = self.log

    setup_common()

    midi = { }
    midi.vports = { "...", "...", "..." }
    midi.devices = { }

    function midi.connect(i)
        midi.devices[i] =
            midi.devices[i] or {
                name="midi.connected(" .. i .. ")",
                send=function (self, x) end
            }
        return midi.devices[i]
    end

    util = { }

    function util.trim_string_to_width(str, w)
        lu.assertNotNil(str)
        return str
    end

    params = { }

    -- TODO: in the docs this is id * label.
    function params:add_separator(header)
        table.insert(log, "add_separator " .. header)
    end

    function params:add_option(id, name, options, default)
        table.insert(log, "add_option " .. id .. " " .. name .. " " .. inspect.inspect(options) .. " " .. default)
    end

    function params:set_action(id, callback)
        table.insert(log, "set_action " .. id)

        self.actions = self.actions or { }
        self.actions[id] = callback
    end

    pages = { }
end

function test_DeviceGroup:tearDown()
end

function test_DeviceGroup:testBasics()
    local callbacks = {
        port_a = {
            name="Port A",
            event=function (x)
                table.insert(self.log, "event.A")
            end
        }
    }

    local group = device_group.DeviceGroup.new("MyApp", "MIDI", midi, {"event"}, callbacks)
end

runner = lu.LuaUnit.new()
runner:runSuite("--pattern", ".*" .. "%." .. ".*", "--verbose", "--failure")
