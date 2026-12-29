local sharedConfig = require 'config.shared'
local playerStatus = {}
local casings = {}
local bloodDrops = {}
local fingerDrops = {}
Plates = {}
IsUsingXTPrison = GetResourceState('xt-prison'):find('start')

---DPS: pays a fine into the city's account, through dps_core. Every fine, bill and speed
---camera fine takes this one road. Fines are the city's income: a department lives on the budget
---the city gives it, not on the fines its officers write.
---qbx_policejob called a banking script by name, which failed on a server without it after the
---player had already been charged.
---@param amount number
---@param department string? the job that gave the fine, written into the reason. The officer's own job. 'police' when there is no officer, as with a speed camera.
---@param reason string? why, for the account's ledger
---@param by string? the citizen ID of the officer
---@return boolean deposited
local function depositToDepartment(amount, department, reason, by)
    if GetResourceState('dps_core') ~= 'started' then return false end
    local ok, deposited = pcall(function()
        return exports.dps_core:AccountAdd('city', amount, ('%s (%s)'):format(reason or 'Fine', department or 'police'), by)
    end)
    return ok and deposited == true
end

---DPS: tells dps_core that police did something: a fine, a jailing, a seizure, an impound.
---Whatever keeps records listens there. Police does not know or care what that is. With no
---dps_core nothing is reported and nothing breaks.
---@param kind string 'fine', 'jail', 'cash_seized' or 'impound'
---@param data table flat details
local function report(kind, data)
    if GetResourceState('dps_core') ~= 'started' then return end
    pcall(function()
        exports.dps_core:Report('police.' .. kind, data)
    end)
end

---@param player Player
---@param minGrade? integer
---@return boolean?
function IsLeoAndOnDuty(player, minGrade)
    local job = player.PlayerData.job
    if job and job.type == 'leo' and job.onduty then
        return job.grade.level >= (minGrade or 0)
    end
end

-- Functions
local function updateBlips()
    local dutyPlayers = {}
    local players = exports.qbx_core:GetQBPlayers()
    for _, player in pairs(players) do
        local playerData = player.PlayerData
        local job = playerData.job
        if (job.type == 'leo' or job.type == 'ems') and job.onduty then
            local source = playerData.source
            local ped = GetPlayerPed(source)
            local coords = GetEntityCoords(ped)
            local heading = GetEntityHeading(ped)
            dutyPlayers[#dutyPlayers + 1] = {
                job = job.name,
                source = source,
                label = playerData.metadata.callsign,
                location = vec4(coords.x, coords.y, coords.z, heading)
            }
        end
    end

    TriggerClientEvent('police:client:UpdateBlips', -1, dutyPlayers)
end

local function generateId(table)
    local id = lib.string.random('11111')
    if not table then return id end
    while table[id] do
        id = lib.string.random('11111')
    end
    return id
end

---DPS: shows an officer where a tracked player is. The server reads the place from its own copy
---of the tracked player. Before, the tracked player's own game reported the place and named who
---to tell, so a changed game could send any position to any player.
---@param officerSrc integer the officer who asked, already checked by the caller
---@param target Player the tracked player
function SendTrackerLocation(officerSrc, target)
    local ped = GetPlayerPed(target.PlayerData.source)
    if not ped or ped == 0 then return end

    local coords = GetEntityCoords(ped)
    local msg = locale('info.target_location', target.PlayerData.charinfo.firstname, target.PlayerData.charinfo.lastname)

    TriggerClientEvent('police:client:TrackerMessage', officerSrc, msg, { x = coords.x, y = coords.y, z = coords.z })
end

-- Items
exports.qbx_core:CreateUseableItem('handcuffs', function(source)
    local player = exports.qbx_core:GetPlayer(source)
    if not player.Functions.GetItemByName('handcuffs') then return end
    TriggerClientEvent('police:client:CuffPlayerSoft', source)
end)

exports.qbx_core:CreateUseableItem('moneybag', function(source, item)
    if not item.info or item.info == '' then return end
    local player = exports.qbx_core:GetPlayer(source)
    if not player
        or player.PlayerData.job.type == 'leo'
        or not player.Functions.GetItemByName('moneybag')
        or not player.Functions.RemoveItem('moneybag', 1, item.slot)
    then
        return
    end
    player.Functions.AddMoney('cash', tonumber(item.info.cash), 'used-moneybag')
end)

-- Callbacks
lib.callback.register('police:server:isPlayerDead', function(_, playerId)
    local player = exports.qbx_core:GetPlayer(playerId)
    return player.PlayerData.metadata.isdead
end)

