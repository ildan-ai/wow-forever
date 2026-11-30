-- Tests for Secure.Init, the one host builder, against the fake client
-- globals in tests/secure_fakes.lua. Each run loads a fresh module, so
-- the host cache never leaks between tests.
local ns = ...

local fakes = loadfile("tests/secure_fakes.lua")()

local tests = {}

function tests.InitBuildsOneHostOutOfCombat(ns, assert_eq)
    fakes.run(function(env)
        env.combat = false
        local parent = {}
        local host = env.secure.Init(parent)
        assert_eq(type(host), "table", "Init returns the host frame")

        -- Exactly one frame is made: a plain Frame parented to parent.
        local created = env.calls("CreateFrame")
        assert_eq(#created, 1, "one CreateFrame call")
        assert_eq(created[1].args[1], "Frame", "host kind is Frame")
        assert_eq(created[1].args[2], nil, "host has no global name")
        assert_eq(created[1].args[3], parent, "host is parented to parent")

        -- The host is stretched over the parent and hidden at once.
        local stretched = env.calls("SetAllPoints")
        assert_eq(#stretched, 1, "one SetAllPoints call")
        assert_eq(stretched[1].frame, host, "SetAllPoints on the host")
        assert_eq(stretched[1].args[1], parent, "SetAllPoints covers parent")

        local hides = env.calls("Hide")
        assert_eq(#hides, 1, "one Hide call")
        assert_eq(hides[1].frame, host, "Hide on the host")

        -- A second call returns the same host and does nothing at all.
        env.clear()
        assert_eq(env.secure.Init(parent), host, "repeat Init is the host")
        assert_eq(#env.log, 0, "repeat Init makes nothing and calls nothing")
    end)
end

function tests.InitMakesNothingInCombat(ns, assert_eq)
    fakes.run(function(env)
        env.combat = true
        -- Combat lockdown forbids creating the host, so the call must
        -- return nil without touching any frame.
        assert_eq(env.secure.Init({}), nil, "no host in combat")
        assert_eq(#env.log, 0, "no creation and no frame calls in combat")
    end)
end

return tests
