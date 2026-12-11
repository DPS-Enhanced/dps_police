local heli = require 'config.shared'.heli

local FOV_MAX = 80.0
local FOV_MIN = 10.0 -- max zoom level (smaller fov is more zoom)
local ZOOM_SPEED = 2.0 -- camera zoom speed
local LR_SPEED = 3.0 -- speed by which the camera pans left-right
local UD_SPEED = 3.0 -- speed by which the camera pans up-down
local LOOK_EVERY = 200 -- ms between two looks for a vehicle under the sight
local AIM_EVERY = 250 -- ms between two reports of where the light points
local AIM_REACH = 650.0 -- metres the sight reaches for a marker or the light

local toggleHeliCam = 51 -- control id of the button by which to toggle the heliCam mode. Default: INPUT_CONTEXT (E)
local toggleVision = 25 -- control id to toggle vision mode. Default: INPUT_AIM (Right mouse btn)
local toggleRappel = 154 -- control id to rappel out of the heli. Default: INPUT_DUCK (X)
local toggleSpotlight = 74 -- control id to toggle the front spotlight Default: INPUT_VEH_HEADLIGHT (H)
local toggleLockOn = 22 -- control id to lock onto a vehicle with the camera. Default is INPUT_SPRINT (spacebar)

local heliCam = false
local activeCam = nil -- the camera handle while the camera is on
local fov = (FOV_MAX + FOV_MIN) * 0.5

---@enum
local VISION_STATE = {
    normal = 0,
    nightmode = 1,
    thermal = 2,
}

local visionState = VISION_STATE.normal
local scanValue = 0

---@enum
local VEHICLE_LOCK_STATE = {
    dormant = 0,
    scanning = 1,
    locked = 2,
}

local vehicleLockState = VEHICLE_LOCK_STATE.dormant
local vehicleDetected = nil
local lockedOnVehicle = nil
local lockedAt = 0
local plateScanned = false

local markerKind = 1
local displayMode = 0 -- 0 everything, 1 street only, 2 the sight and scan bar only
local lightFollow = false
local aimSent = false
local hover = false
local superHover = false

---@type table<integer, true> model hash -> is a police helicopter
local heliModels = {}
for i = 1, #heli.models do
    heliModels[GetHashKey(heli.models[i]) & 0xFFFFFFFF] = true
end

local MARKER_KINDS = {
    { word = 'Suspect', label = 'info.heli_marker_suspect', blipColour = 1, rgb = { 229, 56, 59 } },
    { word = 'Officer down', label = 'info.heli_marker_officer', blipColour = 17, rgb = { 255, 138, 61 } },
    { word = 'Perimeter', label = 'info.heli_marker_perimeter', blipColour = 5, rgb = { 255, 194, 74 } },
    { word = 'Marker', label = 'info.heli_marker_generic', blipColour = 3, rgb = { 80, 160, 255 } },
}

local function isPlayerInPoliceHeli()
    return cache.vehicle and heliModels[GetEntityModel(cache.vehicle) & 0xFFFFFFFF] or false
end

local function isOfficerOnDuty()
    if not LocalPlayer.state.isLoggedIn then return false end
    local job = QBX.PlayerData and QBX.PlayerData.job
    return job and job.type == 'leo' and job.onduty or false
end

local function isHeliHighEnough(vehicle)
    return GetEntityHeightAboveGround(vehicle) > heli.minHeight
end

local function isHeliHealthy(vehicle)
    return GetHeliMainRotorHealth(vehicle) > 0 and GetHeliTailRotorHealth(vehicle) > 0 and GetVehicleEngineHealth(vehicle) > 300
end

local function click()
    PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
end

local function changeVision()
    click()
    if visionState == VISION_STATE.normal then
        SetNightvision(true)
    elseif visionState == VISION_STATE.nightmode then
        SetNightvision(false)
        SetSeethrough(true)
    elseif visionState == VISION_STATE.thermal then
        SetSeethrough(false)
    else
        error('Unexpected visionState ' .. json.encode(visionState))
    end
    visionState = (visionState + 1) % 3
end

local function hideHudThisFrame()
    HideHelpTextThisFrame()
    HideHudAndRadarThisFrame()

    local hudComponents = {1, 2, 3, 4, 13, 11, 12, 15, 18, 19}
    for _, component in ipairs(hudComponents) do
        HideHudComponentThisFrame(component)
    end
