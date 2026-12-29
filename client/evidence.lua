local currentStatusList = {}
local casings = {}
local currentCasing = nil
local bloodDrops = {}
local currentBloodDrop = nil
local fingerprints = {}
local currentFingerprint = 0
local shotAmount = 0

local statusList = {
    fight = locale('evidence.red_hands'),
    widepupils = locale('evidence.wide_pupils'),
    redeyes = locale('evidence.red_eyes'),
    weedsmell = locale('evidence.weed_smell'),
    gunpowder = locale('evidence.gunpowder'),
    chemicals = locale('evidence.chemicals'),
    heavybreath = locale('evidence.heavy_breathing'),
    sweat = locale('evidence.sweat'),
    handbleed = locale('evidence.handbleed'),
    confused = locale('evidence.confused'),
    alcohol = locale('evidence.alcohol'),
    heavyalcohol = locale('evidence.heavy_alcohol'),
    agitated = locale('evidence.agitated'),
}

local ignoredWeapons = {
    [`weapon_unarmed`] = true,
    [`weapon_snowball`] = true,
    [`weapon_stungun`] = true,
    [`weapon_petrolcan`] = true,
    [`weapon_hazardcan`] = true,
    [`weapon_fireextinguisher`] = true,
}

local function dropBulletCasing(weapon, ped)
    local randX = math.random() + math.random(-1, 1)
    local randY = math.random() + math.random(-1, 1)
    local coords = GetOffsetFromEntityInWorldCoords(ped, randX, randY, 0)
    local serial = exports.ox_inventory:getCurrentWeapon().metadata.serial
    TriggerServerEvent('evidence:server:CreateCasing', weapon, serial, coords)
    Wait(300)
end

local function dnaHash(s)
    local h = string.gsub(s, '.', function(c)
        return string.format('%02x', string.byte(c))
    end)
    return h
end

RegisterNetEvent('evidence:client:SetStatus', function(statusId, time)
    if time > 0 and statusList[statusId] then
        if not currentStatusList?[statusId] or currentStatusList[statusId].time < 20 then
            currentStatusList[statusId] = {
                text = statusList[statusId],
                time = time
            }
            exports.qbx_core:Notify(currentStatusList[statusId].text, 'error')
        end
    elseif statusList[statusId] then
        currentStatusList[statusId] = nil
    end
    TriggerServerEvent('evidence:server:UpdateStatus', currentStatusList)
end)

RegisterNetEvent('evidence:client:AddBlooddrop', function(bloodId, citizenid, bloodtype, coords)
    bloodDrops[bloodId] = {
        citizenid = citizenid,
        bloodtype = bloodtype,
        coords = vec3(coords.x, coords.y, coords.z - 0.9)
    }
end)

RegisterNetEvent('evidence:client:RemoveBlooddrop', function(bloodId)
    bloodDrops[bloodId] = nil
    currentBloodDrop = 0
end)

RegisterNetEvent('evidence:client:AddFingerPrint', function(fingerId, fingerprint, coords)
    fingerprints[fingerId] = {
        fingerprint = fingerprint,
        coords = vec3(coords.x, coords.y, coords.z - 0.9)
    }
end)

RegisterNetEvent('evidence:client:RemoveFingerprint', function(fingerId)
    fingerprints[fingerId] = nil
    currentFingerprint = 0
end)

