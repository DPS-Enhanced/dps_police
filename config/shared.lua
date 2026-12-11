return {
    timeout = 10000,
    maxSpikes = 5,
    policePlatePrefix = 'LSPD',
    fineLogger = false,
    maxFine = 100000, -- Maximum amount allowed by the /fine command.
    objects = {
        cone = {model = `prop_roadcone02a`, freeze = false},
        barrier = {model = `prop_barrier_work06a`, freeze = true},
        roadsign = {model = `prop_snow_sign_road_06g`, freeze = true},
        tent = {model = `prop_gazebo_03`, freeze = true},
        light = {model = `prop_worklight_03b`, freeze = true},
        chair = {model = `prop_chair_08`, freeze = true},
        chairs = {model = `prop_chair_pile_01`, freeze = true},
        tabe = {model = `prop_table_03`, freeze = true},
        monitor = {model = `des_tvsmash_root`, freeze = true},
    },

    locations = {
        duty = {
            vec3(440.085, -974.924, 30.689),
            vec3(-449.811, 6012.909, 31.815),
        },
        vehicle = {
            vec4(452.0, -996.0, 26.0, 175.0),
            vec4(447.0, -997.0, 26.0, 178.0),
            vec4(463.0, -1019.0, 28.0, 87.0),
            vec4(463.0, -1015.0, 28.0, 87.0),
        },
        stash = { -- Not currently used, use ox_inventory stashes
            -- vec3(453.075, -980.124, 30.889),
        },
        impound = {
            vec3(436.68, -1007.42, 27.32),
            vec3(-436.14, 5982.63, 31.34)
        },
        helicopter = {
            vec4(449.168, -981.325, 43.691, 87.234),
            vec4(-475.43, 5988.353, 31.716, 31.34),
        },
        armory = { -- Not currently used, use ox_inventory shops
            -- vec3(462.23, -981.12, 30.68),
        },
        trash = {
            vec3(439.0907, -976.746, 30.776),
        },
        fingerprint = {
            vec3(460.9667, -989.180, 24.92),
        },
        evidence = { -- Not currently used, use ox_inventory evidence system
        },
        stations = {
            {label = 'Mission Row Police Station', coords = vec3(434.0, -983.0, 30.7)},
            {label = 'Sandy Shores Police Station', coords = vec3(1853.4, 3684.5, 34.3)},
            -- {label = 'Vinewood Police Station', coords = vec3(637.1, 1.6, 81.8)},
            -- {label = 'Vespucci Police Station', coords = vec3(-1092.6, -808.1, 19.3)},
            -- {label = 'Davis Police Station', coords = vec3(368.0, -1618.8, 29.3)},
            -- {label = 'Paleto Bay Police Station', coords = vec3(-448.4, 6011.8, 31.7)},
        },
    },

    radars = {
        -- /!\ The maxspeed(s) need to be in an increasing order /!\
        -- If you don't want to fine people just do that: 'config.speedFines = false'
        -- fine if you're maxspeed or less over the speedlimit
        -- (i.e if you're at 41 mph and the radar's limit is 35 you're 6mph over so a 25$ fine)
        speedFines = {
            {fine = 25, maxSpeed = 10 },
            {fine = 50, maxSpeed = 30},
            {fine = 250, maxSpeed = 80},
            {fine = 500, maxSpeed = 180},
        }
    },

    -- Cop car trunks: the game's own traffic police cars are locked to players, but their trunk
    -- can be broken into. What it gives is in config/server.lua (copTrunk).
    copTrunk = {
        enabled = true,
        -- the traffic police cars with a trunk worth robbing
        models = { 'police', 'police2', 'police3', 'sheriff', 'sheriff2' },
        item = 'lockpick',        -- needed in the pockets to try
        game = 'medium',          -- dps_minigames lockpick: 'easy' | 'medium' | 'hard'
        breakChance = 0.4,        -- the lockpick breaks on a failed try this often
        searchMs = 6000,          -- searching the trunk once it is open
        distance = 2.5,           -- how close to the trunk the player must stand
    },

    -- The police helicopter: camera, spotlight, markers, plate scan and hover.
    -- Read by the player's game and by the server, so both agree on what a police helicopter is.
    heli = {
        -- helicopters that get the camera and the tools
        models = { 'polmav', 'hvpolmav' },
        minHeight = 1.5,          -- metres above ground before the camera opens

        plateScan = true,         -- a locked vehicle's plate is checked against the flagged list
        plateScanSeconds = 3,     -- how long it must stay locked first
        autoWaypoint = true,      -- locking a vehicle sets the GPS to it

        markers = true,           -- ground markers every on-duty officer sees
        markerSeconds = 60,       -- how long a marker stays
        markerGap = 3,            -- seconds an officer waits between two markers
        markerLimit = 4,          -- markers one officer can have down at once
        reach = 700.0,            -- metres from the helicopter a marker, scan or light may be

        hover = true,             -- pilot can hold height
        superHover = true,        -- pilot can hold still in the air
        superHoverMaxSpeed = 6,   -- mph: faster than this, super hover will not engage

        -- default keys. Each is a key binding, so a player can change it in the game's settings.
        keys = {
            marker = 'G',
            markerKind = 'Z',
            hover = 'J',
            superHover = 'K',
            lightFollow = 'L',
            display = 'F7',
        },
    },
}