end

local function checkInputRotation(cam, zoomValue)
    local rightAxisX = GetDisabledControlNormal(0, 220)
    local rightAxisY = GetDisabledControlNormal(0, 221)
    local rotation = GetCamRot(cam, 2)
    if rightAxisX == 0.0 and rightAxisY == 0.0 then return end

    local zoomFactor = zoomValue + 0.1
    local newZ = rotation.z - rightAxisX * UD_SPEED * zoomFactor
    local newY = rightAxisY * -1.0 * LR_SPEED * zoomFactor
    local newX = math.max(math.min(20.0, rotation.x + newY), -89.5)
    SetCamRot(cam, newX, 0.0, newZ, 2)
end

local function handleZoom(cam)
    if IsControlJustPressed(0, 241) then -- Scrollup
        fov = math.max(fov - ZOOM_SPEED, FOV_MIN)
        PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
    end
    if IsControlJustPressed(0, 242) then -- ScrollDown
        fov = math.min(fov + ZOOM_SPEED, FOV_MAX)
        PlaySoundFrontend(-1, 'NAV_UP_DOWN', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
    end
    local currentFov = GetCamFov(cam)
    if math.abs(fov - currentFov) < 0.1 then -- the difference is too small, just set the value directly to avoid unneeded updates to FOV of order 10^-5
        fov = currentFov
    end
    SetCamFov(cam, currentFov + (fov - currentFov) * 0.05) -- Smoothing of camera zoom
end

local function rotAnglesToVec(rot) -- input vector3
    local z = math.rad(rot.z)
    local x = math.rad(rot.x)
    local num = math.abs(math.cos(x))
    return vector3(-math.sin(z) * num, math.cos(z) * num, math.sin(x))
end

local function getVehicleInView(cam)
    local coords = GetCamCoord(cam)
    local forwardVector = coords + (rotAnglesToVec(GetCamRot(cam, 2)) * 400.0)
    local rayHandle = CastRayPointToPoint(coords.x, coords.y, coords.z, forwardVector.x, forwardVector.y, forwardVector.z, 10, cache.vehicle, 0)
    local _, _, _, _, entityHit = GetRaycastResult(rayHandle)
    return entityHit <= 0 and nil or IsEntityAVehicle(entityHit) and entityHit
end

---The point on the ground the sight is on, or the locked vehicle.
---@param cam integer
---@return vector3?
local function getAimPoint(cam)
    if lockedOnVehicle and DoesEntityExist(lockedOnVehicle) then
        return GetEntityCoords(lockedOnVehicle)
    end

    local coords = GetCamCoord(cam)
    local target = coords + (rotAnglesToVec(GetCamRot(cam, 2)) * AIM_REACH)
    local handle = StartExpensiveSynchronousShapeTestLosProbe(coords.x, coords.y, coords.z, target.x, target.y, target.z, 17, cache.vehicle, 4)
    local _, hit, hitCoords = GetShapeTestResult(handle)
    return hit == 1 and hitCoords or nil
end

local function renderVehicleInfo(vehicle)
    local pos = GetEntityCoords(vehicle)
    local model = GetEntityModel(vehicle)
    local vehName = GetLabelText(GetDisplayNameFromVehicleModel(model))
    local licensePlate = qbx.getVehiclePlate(vehicle)
    local speed = math.ceil(GetEntitySpeed(vehicle) * 3.6)
    local street1, street2 = GetStreetNameAtCoord(pos.x, pos.y, pos.z)
    local streetLabel = GetStreetNameFromHashKey(street1)
    if street2 ~= 0 then
        streetLabel = streetLabel .. ' | ' .. GetStreetNameFromHashKey(street2)
    end
    SendNUIMessage({
        type = 'heliupdateinfo',
        model = vehName,
        plate = licensePlate,
        speed = speed,
        street = streetLabel,
    })
end

-- The plate of the locked vehicle is checked by the server, once for each lock.
local function scanPlate(vehicle)
    plateScanned = true
    if not NetworkGetEntityIsNetworked(vehicle) then return end

    lib.callback('police:server:heliPlateScan', false, function(result)
        if not result or lockedOnVehicle ~= vehicle then return end
        SendNUIMessage({ type = 'heliplate', flagged = result.flagged })
        PlaySoundFrontend(-1, result.flagged and 'TIMER_STOP' or 'SELECT', result.flagged and 'HUD_MINI_GAME_SOUNDSET' or 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
    end, NetworkGetNetworkIdFromEntity(vehicle))
end

local function onLocked(vehicle)
    click()
    lockedOnVehicle = vehicle
    vehicleLockState = VEHICLE_LOCK_STATE.locked
    lockedAt = GetGameTimer()
    plateScanned = false
    SendNUIMessage({ type = 'heliplate' })

    if heli.autoWaypoint then
        local coords = GetEntityCoords(vehicle)
        SetNewWaypoint(coords.x, coords.y)
        PlaySoundFrontend(-1, 'WAYPOINT_SET', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
    end
end

local function heliCamThread()
    CreateThread(function()
        local sleep
        while heliCam do
            sleep = 0
            if vehicleLockState == VEHICLE_LOCK_STATE.scanning then
                if scanValue < 100 then
                    scanValue += 1
                    SendNUIMessage({
                        type = 'heliscan',
                        scanvalue = scanValue,
                    })
                    if scanValue == 100 then
                        onLocked(vehicleDetected)
                    end
                    sleep = 10
                end
            elseif vehicleLockState == VEHICLE_LOCK_STATE.locked then
                scanValue = 100
                if lockedOnVehicle and DoesEntityExist(lockedOnVehicle) then
                    renderVehicleInfo(lockedOnVehicle)
                    if heli.plateScan and not plateScanned and GetGameTimer() - lockedAt >= heli.plateScanSeconds * 1000 then
                        scanPlate(lockedOnVehicle)
                    end
                end
                sleep = 100
            else
                scanValue = 0
                sleep = 500
            end
            Wait(sleep)
        end
    end)
end

local function unlockCam(cam)
    click()
    lockedOnVehicle = nil
    local rot = GetCamRot(cam, 2) -- All this because I can't seem to get the camera unlocked from the entity
    fov = GetCamFov(cam)
    local oldCam = cam
    DestroyCam(oldCam, false)
    local newCam = CreateCam('DEFAULT_SCRIPTED_FLY_CAMERA', true)
    AttachCamToEntity(newCam, cache.vehicle, 0.0, 0.0, -1.5, true)
    SetCamRot(newCam, rot.x, rot.y, rot.z, 2)
    SetCamFov(newCam, fov)
    RenderScriptCams(true, false, 0, true, false)
    vehicleLockState = VEHICLE_LOCK_STATE.dormant
    scanValue = 0
    SendNUIMessage({
        type = 'disablescan',
    })
    return newCam
end

local function turnOffCam()
    click()
    heliCam = false
    vehicleLockState = VEHICLE_LOCK_STATE.dormant
    scanValue = 0
    SendNUIMessage({
        type = 'disablescan',
    })
    SendNUIMessage({
        type = 'heliclose',
    })
end

-- Key bindings. Each does nothing outside a police helicopter, so the same keys stay free
-- for whatever else uses them on foot or in a car.

---@type table<string, table>
local binds = {}

---@param name string
---@return string key the key the player has it on now
local function keyOf(name)
    local bind = binds[name]
    if not bind then return '' end
    local ok, key = pcall(function() return bind:getCurrentKey() end)
    return ok and key and key ~= '' and key or bind.defaultKey
end

local function sendHints()
    local hints = {
        { key = 'E', word = 'Camera' },
        { key = 'RMB', word = 'Vision' },
        { key = 'SPACE', word = 'Unlock' },
    }
    if binds.marker then
        hints[#hints + 1] = { key = keyOf('marker'), word = 'Marker' }
        hints[#hints + 1] = { key = keyOf('markerKind'), word = 'Marker kind' }
    end
    hints[#hints + 1] = { key = keyOf('lightFollow'), word = 'Light follows' }
    hints[#hints + 1] = { key = keyOf('display'), word = 'Display' }

    SendNUIMessage({ type = 'helihints', hints = hints })
end

local function sendMarkerKind()
    SendNUIMessage({ type = 'helimarker', kind = MARKER_KINDS[markerKind].word })
end

local function placeMarker()
    if not heliCam or not activeCam or not isOfficerOnDuty() then return end
    local coords = getAimPoint(activeCam)
    if not coords then return end
    TriggerServerEvent('police:server:heliMarker', markerKind, coords)
    PlaySoundFrontend(-1, 'WAYPOINT_SET', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
end

local function cycleMarkerKind()
    if not heliCam then return end
    markerKind = markerKind % #MARKER_KINDS + 1
    click()
    sendMarkerKind()
end

local function cycleDisplay()
    if not heliCam then return end
    displayMode = (displayMode + 1) % 3
    click()
    SendNUIMessage({ type = 'helimode', mode = displayMode })
end

local function stopAim()
    if not aimSent then return end
    aimSent = false
    TriggerServerEvent('police:server:heliAim', nil)
end

local function toggleLightFollow()
    if not isPlayerInPoliceHeli() or not isOfficerOnDuty() then return end
    lightFollow = not lightFollow
    click()
    exports.qbx_core:Notify(locale(lightFollow and 'info.heli_follow_on' or 'info.heli_follow_off'), 'inform')
    if not lightFollow then stopAim() end
end

---@param hold boolean true for super hover: hold still. false: hold height only.
local function startHover(hold)
    local vehicle = cache.vehicle
    if hold then superHover = true hover = false else hover = true superHover = false end
    click()
    exports.qbx_core:Notify(locale(hold and 'info.heli_super_on' or 'info.heli_hover_on'), 'inform')

    CreateThread(function()
        local function on() return hold and superHover or (not hold and hover) end

        while on() and cache.vehicle == vehicle and cache.seat == -1 and isHeliHealthy(vehicle) do
            if hold then
                SetEntityVelocity(vehicle, 0.0, 0.0, 0.0)
            else
                local velocity = GetEntityVelocity(vehicle)
                SetEntityVelocity(vehicle, velocity.x, velocity.y, 0.0)
            end
            Wait(0)
        end

        -- Ended by itself: the pilot left the seat or the helicopter took damage.
        if on() then
            if hold then superHover = false else hover = false end
            exports.qbx_core:Notify(locale('info.heli_hover_off'), 'inform')
        end
    end)
end

---@param hold boolean
local function toggleHover(hold)
    if not isPlayerInPoliceHeli() or not isOfficerOnDuty() then return end

    if (hold and superHover) or (not hold and hover) then
        if hold then superHover = false else hover = false end
        click()
        exports.qbx_core:Notify(locale('info.heli_hover_off'), 'inform')
        return
    end

    if cache.seat ~= -1 then
        exports.qbx_core:Notify(locale('info.heli_pilot_only'), 'error')
        return
    end

    if hold and GetEntitySpeed(cache.vehicle) * 2.236936 > heli.superHoverMaxSpeed then
        exports.qbx_core:Notify(locale('info.heli_too_fast'), 'error')
        return
    end

    startHover(hold)
end

if heli.markers then
    binds.marker = lib.addKeybind({
        name = 'dps_heli_marker',
        description = 'Police helicopter: drop a marker',
        defaultKey = heli.keys.marker,
        onPressed = placeMarker,
    })
    binds.markerKind = lib.addKeybind({
        name = 'dps_heli_marker_kind',
        description = 'Police helicopter: next marker kind',
        defaultKey = heli.keys.markerKind,
        onPressed = cycleMarkerKind,
    })
end

if heli.hover then
    binds.hover = lib.addKeybind({
        name = 'dps_heli_hover',
        description = 'Police helicopter: hold height',
        defaultKey = heli.keys.hover,
        onPressed = function() toggleHover(false) end,
    })
end

if heli.superHover then
    binds.superHover = lib.addKeybind({
        name = 'dps_heli_super_hover',
        description = 'Police helicopter: hold position',
        defaultKey = heli.keys.superHover,
        onPressed = function() toggleHover(true) end,
    })
end

binds.lightFollow = lib.addKeybind({
    name = 'dps_heli_light_follow',
    description = 'Police helicopter: light follows the camera',
    defaultKey = heli.keys.lightFollow,
    onPressed = toggleLightFollow,
})

binds.display = lib.addKeybind({
    name = 'dps_heli_display',
    description = 'Police helicopter: camera display',
    defaultKey = heli.keys.display,
    onPressed = cycleDisplay,
})

-- The spotlight. Its state lives on the helicopter, set by the server, so every player near it
-- sees the same light, and a player who comes near later sees it too.

---@type table<integer, vector3> helicopter -> the point its light is held on
local aimed = {}
local aimThread = false

local function drawAimedLights()
    if aimThread then return end
    aimThread = true

    CreateThread(function()
        while next(aimed) do
            for vehicle, target in pairs(aimed) do
                if DoesEntityExist(vehicle) then
                    local origin = GetEntityCoords(vehicle) - vector3(0.0, 0.0, 1.2)
                    local dir = target - origin
                    local length = #dir
                    if length > 1.0 then
                        dir = dir / length
                        DrawSpotLight(origin.x, origin.y, origin.z, dir.x, dir.y, dir.z, 255, 255, 255, length + 60.0, 10.0, 0.0, 7.0, 1.0)
                    end
                else
                    aimed[vehicle] = nil
                end
            end
            Wait(0)
        end
        aimThread = false
    end)
end

AddStateBagChangeHandler('heliSpotlight', nil, function(bagName, _, value)
    local vehicle = GetEntityFromStateBagName(bagName)
    if vehicle == 0 then return end
    SetVehicleSearchlight(vehicle, value == true and not aimed[vehicle], false)
end)

AddStateBagChangeHandler('heliAim', nil, function(bagName, _, value)
    local vehicle = GetEntityFromStateBagName(bagName)
    if vehicle == 0 then return end

    if value then
        aimed[vehicle] = value
        SetVehicleSearchlight(vehicle, false, false)
        drawAimedLights()
    else
        aimed[vehicle] = nil
        SetVehicleSearchlight(vehicle, Entity(vehicle).state.heliSpotlight == true, false)
    end
end)

-- Ground markers, sent by the server to every officer on duty.

---@type table<integer, { coords: vector3, kind: integer, blip: integer, expires: integer }>
local markers = {}
local markerThread = false

local function removeMarker(id)
    local marker = markers[id]
    if not marker then return end
    if DoesBlipExist(marker.blip) then RemoveBlip(marker.blip) end
    markers[id] = nil
end

local function drawMarkers()
    if markerThread then return end
    markerThread = true

    CreateThread(function()
        while next(markers) do
            local now = GetGameTimer()
            for id, marker in pairs(markers) do
                if now > marker.expires then
                    removeMarker(id)
                else
                    local rgb = MARKER_KINDS[marker.kind].rgb
                    DrawMarker(1, marker.coords.x, marker.coords.y, marker.coords.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
                        2.0, 2.0, 50.0, rgb[1], rgb[2], rgb[3], 110, false, false, 2, false, nil, nil, false)
                end
            end
            Wait(0)
        end
        markerThread = false
    end)
end

RegisterNetEvent('police:client:heliMarker', function(id, kind, coords, seconds)
    if GetInvokingResource() then return end
    if type(id) ~= 'number' or type(coords) ~= 'vector3' or not MARKER_KINDS[kind] then return end
    removeMarker(id)

    local info = MARKER_KINDS[kind]
    local blip = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(blip, 458)
    SetBlipColour(blip, info.blipColour)
    SetBlipScale(blip, 1.0)
    SetBlipAsShortRange(blip, false)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(locale(info.label))
    EndTextCommandSetBlipName(blip)

    markers[id] = {
        coords = coords,
        kind = kind,
        blip = blip,
        expires = GetGameTimer() + (tonumber(seconds) or 60) * 1000,
    }
    PlaySoundFrontend(-1, 'WAYPOINT_SET', 'HUD_FRONTEND_DEFAULT_SOUNDSET', false)
    drawMarkers()
end)

RegisterNetEvent('police:client:heliMarkerGone', function(id)
    if GetInvokingResource() then return end
    removeMarker(id)
end)

local function handleInVehicle()
    if not isOfficerOnDuty() then return end

    if isHeliHighEnough(cache.vehicle) then
        if IsControlJustPressed(0, toggleHeliCam) then -- Toggle Helicam
            click()
            heliCam = true
            heliCamThread()
            SendNUIMessage({
                type = 'heliopen',
            })
            sendHints()
            sendMarkerKind()
            SendNUIMessage({ type = 'helimode', mode = displayMode })
        end

        if IsControlJustPressed(0, toggleRappel) and (cache.seat == 1 or cache.seat == 2) then -- Initiate rappel
            click()
            TaskRappelFromHeli(cache.ped, 1)
        end
    end

    if IsControlJustPressed(0, toggleSpotlight) and (cache.seat == -1 or cache.seat == 0) then
        TriggerServerEvent('police:server:heliSpotlight', Entity(cache.vehicle).state.heliSpotlight ~= true)
        click()
    end

    if heliCam then
        SetTimecycleModifier('heliGunCam')
        SetTimecycleModifierStrength(0.3)
        local scaleform = lib.requestScaleformMovie('HELI_CAM')
        local cam = CreateCam('DEFAULT_SCRIPTED_FLY_CAMERA', true)
        AttachCamToEntity(cam, cache.vehicle, 0.0, 0.0, -1.5, true)
        SetCamRot(cam, 0.0, 0.0, GetEntityHeading(cache.vehicle), 2)
        SetCamFov(cam, fov)
        RenderScriptCams(true, false, 0, true, false)
        PushScaleformMovieFunction(scaleform, 'SET_CAM_LOGO')
        PushScaleformMovieFunctionParameterInt(0) -- 0 for nothing, 1 for LSPD logo
        PopScaleformMovieFunctionVoid()
        lockedOnVehicle = nil
        activeCam = cam

        local nextLook, nextAim = 0, 0
        while heliCam and not IsEntityDead(cache.ped) and cache.vehicle and isHeliHighEnough(cache.vehicle) do
            local now = GetGameTimer()

            if IsControlJustPressed(0, toggleHeliCam) then -- Toggle Helicam
                turnOffCam()
            end
            if IsControlJustPressed(0, toggleVision) then
                changeVision()
            end
            local zoomValue = 0
            if lockedOnVehicle then
                if DoesEntityExist(lockedOnVehicle) then
                    PointCamAtEntity(cam, lockedOnVehicle, 0.0, 0.0, 0.0, true)
                    if IsControlJustPressed(0, toggleLockOn) then
                        cam = unlockCam(cam)
                        activeCam = cam
                    end
                else
                    vehicleLockState = VEHICLE_LOCK_STATE.dormant
                    SendNUIMessage({
                        type = 'disablescan',
                    })
                    lockedOnVehicle = nil -- Cam will auto unlock when entity doesn't exist anyway
                end
            else
                zoomValue = (1.0 / (FOV_MAX - FOV_MIN)) * (fov - FOV_MIN)
                checkInputRotation(cam, zoomValue)
                if now >= nextLook then
                    nextLook = now + LOOK_EVERY
                    vehicleDetected = getVehicleInView(cam)
                    vehicleLockState = vehicleDetected and DoesEntityExist(vehicleDetected) and VEHICLE_LOCK_STATE.scanning or VEHICLE_LOCK_STATE.dormant
                end
            end

            if lightFollow and now >= nextAim and Entity(cache.vehicle).state.heliSpotlight == true then
                nextAim = now + AIM_EVERY
                local point = getAimPoint(cam)
                if point then
                    aimSent = true
                    TriggerServerEvent('police:server:heliAim', point)
                end
            end

            handleZoom(cam)
            hideHudThisFrame()
            PushScaleformMovieFunction(scaleform, 'SET_ALT_FOV_HEADING')
            PushScaleformMovieFunctionParameterFloat(GetEntityCoords(cache.vehicle).z)
            PushScaleformMovieFunctionParameterFloat(zoomValue)
            PushScaleformMovieFunctionParameterFloat(GetCamRot(cam, 2).z)
            PopScaleformMovieFunctionVoid()
            DrawScaleformMovieFullscreen(scaleform, 255, 255, 255, 255, 0)
            Wait(0)
        end

        if heliCam then
            -- The loop ended by itself: the officer died, left the helicopter or it came down.
            heliCam = false
            vehicleLockState = VEHICLE_LOCK_STATE.dormant
            scanValue = 0
            SendNUIMessage({ type = 'heliclose' })
        end
        activeCam = nil
        lockedOnVehicle = nil
        stopAim()
        ClearTimecycleModifier()
        fov = (FOV_MAX + FOV_MIN) * 0.5 -- reset to starting zoom level
        RenderScriptCams(false, false, 0, true, false) -- Return to gameplay camera
        SetScaleformMovieAsNoLongerNeeded(scaleform) -- Cleanly release the scaleform
        DestroyCam(cam, false)
        SetNightvision(false)
        SetSeethrough(false)
        visionState = VISION_STATE.normal
    end
end

AddEventHandler('ox_lib:cache:vehicle', function()
    CreateThread(function()
        if not isPlayerInPoliceHeli() then return end
        while cache.vehicle do
            handleInVehicle()
            Wait(0)
        end
    end)
end)
