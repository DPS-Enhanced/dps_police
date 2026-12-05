-- Cop car trunks, the server side: checks the player is really at a traffic police car,
-- keeps each trunk to one robbery, hands out what is inside, and raises the police call.

local shared = (require 'config.shared').copTrunk
local loot = (require 'config.server').copTrunk

if not shared or not shared.enabled then return end

local MODELS = {}
for _, name in ipairs(shared.models) do MODELS[joaat(name)] = true end

local REACH <const> = 6.0        -- metres from the car's middle; the client checks the trunk itself
local STARTED_WITHIN <const> = 120000 -- a search must follow a started break-in within this many ms

local started = {} -- source -> { netId, at }

---@return integer? vehicle the traffic police car this player is standing at
local function copCarAt(src, netId)
    local vehicle = NetworkGetEntityFromNetworkId(netId)
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return end
    if not MODELS[GetEntityModel(vehicle)] then return end
    local ped = GetPlayerPed(src)
    if #(GetEntityCoords(ped) - GetEntityCoords(vehicle)) > REACH then return end
    return vehicle
end

---Picks one entry from a list by its weight.
local function pick(list)
    local total = 0
    for _, entry in ipairs(list) do total = total + entry.weight end
    local roll = math.random() * total
    for _, entry in ipairs(list) do
        roll = roll - entry.weight
        if roll <= 0 then return entry end
    end
    return list[#list]
end

---An officer (the game's own) sits in the car.
local function officerInside(vehicle)
    for seat = -1, 2 do
        local ped = GetPedInVehicleSeat(vehicle, seat)
        if ped ~= 0 and not IsPedAPlayer(ped) then return true end
    end
    return false
end

RegisterNetEvent('dps_police:server:copTrunkStarted', function(netId)
    local src = source --[[@as integer]]
    local vehicle = copCarAt(src, netId)
    if not vehicle or Entity(vehicle).state.copTrunkRobbed then return end
    if exports.ox_inventory:Search(src, 'count', shared.item) == 0 then return end
    started[src] = { netId = netId, at = GetGameTimer() }

    if officerInside(vehicle) or math.random() < loot.alertChance then
        RaisePoliceCall({
            coords = GetEntityCoords(vehicle),
            text = locale('info.coptrunk_alert'),
            code = '10-31',
            priority = 2,
        })
    end
end)

RegisterNetEvent('dps_police:server:copTrunkFailed', function()
    local src = source --[[@as integer]]
    started[src] = nil
    if math.random() < shared.breakChance and exports.ox_inventory:RemoveItem(src, shared.item, 1) then
        exports.qbx_core:Notify(src, locale('error.coptrunk_lockpick_broke'), 'error')
    else
        exports.qbx_core:Notify(src, locale('error.coptrunk_failed'), 'error')
    end
end)

RegisterNetEvent('dps_police:server:copTrunkSearched', function(netId)
    local src = source --[[@as integer]]
    local start = started[src]
    started[src] = nil
    -- The search must follow this player's own break-in at this same car, a moment ago.
    if not start or start.netId ~= netId or GetGameTimer() - start.at > STARTED_WITHIN then return end
    local vehicle = copCarAt(src, netId)
    if not vehicle then return end
    local state = Entity(vehicle).state
    if state.copTrunkRobbed then
        return exports.qbx_core:Notify(src, locale('error.coptrunk_empty'), 'error')
    end
    state:set('copTrunkRobbed', true, true)

    local found = {}
    for _ = 1, math.random(loot.ammoBoxes.min, loot.ammoBoxes.max) do
        local ammo = pick(loot.ammo)
        local count = math.random(ammo.count[1], ammo.count[2])
        if exports.ox_inventory:AddItem(src, ammo.item, count) then
            found[#found + 1] = ('%dx %s'):format(count, ammo.item)
        end
    end
    if math.random() < loot.gunChance then
        local gun = pick(loot.guns)
        if exports.ox_inventory:AddItem(src, gun.item, 1) then
            found[#found + 1] = gun.item
        end
    end

    if #found == 0 then
        return exports.qbx_core:Notify(src, locale('error.coptrunk_no_room'), 'error')
    end
    exports.qbx_core:Notify(src, locale('success.coptrunk_found'), 'success')
    if GetResourceState('dps_core') == 'started' then
        pcall(function()
            exports.dps_core:Log(('[dps_police] cop car trunk robbed by %d: %s'):format(src, table.concat(found, ', ')), 'info')
        end)
    end
end)

AddEventHandler('playerDropped', function()
    started[source] = nil
end)