lib.callback.register('police:GetPlayerStatus', function(_, targetSrc)
    local player = exports.qbx_core:GetPlayer(targetSrc)
    if not player or not next(playerStatus[targetSrc]) then return {} end
    local status = playerStatus[targetSrc]

    local statList = {}
    for _, statusData in pairs(status) do
        statList[#statList + 1] = statusData.text
    end

    return statList
end)

lib.callback.register('police:GetImpoundedVehicles', function()
    return FetchImpoundedVehicles()
end)

lib.callback.register('qbx_policejob:server:spawnVehicle', function(source, model, coords, plate, giveKeys, vehId)
    local netId, veh = qbx.spawnVehicle({
        model = model,
        spawnSource = coords,
        warp = GetPlayerPed(source)
    })

    if not netId or netId == 0 or not veh or veh == 0 then return end

    SetVehicleNumberPlateText(veh, plate)
    if giveKeys == true then exports.qbx_vehiclekeys:GiveKeys(source, veh) end

    if vehId then Entity(veh).state.vehicleid = vehId end
    return netId
end)

local function isPlateFlagged(plate)
    return Plates and Plates[plate] and Plates[plate].isflagged
end

---Used by the helicopter plate scan in heli.lua.
---@param plate string
---@return boolean? flagged
function IsPlateFlagged(plate)
    return isPlateFlagged(plate)
end


lib.callback.register('police:server:isPlateFlagged', function(_, plate)
    return isPlateFlagged(plate)
end)

local function isPoliceForcePresent()
    local players = exports.qbx_core:GetQBPlayers()
    -- the list is by player id, with holes where somebody left
    for _, player in pairs(players) do
        local job = player.PlayerData.job
        if job.type == 'leo' and job.grade.level >= 2 then
            return true
        end
    end
end

lib.callback.register('qbx_police:server:isPoliceForcePresent', isPoliceForcePresent)

if GetConvar('qbx:enablebridge', 'true') == 'true' then
    local QBCore = exports['qb-core']:GetCoreObject()
    ---@deprecated use police:server:isPlateFlagged
    QBCore.Functions.CreateCallback('police:IsPlateFlagged', function(_, cb, plate)
        lib.print.warn(GetInvokingResource(),
            'invoked deprecated callback police:IsPlateFlagged. Use police:server:isPlateFlagged instead.')
        cb(isPlateFlagged(plate))
    end)

    ---@deprecated
    QBCore.Functions.CreateCallback('police:server:IsPoliceForcePresent', function(_, cb)
        lib.print.warn(GetInvokingResource(),
            'invoked deprecated callback police:server:IsPoliceForcePresent. Use lib callback qbx_police:server:isPoliceForcePresent instead')
        cb(isPoliceForcePresent())
    end)
end

-- Events
RegisterNetEvent('police:server:Radar', function(fine)
    local src    = source
    -- The player's game names which fine. It must be one of the fines in the config.
    local entry  = type(fine) == 'number' and sharedConfig.radars.speedFines[fine]
    local price  = entry and math.floor(tonumber(entry.fine) or 0) or 0
    local player = exports.qbx_core:GetPlayer(src)
    if price < 1 or not player then return end
    if not player.Functions.RemoveMoney('bank', price, 'Radar Fine') then return end
    -- If it cannot be banked, the player gets it back: a fine must never just vanish.
    if not depositToDepartment(price, 'police', 'Speed camera fine') then
        player.Functions.AddMoney('bank', price, 'radar-fine-refund')
        return
    end
    exports.qbx_core:Notify(src, locale('info.fine_received', price), 'inform')
end)

-- Calls to police.
--
-- Every call takes one road: RaisePoliceCall. It puts the call on the dispatch board through
-- dps_core, and gives each on-duty officer a notice and a map blip. Before this, each alert sent
-- its own message straight to officers' games and nothing reached the board.
--
-- Three of the calls start in a player's game (a typed 911 message, an alert another script
-- asks for, a plate reader hit). For those the server decides where the call is, how often one
-- player may send one, and cuts the words down to plain text before any officer sees them.

---@param text any
---@param limit integer
---@return string? clean nil when nothing usable is left
local function cleanCallText(text, limit)
    if type(text) ~= 'string' then return nil end

    local clean = text:gsub("[^%w%s,%.%-'#/:!%?%(%)|]", ''):gsub('%s+', ' '):gsub('^ ', ''):sub(1, limit)
    return clean:find('%w') and clean or nil
end

---@type table<string, table<integer, integer>> kind of call -> source -> os.time() of their last one
local lastCall = {}

---Has this player sent this kind of call too recently?
---@param kind string
---@param src integer
---@param gap integer seconds that must pass between two
---@return boolean tooSoon
local function callTooSoon(kind, src, gap)
    local sent = lastCall[kind]
    if not sent then
        sent = {}
        lastCall[kind] = sent
    end

    local now = os.time()
    if now - (sent[src] or 0) < gap then return true end
    sent[src] = now
    return false
end

AddEventHandler('playerDropped', function()
    for _, sent in pairs(lastCall) do sent[source] = nil end
end)

---Used by the /911p command in commands.lua.
---@param src integer
---@return boolean tooSoon
function Is911TooSoon(src)
    return callTooSoon('911', src, 30)
end

---Used by the /911p command in commands.lua.
---@param message any what the player typed
---@return string? clean
function Clean911Text(message)
    return cleanCallText(message, 64)
end

---Raises a call to police. The one road every call takes.
---@param call { coords: vector3, text: string, code: string?, priority: integer?, camId: integer? }
---  coords    where it is. Always the server's own reading, never a player's word.
---  text      what happened. Already cleaned by the caller if it came from a player.
---  code      short code for the board. Default '10-00'.
---  priority  1 is the most urgent. Default 3.
---  camId     a security camera officers can view, if the call came from one
function RaisePoliceCall(call)
    local coords, text = call.coords, call.text

    -- The dispatch board, through dps_core. Nothing breaks if it is not running.
    if GetResourceState('dps_core') == 'started' then
        pcall(function()
            exports.dps_core:Dispatch({
                code = call.code or '10-00',
                type = text,
                priority = call.priority or 3,
                coords = { x = coords.x, y = coords.y, z = coords.z },
            })
        end)
    end

    -- A notice and a blip for every officer on duty.
    for _, player in pairs(exports.qbx_core:GetQBPlayers()) do
        if IsLeoAndOnDuty(player) then
            TriggerClientEvent('police:client:policeAlert', player.PlayerData.source, coords, text, call.camId)
        end
    end
