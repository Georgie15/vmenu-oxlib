-- Runs build/vMenu/client/integrations.lua with stubbed natives and checks the
-- PSRP War Overseer Mode noclip gate and the drop when the mode ends. Run from
-- the repository root:
--   lua tests/war-overseer-noclip/test_war_overseer_noclip.lua

local stub
stub = setmetatable({}, {
    __index = function() return stub end,
    __call = function() return nil end,
})

local handlers, stateHandlers, threads, exported = {}, {}, {}, {}
local commands, notices = {}, {}
local globalState = {}
local localState = {}
local serverId = 7

local clockinExports = setmetatable({}, {
    __index = function() return function() return false end end,
})

local env = setmetatable({
    GlobalState = globalState,
    LocalPlayer = { state = localState },
    PlayerId = function() return 0 end,
    GetPlayerServerId = function() return serverId end,
    Config = { Notify = function(_, message) notices[#notices + 1] = message end },
    RegisterNetEvent = function() end,
    AddEventHandler = function(name, fn) handlers[name] = fn end,
    AddStateBagChangeHandler = function(key, _, fn) stateHandlers[key] = fn end,
    CreateThread = function(fn) threads[#threads + 1] = coroutine.create(fn) end,
    Wait = coroutine.yield,
    SetTimeout = function(_, fn) fn() end,
    GetConvar = function(_, default) return default end,
    ExecuteCommand = function(command) commands[#commands + 1] = command end,
    TriggerEvent = function(name, ...)
        if handlers[name] then handlers[name](...) end
    end,
    exports = setmetatable({}, {
        __call = function(_, name, fn) exported[name] = fn end,
        __index = function() return clockinExports end,
    }),
}, {
    __index = function(_, key)
        local value = _G[key]
        if value ~= nil then return value end
        return stub
    end,
})

local chunk = assert(loadfile('build/vMenu/client/integrations.lua', 't', env))
chunk()

local function runThreads()
    for _ = 1, 10 do
        local alive = false
        for i, thread in ipairs(threads) do
            if coroutine.status(thread) ~= 'dead' then
                local ok, err = coroutine.resume(thread)
                assert(ok, err)
                alive = true
            end
            threads[i] = thread
        end
        if not alive then return end
    end
end

local function check(condition, label)
    if not condition then error('FAIL: ' .. label, 2) end
    print('PASS: ' .. label)
end

local canDo = exported.canDoInteraction
check(type(canDo) == 'function', 'canDoInteraction is exported')
runThreads()

local function setNoclip(enabled)
    handlers['vMenu:Integrations:Action']('noclip', { enabled = enabled })
end

local function setOverseer(dimension, bagName)
    localState.psrpWarOverseer = dimension
    stateHandlers.psrpWarOverseer(bagName or ('player:%d'):format(serverId), 'psrpWarOverseer', dimension)
    runThreads()
end

-- Not clocked in and not overseeing: no noclip.
check(canDo('noclip') == false, 'no noclip without clock-in or Overseer Mode')

-- Overseer Mode on in the dimension the player is in.
localState.psrpWarDimension = 12
localState.psrpWarOverseer = 12
check(canDo('noclip') == true, 'Overseer Mode allows noclip in its own dimension')
check(canDo('playernames') == false and canDo('playerblips') == false,
    'Overseer Mode does not unlock player names or blips')

localState.psrpWarDimension = 13
check(canDo('noclip') == false, 'Overseer Mode for another dimension allows nothing')
localState.psrpWarDimension = 0
check(canDo('noclip') == false, 'Overseer Mode never allows noclip in the city')
localState.psrpWarDimension = 12

-- Flying as an overseer; a purge starting elsewhere leaves them alone.
setNoclip(true)
globalState.purgeActive = true
stateHandlers.purgeActive()
runThreads()
check(#commands == 0, 'the purge does not drop an overseer flying in a war dimension')
globalState.purgeActive = nil

-- Another player's bag changing does nothing here.
localState.psrpWarOverseer = false
stateHandlers.psrpWarOverseer('player:99', 'psrpWarOverseer', false)
runThreads()
check(#commands == 0, 'another player\'s Overseer Mode does not touch this player')

-- Overseer Mode ends: noclip is dropped once, with a notice.
setOverseer(false)
check(#commands == 1 and commands[1] == 'vMenu:Default:NoClip', 'ending Overseer Mode drops noclip')
check(#notices == 1 and notices[1]:find('War Overseer Mode', 1, true), 'player is told why noclip ended')
check(canDo('noclip') == true, 'leaving noclip is still allowed while it is on')
setNoclip(false)
check(canDo('noclip') == false, 'noclip cannot be turned back on after the mode ends')
setOverseer(false)
check(#commands == 1, 'no toggle once noclip is off')

-- Clocked-in staff keep their own noclip when the mode ends.
handlers['chimera-staff-clockin:clockedIn']({ bypass = false })
runThreads()
setOverseer(12)
setNoclip(true)
setOverseer(false)
check(#commands == 1, 'clocked-in staff keep noclip when Overseer Mode ends')

print('All war overseer noclip checks passed')