RegisterNetEvent('evidence:client:ClearBlooddropsInArea', function()
    local pos = GetEntityCoords(cache.ped)
    local bloodDropList = {}
    if lib.progressCircle({
            duration = 5000,
            position = 'bottom',
            label = locale('progressbar.blood_clear'),
            useWhileDead = false,
            canCancel = true,
            disable = {
                move = false,
                car = false,
                combat = true,
                mouse = false
            }
        })
    then
        if bloodDrops and next(bloodDrops) then
            for bloodId in pairs(bloodDrops) do
                if #(pos - bloodDrops[bloodId].coords) < 10.0 then
                    bloodDropList[#bloodDropList + 1] = bloodId
                end
            end
            TriggerServerEvent('evidence:server:ClearBlooddrops', bloodDropList)
            exports.qbx_core:Notify(locale('success.blood_clear'), 'success')
        end
    else
        exports.qbx_core:Notify(locale('error.blood_not_cleared'), 'error')
    end
end)

RegisterNetEvent('evidence:client:AddCasing', function(casingId, weapon, coords, serie)
    casings[casingId] = {
        type = weapon,
        serie = serie and serie or locale('evidence.serial_not_visible'),
        coords = vec3(coords.x, coords.y, coords.z - 0.9)
    }
end)

RegisterNetEvent('evidence:client:RemoveCasing', function(casingId)
    casings[casingId] = nil
    currentCasing = 0
end)

RegisterNetEvent('evidence:client:ClearCasingsInArea', function()
    local pos = GetEntityCoords(cache.ped)
    local casingList = {}

    if lib.progressCircle({
            duration = 5000,
            position = 'bottom',
            label = locale('progressbar.bullet_casing'),
            useWhileDead = false,
            canCancel = true,
            disable = {
                move = false,
                car = false,
                combat = true,
                mouse = false,
            }
        })
    then
        if casings and next(casings) then
            for casingId in pairs(casings) do
                if #(pos - casings[casingId].coords) < 10.0 then
                    casingList[#casingList + 1] = casingId
                end
            end
            TriggerServerEvent('evidence:server:ClearCasings', casingList)
            exports.qbx_core:Notify(locale('success.bullet_casing_removed'), 'success')
        end
    else
        exports.qbx_core:Notify(locale('error.bullet_casing_not_removed'), 'error')
    end
end)

local function updateStatus()
    if not LocalPlayer.state.isLoggedIn then return end
    if currentStatusList and next(currentStatusList) then
        for k in pairs(currentStatusList) do
            if currentStatusList[k].time > 0 then
                currentStatusList[k].time -= 10
            else
                currentStatusList[k].time = 0
            end
        end
        TriggerServerEvent('evidence:server:UpdateStatus', currentStatusList)
    end
    if shotAmount > 0 then
        shotAmount = 0
    end
end

CreateThread(function()
    while true do
        Wait(10000)
        updateStatus()
    end
end)

local function onPlayerShooting()
    shotAmount += 1
    if shotAmount > 5 and not currentStatusList?.gunpowder then
        if math.random(1, 10) <= 7 then
            TriggerEvent('evidence:client:SetStatus', 'gunpowder', 200)
        end
    end
    dropBulletCasing(cache.weapon, cache.ped)
end

CreateThread(function() -- Gunpowder Status when shooting
    while true do
        -- A shot only shows for a frame, so it is watched every frame, but only with a gun in hand.
        if cache.weapon and not ignoredWeapons[cache.weapon] then
            if IsPedShooting(cache.ped) then onPlayerShooting() end
            Wait(0)
        else
            Wait(200)
        end
    end
end)

---@param coords vector3
---@return string
local function getStreetLabel(coords)
    local s1, s2 = GetStreetNameAtCoord(coords.x, coords.y, coords.z)
    local street1 = GetStreetNameFromHashKey(s1)
    local street2 = GetStreetNameFromHashKey(s2)
    local streetLabel = street1
    if street2 then
        streetLabel = streetLabel .. ' | ' .. street2
    end
    local sanitized = streetLabel:gsub("%'", "")
    return sanitized
end

local function getPlayerDistanceFromCoords(coords)
    local pos = GetEntityCoords(cache.ped)
    return #(pos - coords)
end

---@param metadata table
local function enrichCasingMetadata(metadata)
    local weapon = exports.qbx_core:GetWeapons()[casings[currentCasing].type]
    if not weapon then return end

    local weaponData = exports.ox_inventory:Items(string.upper(weapon.name))
    if not weaponData?.ammoname then return end

    local ammo = exports.ox_inventory:Items(weaponData.ammoname)
    if ammo?.label then
        metadata.ammolabel = ammo.label
    end
end

local evidenceHint

---Shows the pick-up key for the evidence in reach, as a library key hint. nil takes it away.
---@param text string?
local function setEvidenceHint(text)
    if text == evidenceHint then return end
    evidenceHint = text
    if text then
        lib.showTextUI(text)
    else
        lib.hideTextUI()
    end
end

---@param evidence { coords: vector3 }?
---@return boolean
local function inReach(evidence)
    return evidence ~= nil and getPlayerDistanceFromCoords(evidence.coords) < 1.5
end

---The words still carry the game's colour codes from when they were drawn in the world.
---@param text string
---@return string
local function plain(text)
    return (text:gsub('~%a~', ''))
end

---Shows a key hint for the evidence in reach. On the pick-up key its details are gathered and it
---goes to the inventory. Every frame only with evidence in reach, because of the key; else it sleeps.
CreateThread(function()
    while true do
        local casing = casings[currentCasing or 0]
        local blood = bloodDrops[currentBloodDrop or 0]
        local fingermark = fingerprints[currentFingerprint or 0]
        if not inReach(casing) then casing = nil end
        if not inReach(blood) then blood = nil end
        if not inReach(fingermark) then fingermark = nil end

        if casing or blood or fingermark then
            local pressed = IsControlJustReleased(0, 47)
            local lines = {}

            if casing then
                lines[#lines + 1] = plain(locale('info.bullet_casing', casing.type))
                if pressed then
                    local metadata = {
                        type = locale('info.casing'),
                        street = getStreetLabel(casing.coords),
                        ammotype = casing.type,
                        serie = casing.serie
                    }
                    enrichCasingMetadata(metadata)
                    TriggerServerEvent('evidence:server:AddCasingToInventory', currentCasing, metadata)
                end
            end

            if blood then
                local dna = dnaHash(blood.citizenid)
                lines[#lines + 1] = plain(locale('info.blood_text', dna))
                if pressed then
                    TriggerServerEvent('evidence:server:AddBlooddropToInventory', currentBloodDrop, {
                        type = locale('info.blood'),
                        street = getStreetLabel(blood.coords),
                        dnalabel = dna,
                        bloodtype = blood.bloodtype
                    })
                end
            end

            if fingermark then
                lines[#lines + 1] = plain(locale('info.fingerprint_text'))
                if pressed then
                    TriggerServerEvent('evidence:server:AddFingerprintToInventory', currentFingerprint, {
                        type = locale('info.fingerprint'),
                        street = getStreetLabel(fingermark.coords),
                        fingerprint = fingermark.fingerprint
                    })
                end
            end

            setEvidenceHint(table.concat(lines, '\n'))
            Wait(0)
        else
            setEvidenceHint(nil)
            Wait(200)
        end
    end
end)

local function canDiscoverEvidence()
    return LocalPlayer.state.isLoggedIn
        and QBX.PlayerData.job.type == 'leo'
        and QBX.PlayerData.job.onduty
        and IsPlayerFreeAiming(cache.playerId)
        and cache.weapon == `WEAPON_FLASHLIGHT`
end

---@param evidence table<number, {coords: vector3}>
---@return number? evidenceId
local function getCloseEvidence(evidence)
    local pos = GetEntityCoords(cache.ped, true)
    for evidenceId, v in pairs(evidence) do
        local dist = #(pos - v.coords)
        if dist < 1.5 then
            return evidenceId
        end
    end
end

CreateThread(function()
    while true do
        local closeEvidenceSleep = 1000
        if canDiscoverEvidence() then
            closeEvidenceSleep = 10
            currentCasing = getCloseEvidence(casings) or currentCasing
            currentBloodDrop = getCloseEvidence(bloodDrops) or currentBloodDrop
            currentFingerprint = getCloseEvidence(fingerprints) or currentFingerprint
        end
        Wait(closeEvidenceSleep)
    end
end)