end

-- Another script's client asks for a police alert, for example a store robbery. This is the
-- event Qbox scripts already use, so it keeps its name.
RegisterNetEvent('police:server:policeAlert', function(text, camId)
    local src = source --[[@as integer]]
    -- A third value used to name the player the call was "at". It is ignored: a call is always
    -- at the player who sent it.
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end

    local clean = cleanCallText(text, 64)
    if not clean or callTooSoon('alert', src, 10) then return end

    RaisePoliceCall({
        coords = GetEntityCoords(ped),
        text = clean,
        camId = type(camId) == 'number' and math.tointeger(camId) or nil,
    })
end)

-- An officer has gone down. The server writes the words itself, from its own record of who the
-- officer is, and checks that they really are police, on duty and down.
RegisterNetEvent('police:server:officerDown', function()
    local src = source --[[@as integer]]

    -- The player's game asks the moment it goes down. Give the server's own record of that a
    -- moment to catch up before checking it.
    SetTimeout(1500, function()
        local player = exports.qbx_core:GetPlayer(src)
        if not player or not IsLeoAndOnDuty(player) then return end

        local metadata = player.PlayerData.metadata
        if not (metadata.isdead or metadata.inlaststand) then return end
        if callTooSoon('officerDown', src, 60) then return end

        local ped = GetPlayerPed(src)
        if not ped or ped == 0 then return end

        RaisePoliceCall({
            coords = GetEntityCoords(ped),
            text = cleanCallText(locale('info.officer_down', player.PlayerData.charinfo.lastname, metadata.callsign or 'N/A'), 64)
                or locale('info.new_call'),
            code = '10-99',
            priority = 1,
        })
    end)
end)

-- An officer has pressed their panic button. Like an officer going down, the server writes the
-- words itself and takes the place from its own reading. It checks that they really are police
-- and on duty, and lets one officer send one every 30 seconds, so it cannot be used to flood
-- the board.
RegisterNetEvent('police:server:panic', function()
    local src = source --[[@as integer]]

    local player = exports.qbx_core:GetPlayer(src)
    if not player or not IsLeoAndOnDuty(player) then return end
    if callTooSoon('panic', src, 30) then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end

    RaisePoliceCall({
        coords = GetEntityCoords(ped),
        text = cleanCallText(locale('info.panic_button', player.PlayerData.charinfo.lastname, player.PlayerData.metadata.callsign or 'N/A'), 64)
            or locale('info.new_call'),
        code = '10-33',
        priority = 1,
    })
end)

RegisterNetEvent('police:server:TakeOutImpound', function(plate, garage)
    local src = tonumber(source)
    if not src then return end
    local playerCoords = GetEntityCoords(GetPlayerPed(src))
    if #(playerCoords - sharedConfig.locations.impound[garage]) > 10.0 then return end

    Unimpound(plate)
    exports.qbx_core:Notify(src, locale('success.impound_vehicle_removed'), 'success')
end)

local function isTargetTooFar(src, targetSrc, maxDistance)
    maxDistance = maxDistance or 2.5
    local playerPed = GetPlayerPed(src)
    local targetPed = GetPlayerPed(targetSrc)
    local playerCoords = GetEntityCoords(playerPed)
    local targetCoords = GetEntityCoords(targetPed)
    if #(playerCoords - targetCoords) > maxDistance then
        return true
    end
end

lib.callback.register('police:server:CuffPlayer', function(src, cuffedSrc, isSoftcuff)
    if isTargetTooFar(src, cuffedSrc) then return end

    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end
    local cuffedPlayer = exports.qbx_core:GetPlayer(cuffedSrc)
    if not cuffedPlayer or not player.Functions.GetItemByName('handcuffs') then return end

    TriggerClientEvent('police:client:GetCuffed', cuffedPlayer.PlayerData.source, player.PlayerData.source, isSoftcuff)

    return true
end)

RegisterNetEvent('police:server:EscortPlayer', function(escortSrc)
    local src = source
    if isTargetTooFar(src, escortSrc) then return end

    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end
    local escortPlayer = exports.qbx_core:GetPlayer(escortSrc)
    if not escortPlayer then return end

    if (player.PlayerData.job.type == 'leo' or player.PlayerData.job.type == 'ems') or (escortPlayer.PlayerData.metadata.ishandcuffed or escortPlayer.PlayerData.metadata.isdead or escortPlayer.PlayerData.metadata.inlaststand) then
        TriggerClientEvent('police:client:GetEscorted', escortPlayer.PlayerData.source, player.PlayerData.source)
    else
        exports.qbx_core:Notify(src, locale('error.not_cuffed_dead'), 'error')
    end
end)

