-- Cop car trunks: the game's own traffic police cars are locked to players (dps_vehiclekeys),
-- but their trunk can be broken into with a lockpick for ammo, and now and then a police gun.
-- The server decides what is inside, keeps a trunk to one robbery, and raises the call.

local config = require 'config.shared'
local trunk = config.copTrunk

if not trunk or not trunk.enabled then return end

local busy = false

---A traffic police car: one of the models, made by the game, not by a script (a player
---officer's car is a script's car and is never robbed this way).
---@param vehicle integer
---@return boolean
local function isTrafficCopCar(vehicle)
    return DoesEntityExist(vehicle)
        and not IsEntityAMissionEntity(vehicle)
        and not Entity(vehicle).state.copTrunkRobbed
end

---Plays the lockpick. dps_minigames when it runs, the ox_lib skill check when it does not.
---@return boolean
local function pickTheLock()
    if GetResourceState('dps_minigames') == 'started' then
        local ok, passed = pcall(function()
            return exports.dps_minigames:Lockpick({ difficulty = trunk.game })
        end)
        if ok then return passed == true end
        lib.print.warn(('dps_minigames Lockpick did not run, using the skill check: %s'):format(passed))
    end
    return lib.skillCheck({ 'easy', 'medium', 'medium' }, { 'w', 'a', 's', 'd' })
end

local function breakIn(vehicle)
    if busy then return end
    if exports.ox_inventory:Search('count', trunk.item) == 0 then
        return exports.qbx_core:Notify(locale('error.coptrunk_no_lockpick'), 'error')
    end
    busy = true
    local netId = NetworkGetNetworkIdFromEntity(vehicle)
    TriggerServerEvent('dps_police:server:copTrunkStarted', netId)

    if not pickTheLock() then
        TriggerServerEvent('dps_police:server:copTrunkFailed')
        busy = false
        return
    end

    SetVehicleDoorOpen(vehicle, 5, false, false)
    local searched = lib.progressCircle({
        duration = trunk.searchMs,
        label = locale('progressbar.coptrunk_search'),
        position = 'bottom',
        useWhileDead = false,
        canCancel = true,
        disable = { car = true, move = true, combat = true },
        anim = { dict = 'amb@prop_human_bum_bin@idle_b', clip = 'idle_d', flag = 1 },
    })
    if searched then
        TriggerServerEvent('dps_police:server:copTrunkSearched', netId)
    end
    SetVehicleDoorShut(vehicle, 5, false)
    busy = false
end

exports.ox_target:addModel(trunk.models, {
    {
        name = 'dps_police_coptrunk',
        icon = 'fa-solid fa-box-open',
        label = locale('info.coptrunk_break_in'),
        bones = { 'boot' },
        distance = trunk.distance,
        canInteract = function(entity)
            return not busy and isTrafficCopCar(entity)
        end,
        onSelect = function(data)
            breakIn(data.entity)
        end,
    },
})
