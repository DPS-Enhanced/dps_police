-- The police helicopter, server side: spotlight, light aim, ground markers and the plate scan.
-- Every request comes from a player's game, so each one is checked here: an on-duty officer,
-- sitting in a police helicopter, asking about something within reach of it.

local config = require 'config.shared'.heli

---@type table<integer, true> model hash -> is a police helicopter
local heliModels = {}
for i = 1, #config.models do
    heliModels[GetHashKey(config.models[i]) & 0xFFFFFFFF] = true
end

---@type table<string, table<integer, integer>> kind of request -> source -> GetGameTimer() of the last one
local lastRequest = {}

---Has this player sent this kind of request too recently?
---@param kind string
---@param src integer
---@param gapMs integer
---@return boolean tooSoon
local function tooSoon(kind, src, gapMs)
    local sent = lastRequest[kind]
    if not sent then
        sent = {}
        lastRequest[kind] = sent
    end

    local now = GetGameTimer()
    if sent[src] and now - sent[src] < gapMs then return true end
    sent[src] = now
    return false
end

---The helicopter this player is working from, if they may use its tools.
---@param src integer
---@param frontOnly boolean? true when only the pilot or co-pilot may ask
---@return integer? vehicle
local function officerHeli(src, frontOnly)
    local player = exports.qbx_core:GetPlayer(src)
    if not player or not IsLeoAndOnDuty(player) then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end

    local vehicle = GetVehiclePedIsIn(ped, false)
    if not vehicle or vehicle == 0 then return end
    if not heliModels[GetEntityModel(vehicle) & 0xFFFFFFFF] then return end

    if frontOnly and GetPedInVehicleSeat(vehicle, -1) ~= ped and GetPedInVehicleSeat(vehicle, 0) ~= ped then
        return
    end

    return vehicle
end

---Is this a real position within reach of the helicopter?
---@param coords any
---@param vehicle integer
---@return boolean
local function withinReach(coords, vehicle)
    if type(coords) ~= 'vector3' then return false end
    if coords.x ~= coords.x or coords.y ~= coords.y or coords.z ~= coords.z then return false end
    return #(coords - GetEntityCoords(vehicle)) <= config.reach
end

-- Spotlight. Kept on the helicopter itself, so every player near it sees the same thing,
-- and a player who arrives later sees it too.
RegisterNetEvent('police:server:heliSpotlight', function(state)
    local src = source --[[@as integer]]
    if tooSoon('spotlight', src, 300) then return end

    local vehicle = officerHeli(src, true)
    if not vehicle then return end

    local ent = Entity(vehicle).state
    ent:set('heliSpotlight', state == true, true)
    if state ~= true then ent:set('heliAim', nil, true) end
end)

-- Where the light points when it follows the camera. nil hands it back to the fixed light.
RegisterNetEvent('police:server:heliAim', function(coords)
    local src = source --[[@as integer]]
    if tooSoon('aim', src, 150) then return end

    local vehicle = officerHeli(src)
    if not vehicle then return end

    local ent = Entity(vehicle).state
    if coords == nil then
        ent:set('heliAim', nil, true)
        return
    end

    if not ent.heliSpotlight or not withinReach(coords, vehicle) then return end
    ent:set('heliAim', coords, true)
end)

-- Ground markers.

---@type table<integer, { id: integer, owner: integer }[]> source -> their markers, oldest first
local markersOf = {}
local nextMarkerId = 0

---@param id integer
local function removeMarker(id)
    for src, list in pairs(markersOf) do
        for i = #list, 1, -1 do
            if list[i].id == id then
                table.remove(list, i)
                if #list == 0 then markersOf[src] = nil end
                for _, player in pairs(exports.qbx_core:GetQBPlayers()) do
                    if IsLeoAndOnDuty(player) then
                        TriggerClientEvent('police:client:heliMarkerGone', player.PlayerData.source, id)
                    end
                end
                return
            end
        end
    end
end

RegisterNetEvent('police:server:heliMarker', function(kind, coords)
    local src = source --[[@as integer]]
    if not config.markers then return end

    local vehicle = officerHeli(src)
    if not vehicle then return end

    kind = type(kind) == 'number' and math.tointeger(kind) or nil
    if not kind or kind < 1 or kind > 4 then return end
    if not withinReach(coords, vehicle) then return end
    if tooSoon('marker', src, config.markerGap * 1000) then return end

    local list = markersOf[src]
    if not list then
        list = {}
        markersOf[src] = list
    end
    if #list >= config.markerLimit then
        removeMarker(list[1].id)
        list = markersOf[src] or {}
        markersOf[src] = list
    end

    nextMarkerId += 1
    local id = nextMarkerId
    list[#list + 1] = { id = id, owner = src }

    for _, player in pairs(exports.qbx_core:GetQBPlayers()) do
        if IsLeoAndOnDuty(player) then
            TriggerClientEvent('police:client:heliMarker', player.PlayerData.source, id, kind, coords, config.markerSeconds)
        end
    end

    SetTimeout(config.markerSeconds * 1000, function()
        removeMarker(id)
    end)
end)

-- Plate scan. The player's game says which vehicle the camera is locked on. The server reads
-- the plate itself and checks it against its own list.

---@type table<string, integer> plate -> os.time() of the last call raised for it
local plateCalls = {}

lib.callback.register('police:server:heliPlateScan', function(src, netId)
    if not config.plateScan then return end
    if tooSoon('plate', src, 2000) then return end

    local heli = officerHeli(src)
    if not heli then return end

    if type(netId) ~= 'number' then return end
    local vehicle = NetworkGetEntityFromNetworkId(netId)
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) or GetEntityType(vehicle) ~= 2 then return end

    local coords = GetEntityCoords(vehicle)
    if not withinReach(coords, heli) then return end

    local plate = (GetVehicleNumberPlateText(vehicle) or ''):gsub('[^%w ]', ''):gsub('^%s+', ''):gsub('%s+$', '')
    if plate == '' then return end

    local flagged = IsPlateFlagged(plate) and true or false
    if flagged then
        local now = os.time()
        if now - (plateCalls[plate] or 0) >= 60 then
            plateCalls[plate] = now
            RaisePoliceCall({
                coords = coords,
                text = locale('info.heli_plate_flagged') .. ': ' .. plate,
                code = '10-60',
                priority = 2,
            })
        end
    end

    return { plate = plate, flagged = flagged }
end)

AddEventHandler('playerDropped', function()
    local src = source --[[@as integer]]
    for _, sent in pairs(lastRequest) do sent[src] = nil end

    local list = markersOf[src]
    if not list then return end
    for i = #list, 1, -1 do
        removeMarker(list[i].id)
    end
end)