RegisterNetEvent('police:server:KidnapPlayer', function(kidnapedSrc)
    local src = source
    if isTargetTooFar(src, kidnapedSrc) then return end
    local player = exports.qbx_core:GetPlayer(source)
    local escortPlayer = exports.qbx_core:GetPlayer(kidnapedSrc)
    if not player or not escortPlayer then return end

    if escortPlayer.PlayerData.metadata.ishandcuffed or escortPlayer.PlayerData.metadata.isdead or escortPlayer.PlayerData.metadata.inlaststand then
        TriggerClientEvent('police:client:GetKidnappedTarget', escortPlayer.PlayerData.source, player.PlayerData.source)
        TriggerClientEvent('police:client:GetKidnappedDragger', player.PlayerData.source, escortPlayer.PlayerData.source)
    else
        exports.qbx_core:Notify(src, locale('error.not_cuffed_dead'), 'error')
    end
end)

RegisterNetEvent('police:server:SetPlayerOutVehicle', function(targetSrc)
    local src = source
    if isTargetTooFar(src, targetSrc) then return end

    local escortPlayer = exports.qbx_core:GetPlayer(targetSrc)
    if not escortPlayer then return end
    local metadata = escortPlayer.PlayerData.metadata
    if not (metadata.ishandcuffed or metadata.isdead or metadata.inlaststand) then
        return exports.qbx_core:Notify(src, locale('error.not_cuffed_dead'), 'error')
    end

    TriggerClientEvent('police:client:SetOutVehicle', escortPlayer.PlayerData.source)
end)

RegisterNetEvent('police:server:PutPlayerInVehicle', function(targetSrc)
    local src = source
    if isTargetTooFar(src, targetSrc) then return end

    local escortPlayer = exports.qbx_core:GetPlayer(targetSrc)
    if not escortPlayer then return end
    local metadata = escortPlayer.PlayerData.metadata

    if not (metadata.ishandcuffed or metadata.isdead or metadata.inlaststand) then
        return exports.qbx_core:Notify(src, locale('error.not_cuffed_dead'), 'error')
    end

    TriggerClientEvent('police:client:PutInVehicle', escortPlayer.PlayerData.source)
end)

RegisterNetEvent('police:server:BillPlayer', function(targetSrc, price)
    local src = source
    if isTargetTooFar(src, targetSrc) then return end

    local player = exports.qbx_core:GetPlayer(src)
    if not player or not IsLeoAndOnDuty(player) then return end
    local targetPlayer = exports.qbx_core:GetPlayer(targetSrc)
    if not targetPlayer then return end

    -- DPS: the amount comes from the officer's game. A whole number, within the same limit as a fine.
    if type(price) ~= 'number' or not math.tointeger(price) or price < 1 or price > (sharedConfig.maxFine or 100000) then
        return exports.qbx_core:Notify(src, locale('error.invalid_fine'), 'error')
    end

    if not targetPlayer.Functions.RemoveMoney('bank', price, 'paid-bills') then return end
    -- If it cannot be banked, the player gets it back: a fine must never just vanish.
    if not depositToDepartment(price, player.PlayerData.job.name, 'Bill', player.PlayerData.citizenid) then
        targetPlayer.Functions.AddMoney('bank', price, 'paid-bills-refund')
        return exports.qbx_core:Notify(src, locale('error.fine_payment_failed'), 'error')
    end
    report('fine', {
        officer = player.PlayerData.citizenid,
        citizen = targetPlayer.PlayerData.citizenid,
        amount = price,
        reason = 'Bill',
    })
    exports.qbx_core:Notify(targetPlayer.PlayerData.source, locale('info.fine_received', price), 'inform')
end)

if not IsUsingXTPrison then
    RegisterNetEvent('police:server:JailPlayer', function(targetSrc, time)
        local src = source
        if isTargetTooFar(src, targetSrc) then return end

        local player = exports.qbx_core:GetPlayer(src)
        if not player or player.PlayerData.job.type ~= 'leo' then return end
        local targetPlayer = exports.qbx_core:GetPlayer(targetSrc)
        if not targetPlayer then return end

        local currentDate = os.date('*t')
        if currentDate.day == 31 then
            currentDate.day = 30
        end

        targetPlayer.Functions.SetMetaData('injail', time)
        targetPlayer.Functions.SetMetaData('criminalrecord', {
            hasRecord = true,
            date = currentDate
        })
        if GetResourceState('qbx_prison') == 'started' then
            exports.qbx_prison:JailPlayer(targetPlayer.PlayerData.source, time)
        else
            TriggerClientEvent('police:client:SendToJail', targetPlayer.PlayerData.source, time)
        end
        exports.qbx_core:Notify(src, locale('info.sent_jail_for', time), 'inform')
        report('jail', {
            officer = player.PlayerData.citizenid,
            citizen = targetPlayer.PlayerData.citizenid,
            months = time,
        })
    end)
end

RegisterNetEvent('police:server:SetHandcuffStatus', function(isHandcuffed)
    local player = exports.qbx_core:GetPlayer(source)
    if not player then return end
    player.Functions.SetMetaData('ishandcuffed', isHandcuffed)
    Player(source).state.invBusy = isHandcuffed
end)

