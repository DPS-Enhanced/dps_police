-- DPS: who is in cuffs, and who gets out. The server decides.
-- A player's own game used to report "I am not cuffed any more", so a changed game could walk out of
-- any cuffs at any time. Now cuffs come off when somebody takes them off, when the wearer is jailed
-- or respawns, when they load a character, or when they wiggle out.
--
-- Wiggling out: soft cuffs only, one try each time they go on, and only in the first moments.
-- The keys to press are in config/client.lua (breakCuffs, breakCuffsDifficulty, breakCuffsKeys).

local WIGGLE_FROM <const> = 1    -- seconds after the cuffs go on. Nobody finishes the key game faster.
local WIGGLE_UNTIL <const> = 30  -- seconds after the cuffs go on. Later than this they are stuck.
local REACH <const> = 2.5        -- metres between the two players

local cuffs = {}   -- [player] = { soft, at }

---@param src integer
---@param on boolean
---@param soft boolean?
---@return boolean changed
function SetCuffed(src, on, soft)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return false end
    cuffs[src] = on and { soft = soft == true, at = os.time() } or nil
    player.Functions.SetMetaData('ishandcuffed', on)
    Player(src).state.invBusy = on
    return true
end

---Takes the cuffs off somebody and lets their game know. Does nothing if they wear none.
---@param src integer
function TakeCuffsOff(src)
    local player = exports.qbx_core:GetPlayer(src)
    if not player or not player.PlayerData.metadata.ishandcuffed then return end
    SetCuffed(src, false)
    TriggerClientEvent('police:client:GetCuffed', src, -1, false, false)
end

local function near(a, b)
    local pedA, pedB = GetPlayerPed(a), GetPlayerPed(b)
    if not pedA or pedA == 0 or not pedB or pedB == 0 then return false end
    return #(GetEntityCoords(pedA) - GetEntityCoords(pedB)) <= REACH
end

lib.callback.register('police:server:CuffPlayer', function(src, target, soft)
    if type(target) ~= 'number' or target == src then return end
    local player, other = exports.qbx_core:GetPlayer(src), exports.qbx_core:GetPlayer(target)
    if not player or not other or not near(src, target) then return end

    local own = player.PlayerData.metadata
    if own.ishandcuffed or own.isdead or own.inlaststand then return end
    if not player.Functions.GetItemByName('handcuffs') then return end

    local on = not other.PlayerData.metadata.ishandcuffed
    if not SetCuffed(target, on, soft) then return end
    TriggerClientEvent('police:client:GetCuffed', target, src, soft == true, on)
    return true
end)

---The wearer won the key game.
---@return boolean free
lib.callback.register('police:server:BreakCuffs', function(src)
    local worn = cuffs[src]
    if not worn or not worn.soft then return false end
    worn.soft = false   -- one try
    local age = os.time() - worn.at
    if age < WIGGLE_FROM or age > WIGGLE_UNTIL then return false end
    return SetCuffed(src, false)
end)

-- The admin menu's "cuff myself".
RegisterNetEvent('police:server:AdminCuffSelf', function()
    local src = tonumber(source)
    if not src or not IsPlayerAceAllowed(src, 'admin') then return end
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return end
    local on = not player.PlayerData.metadata.ishandcuffed
    if SetCuffed(src, on, true) then TriggerClientEvent('police:client:GetCuffed', src, src, true, on) end
end)

-- Told by the server only.
AddEventHandler('QBCore:Server:PlayerLoaded', function(player)
    SetCuffed(player.PlayerData.source, false)
end)

AddEventHandler('qbx_medical:server:playerRespawned', function(src)
    SetCuffed(src, false)
end)

AddEventHandler('QBCore:Server:OnPlayerUnload', function(src)
    if src then cuffs[src] = nil end
end)

AddEventHandler('playerDropped', function()
    cuffs[source] = nil
end)