-- A speed camera read a plate that is flagged. The player's game reports the hit, so the server
-- checks the plate against its own list before any call goes out.
RegisterNetEvent('police:server:FlaggedPlateTriggered', function(radar, plate)
    local src = tonumber(source)
    if not src then return end
    if type(plate) ~= 'string' or not isPlateFlagged(plate) then return end
    if callTooSoon('plate', src, 30) then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end

    local radarId = type(radar) == 'number' and math.tointeger(radar) or 0

    RaisePoliceCall({
        coords = GetEntityCoords(ped),
        text = cleanCallText(locale('info.plate_triggered_blip', radarId) .. ': ' .. plate, 64) or locale('info.new_call'),
        code = '10-60',
        priority = 3,
    })
end)

RegisterNetEvent('police:server:SearchPlayer', function(targetSrc)
    local src = source
    if isTargetTooFar(src, targetSrc) then return end

    local targetPlayer = exports.qbx_core:GetPlayer(targetSrc)
    if not targetPlayer then return end

    exports.qbx_core:Notify(src, locale('info.searched_success'), 'inform')
    exports.qbx_core:Notify(targetPlayer.PlayerData.source, locale('info.being_searched'), 'inform')
end)

-- Taking another player's cash.
--
-- Both events below move ALL of a player's cash, so the server decides whether that is allowed.
-- A client only asks. Before this, the only check was "standing close": the rule that the target
-- had to be cuffed, dead or hands up was checked in the asking player's own game, and a changed
-- game could skip it.

---The two players in a cash event, once the request is known to be sane: a real other player, in
---the same world, standing close.
---@param src integer the player asking
---@param targetSrc any what they sent as the target
---@return table? player, table? targetPlayer nil, nil when the request is refused
local function cashEventPlayers(src, targetSrc)
    if type(targetSrc) ~= 'number' or not math.tointeger(targetSrc) or targetSrc <= 0 or targetSrc == src then return end

    local player = exports.qbx_core:GetPlayer(src)
    local targetPlayer = exports.qbx_core:GetPlayer(targetSrc)
    if not player or not targetPlayer then return end

    if GetPlayerPed(src) == 0 or GetPlayerPed(targetSrc) == 0
        or GetPlayerRoutingBucket(src) ~= GetPlayerRoutingBucket(targetSrc)
        or isTargetTooFar(src, targetSrc) then
        exports.qbx_core:Notify(src, locale('error.target_too_far'), 'error')
        return
    end

    return player, targetPlayer
end

---Is this player in a state where their cash can be taken?
---
---Cuffed and dead are kept by the server. Hands up cannot be seen from the server, so that one
---comes from `canSteal`, a value the inventory has the TARGET's own game report. A target can
---only use it to protect their own cash. The player asking has no say in it.
---@param targetPlayer table
---@return boolean
local function canTakeCashFrom(targetPlayer)
    local metadata = targetPlayer.PlayerData.metadata

    if metadata.ishandcuffed or metadata.isdead then return true end

    return Player(targetPlayer.PlayerData.source).state.canSteal == true
end

---@type table<integer, integer> source -> os.time() of their last cash event, to stop repeats
local lastCashEvent = {}

---@param src integer
---@return boolean tooSoon
local function cashEventTooSoon(src)
    local now = os.time()
    if now - (lastCashEvent[src] or 0) < 5 then return true end
    lastCashEvent[src] = now
    return false
end

AddEventHandler('playerDropped', function()
    lastCashEvent[source] = nil
end)

-- An officer seizes a suspect's cash into a money bag.
RegisterNetEvent('police:server:SeizeCash', function(targetSrc)
    local src = source
    local player, targetPlayer = cashEventPlayers(src, targetSrc)
    if not player or not targetPlayer then return end

    if not IsLeoAndOnDuty(player) then
        return exports.qbx_core:Notify(src, locale('error.on_duty_police_only'), 'error')
    end
    if not canTakeCashFrom(targetPlayer) then
        return exports.qbx_core:Notify(src, locale('error.not_cuffed_dead'), 'error')
    end
    if cashEventTooSoon(src) then return end

    local moneyAmount = targetPlayer.PlayerData.money.cash
    if moneyAmount <= 0 then return end

    -- Only hand over the bag if the cash really left the suspect.
    if not targetPlayer.Functions.RemoveMoney('cash', moneyAmount, 'police-cash-seized') then return end
    player.Functions.AddItem('moneybag', 1, false, { cash = moneyAmount })
    exports.qbx_core:Notify(targetPlayer.PlayerData.source, locale('info.cash_confiscated'), 'inform')
    report('cash_seized', {
        officer = player.PlayerData.citizenid,
        citizen = targetPlayer.PlayerData.citizenid,
        amount = moneyAmount,
    })
end)

-- Anyone robs a player who is cuffed, dead or has their hands up.
RegisterNetEvent('police:server:RobPlayer', function(targetSrc)
    local src = source
    local player, targetPlayer = cashEventPlayers(src, targetSrc)
    if not player or not targetPlayer then return end

    if not canTakeCashFrom(targetPlayer) then
        return exports.qbx_core:Notify(src, locale('error.no_rob'), 'error')
    end
    if cashEventTooSoon(src) then return end

    local money = targetPlayer.PlayerData.money.cash
    if money <= 0 then return end

    if not targetPlayer.Functions.RemoveMoney('cash', money, 'police-player-robbed') then return end
    player.Functions.AddMoney('cash', money, 'police-player-robbed')

    exports.qbx_core:Notify(targetPlayer.PlayerData.source, locale('info.cash_robbed', money), 'inform')
    exports.qbx_core:Notify(player.PlayerData.source, locale('info.stolen_money', money), 'inform')
end)

RegisterNetEvent('police:server:Impound', function(plate, fullImpound, price, body, engine, fuel, netId)
    local src = source
    local player = exports.qbx_core:GetPlayer(src)
    if not player or not IsLeoAndOnDuty(player) then return end
    if type(plate) ~= 'string' or type(netId) ~= 'number' then return end

    local vehicle = NetworkGetEntityFromNetworkId(netId)
    if not DoesEntityExist(vehicle) or qbx.getVehiclePlate(vehicle) ~= plate then return end
    if #(GetEntityCoords(GetPlayerPed(src)) - GetEntityCoords(vehicle)) > 10.0 then return end

    price = tonumber(price) or 0
    body, engine, fuel = tonumber(body), tonumber(engine), tonumber(fuel)
    if price < 0 or not body or not engine or not fuel then return end

    if IsVehicleOwned(plate) then
        if not fullImpound then
            ImpoundWithPrice(price, body, engine, fuel, plate)
            exports.qbx_core:Notify(src, locale('info.vehicle_taken_depot', price), 'inform')
        else
            ImpoundForever(body, engine, fuel, plate)
            exports.qbx_core:Notify(src, locale('info.vehicle_seized'), 'inform')
        end
    end

    report('impound', {
        officer = player.PlayerData.citizenid,
        plate = plate,
        owned = IsVehicleOwned(plate) and true or false,
        seized = fullImpound and true or false,
        price = price,
        coords = GetEntityCoords(vehicle),
    })

    DeleteEntity(vehicle)
end)

RegisterNetEvent('evidence:server:UpdateStatus', function(data)
    playerStatus[source] = data
end)

RegisterNetEvent('evidence:server:CreateBloodDrop', function(citizenid, bloodtype, coords)
    local bloodId = generateId(bloodDrops)
    bloodDrops[bloodId] = {
        dna = citizenid,
        bloodtype = bloodtype
    }
    TriggerClientEvent('evidence:client:AddBlooddrop', -1, bloodId, citizenid, bloodtype, coords)
end)

RegisterNetEvent('evidence:server:CreateFingerDrop', function(coords)
    local player = exports.qbx_core:GetPlayer(source)
    local fingerId = generateId(fingerDrops)
    fingerDrops[fingerId] = player.PlayerData.metadata.fingerprint
    TriggerClientEvent('evidence:client:AddFingerPrint', -1, fingerId, player.PlayerData.metadata.fingerprint, coords)
end)

RegisterNetEvent('evidence:server:ClearBlooddrops', function(bloodDropList)
    if not bloodDropList or not next(bloodDropList) then return end
    for _, v in pairs(bloodDropList) do
        TriggerClientEvent('evidence:client:RemoveBlooddrop', -1, v)
        bloodDrops[v] = nil
    end
end)

RegisterNetEvent('evidence:server:AddBlooddropToInventory', function(bloodId, bloodInfo)
    local src = source
    local player = exports.qbx_core:GetPlayer(src)
    local playerName = player.PlayerData.charinfo.firstname .. ' ' .. player.PlayerData.charinfo.lastname
    local streetName = bloodInfo.street
    local bloodType = bloodInfo.bloodtype
    local bloodDNA = bloodInfo.dnalabel
    local metadata = {}
    metadata.type = 'Blood Evidence'
    metadata.description = 'DNA ID: ' .. bloodDNA
    metadata.description = metadata.description .. '\n\nBlood Type: ' .. bloodType
    metadata.description = metadata.description .. '\n\nCollected By: ' .. playerName
    metadata.description = metadata.description .. '\n\nCollected At: ' .. streetName
    if not exports.ox_inventory:RemoveItem(src, 'empty_evidence_bag', 1) then
        return exports.qbx_core:Notify(src, locale('error.have_evidence_bag'), 'error')
    end
    if exports.ox_inventory:AddItem(src, 'filled_evidence_bag', 1, metadata) then
        TriggerClientEvent('evidence:client:RemoveBlooddrop', -1, bloodId)
        bloodDrops[bloodId] = nil
    end
end)

RegisterNetEvent('evidence:server:AddFingerprintToInventory', function(fingerId, fingerInfo)
    local src = source
    local player = exports.qbx_core:GetPlayer(src)
    local playerName = player.PlayerData.charinfo.firstname .. ' ' .. player.PlayerData.charinfo.lastname
    local streetName = fingerInfo.street
    local fingerprint = fingerInfo.fingerprint
    local metadata = {}
    metadata.type = 'Fingerprint Evidence'
    metadata.description = 'Fingerprint ID: ' .. fingerprint
    metadata.description = metadata.description .. '\n\nCollected By: ' .. playerName
    metadata.description = metadata.description .. '\n\nCollected At: ' .. streetName
    if not exports.ox_inventory:RemoveItem(src, 'empty_evidence_bag', 1) then
        return exports.qbx_core:Notify(src, locale('error.have_evidence_bag'), 'error')
    end
    if exports.ox_inventory:AddItem(src, 'filled_evidence_bag', 1, metadata) then
        TriggerClientEvent('evidence:client:RemoveFingerprint', -1, fingerId)
        fingerDrops[fingerId] = nil
    end
end)

RegisterNetEvent('evidence:server:CreateCasing', function(weapon, serial, coords)
    local casingId = generateId(casings)
    local serieNumber = exports.ox_inventory:GetCurrentWeapon(source).metadata.serial
    if not serieNumber then
        serieNumber = serial
    end
    TriggerClientEvent('evidence:client:AddCasing', -1, casingId, weapon, coords, serieNumber)
end)

RegisterNetEvent('police:server:UpdateCurrentCops', function()
    local amount = 0
    local players = exports.qbx_core:GetQBPlayers()
    -- the list is by player id, with holes where somebody left
    for _, player in pairs(players) do
        if IsLeoAndOnDuty(player) then
            amount += 1
        end
    end
    TriggerClientEvent('police:SetCopCount', -1, amount)
end)

RegisterNetEvent('evidence:server:ClearCasings', function(casingList)
    if casingList and next(casingList) then
        for _, v in pairs(casingList) do
            TriggerClientEvent('evidence:client:RemoveCasing', -1, v)
            casings[v] = nil
        end
    end
end)

RegisterNetEvent('evidence:server:AddCasingToInventory', function(casingId, casingInfo)
    local src = source
    local player = exports.qbx_core:GetPlayer(src)
    local playerName = player.PlayerData.charinfo.firstname .. ' ' .. player.PlayerData.charinfo.lastname
    local streetName = casingInfo.street
    local ammoType = casingInfo.ammolabel
    local serialNumber = casingInfo.serie
    local metadata = {}
    metadata.type = 'Casing Evidence'
    metadata.description = 'Ammo Type: ' .. ammoType
    metadata.description = metadata.description .. '\n\nSerial #: ' .. serialNumber
    metadata.description = metadata.description .. '\n\nCollected By: ' .. playerName
    metadata.description = metadata.description .. '\n\nCollected At: ' .. streetName
    if not exports.ox_inventory:RemoveItem(src, 'empty_evidence_bag', 1) then
        return exports.qbx_core:Notify(src, locale('error.have_evidence_bag'), 'error')
    end
    if exports.ox_inventory:AddItem(src, 'filled_evidence_bag', 1, metadata) then
        TriggerClientEvent('evidence:client:RemoveCasing', -1, casingId)
        casings[casingId] = nil
    end
end)

---DPS: who is scanning whom. Both sides of a scan point at each other, and the server is the only
---thing that writes here. Before this, any client could open the scanner on any player, and could
---send a fingerprint result to any player, because the server took the client's word for it.
---@type table<integer, integer> source -> the other player in the scan
local fingerprintSessions = {}

---@param src integer
local function endFingerprintSession(src)
    local other = fingerprintSessions[src]
    fingerprintSessions[src] = nil
    if other and fingerprintSessions[other] == src then
        fingerprintSessions[other] = nil
    end
end

RegisterNetEvent('police:server:showFingerprint', function(playerId)
    local src = source
    playerId = tonumber(playerId)
    if not playerId or playerId == src then return end

    -- Only an on-duty officer may start a scan, and only on someone standing next to them.
    local officer = exports.qbx_core:GetPlayer(src)
    if not officer or not IsLeoAndOnDuty(officer) then return end
    if not exports.qbx_core:GetPlayer(playerId) then return end
    if isTargetTooFar(src, playerId, 5.0) then return end

    endFingerprintSession(src)
    endFingerprintSession(playerId)
    fingerprintSessions[src] = playerId
    fingerprintSessions[playerId] = src

    TriggerClientEvent('police:client:showFingerprint', playerId, src)
    TriggerClientEvent('police:client:showFingerprint', src, playerId)
end)

RegisterNetEvent('police:server:showFingerprintId', function(sessionId)
    local src = source
    sessionId = tonumber(sessionId)

    -- The result only goes to the player the server paired this one with.
    if not sessionId or fingerprintSessions[src] ~= sessionId then return end

    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end

    local fid = player.PlayerData.metadata.fingerprint
    TriggerClientEvent('police:client:showFingerprintId', sessionId, fid)
    TriggerClientEvent('police:client:showFingerprintId', src, fid)
end)

RegisterNetEvent('police:server:closeFingerprint', function()
    endFingerprintSession(source)
end)

AddEventHandler('playerDropped', function()
    endFingerprintSession(source)
end)

RegisterNetEvent('police:server:SetTracker', function(targetId)
    local src = source
    if type(targetId) ~= 'number' or targetId == src then return end
    if isTargetTooFar(src, targetId) then return end

    -- DPS: only an on-duty officer fits or removes a tracker. Before, any player standing close
    -- could, by sending this event from their own game.
    local officer = exports.qbx_core:GetPlayer(src)
    local target = exports.qbx_core:GetPlayer(targetId)
    if not officer or not target then return end
    if not IsLeoAndOnDuty(officer) then
        return exports.qbx_core:Notify(src, locale('error.on_duty_police_only'), 'error')
    end

    local trackerMeta = target.PlayerData.metadata.tracker
    report('tracker', {
        officer = officer.PlayerData.citizenid,
        citizen = target.PlayerData.citizenid,
        fitted = not trackerMeta,
    })
    if trackerMeta then
        target.Functions.SetMetaData('tracker', false)
        exports.qbx_core:Notify(targetId, locale('success.anklet_taken_off'), 'success')
        exports.qbx_core:Notify(src,
            locale('success.took_anklet_from', target.PlayerData.charinfo.firstname, target.PlayerData.charinfo.lastname),
            'success')
        TriggerClientEvent('police:client:SetTracker', targetId, false)
    else
        target.Functions.SetMetaData('tracker', true)
        exports.qbx_core:Notify(targetId, locale('success.put_anklet'), 'success')
        exports.qbx_core:Notify(src,
            locale('success.put_anklet_on', target.PlayerData.charinfo.firstname, target.PlayerData.charinfo.lastname),
            'success')
        TriggerClientEvent('police:client:SetTracker', targetId, true)
    end
end)

RegisterNetEvent('police:server:IssueFine', function(targetSrc, lawViolated, fineAmount, notes)
    local src = source
    if type(targetSrc) ~= 'number' or not math.tointeger(targetSrc) or targetSrc <= 0 or targetSrc == src
        or type(fineAmount) ~= 'number' or not math.tointeger(fineAmount) or fineAmount < 1 or fineAmount > (sharedConfig.maxFine or 100000)
        or type(lawViolated) ~= 'string' or not lawViolated:find('%S') or #lawViolated > 200
        or (notes ~= nil and (type(notes) ~= 'string' or #notes > 1000)) then
        return exports.qbx_core:Notify(src, locale('error.invalid_fine'), 'error')
    end

    local officer = exports.qbx_core:GetPlayer(src)
    if not officer or not IsLeoAndOnDuty(officer) then
        return exports.qbx_core:Notify(src, locale('error.on_duty_police_only'), 'error')
    end

    local targetPlayer = exports.qbx_core:GetPlayer(targetSrc)
    if not targetPlayer then
        return exports.qbx_core:Notify(src, locale('error.player_not_found'), 'error')
    end
    if GetPlayerPed(src) == 0 or GetPlayerPed(targetSrc) == 0
        or GetPlayerRoutingBucket(src) ~= GetPlayerRoutingBucket(targetSrc) or isTargetTooFar(src, targetSrc, 5.0) then
        return exports.qbx_core:Notify(src, locale('error.target_too_far'), 'error')
    end

    local officerInfo = {
        id = officer.PlayerData.source,
        citizenId = officer.PlayerData.citizenid,
        name = officer.PlayerData.charinfo.firstname .. ' ' .. officer.PlayerData.charinfo.lastname,
        callsign = officer.PlayerData.metadata.callsign or 'N/A'
    }

    if not targetPlayer.Functions.RemoveMoney('bank', fineAmount, 'police-fine') then
        return exports.qbx_core:Notify(src, locale('error.insufficient_funds'), 'error')
    end

    -- The money goes to the city. If it cannot be banked, the player gets it back: a fine must
    -- never just vanish.
    if not depositToDepartment(fineAmount, officer.PlayerData.job.name, 'Fine: ' .. lawViolated, officerInfo.citizenId) then
        targetPlayer.Functions.AddMoney('bank', fineAmount, 'police-fine-refund')
        return exports.qbx_core:Notify(src, locale('error.fine_payment_failed'), 'error')
    end

    exports.qbx_core:Notify(targetPlayer.PlayerData.source,
        locale('success.fine_issued', fineAmount, lawViolated, officerInfo.name, officerInfo.callsign),
        'inform'
    )
    exports.qbx_core:Notify(src,
        locale('success.fine_sent', targetPlayer.PlayerData.charinfo.firstname .. ' ' .. targetPlayer.PlayerData.charinfo.lastname, fineAmount),
        'success'
    )

    report('fine', {
        officer = officerInfo.citizenId,
        citizen = targetPlayer.PlayerData.citizenid,
        amount = fineAmount,
        reason = lawViolated,
        notes = notes,
    })

    if sharedConfig.fineLogger then
        lib.logger(src, 'issue_fine', json.encode({
            officer = officerInfo.name,
            officerCallsign = officerInfo.callsign,
            target = targetPlayer.PlayerData.charinfo.firstname .. ' ' .. targetPlayer.PlayerData.charinfo.lastname,
            amount = fineAmount,
            reason = lawViolated,
            notes = notes
        }))
    end
end)


AddEventHandler('onServerResourceStart', function(resource)
    if resource ~= 'ox_inventory' then return end

    local jobs = {}
    for k, v in pairs(exports.qbx_core:GetJobs()) do
        if v.type == 'leo' then
            jobs[k] = 0
        end
    end

    for i = 1, #sharedConfig.locations.trash do
        exports.ox_inventory:RegisterStash(('policetrash_%s'):format(i), 'Police Trash', 300, 4000000, nil, jobs,
            sharedConfig.locations.trash[i])
    end
    exports.ox_inventory:RegisterStash('policelocker', 'Police Locker', 30, 100000, true)
end)

-- Threads
CreateThread(function()
    Wait(1000)
    for i = 1, #sharedConfig.locations.trash do
        exports.ox_inventory:ClearInventory(('policetrash_%s'):format(i))
    end
    while true do
        Wait(1000 * 60 * 10)
        local curCops = exports.qbx_core:GetDutyCountType('leo')
        TriggerClientEvent('police:SetCopCount', -1, curCops)
    end
end)

CreateThread(function()
    while true do
        Wait(5000)
        updateBlips()
    end
end)
