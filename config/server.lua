return {
    licenseRank = 2, -- Grade needed to give out weapon licenses
    towPay = 500, -- Police tow paid
    lawyerPay = 500, -- Police lawyer paid
    validLicenses = { -- valid licenses
        driver = true,
        weapon = true,
    },
    towJobs = { -- tow jobs
        tow = true,
    },
    lawyerJobs = { -- lawyer jobs
        lawyer = true,
    },

    -- Cop car trunks: what a robbed trunk of a traffic police car gives (Damon, 2026-12-05).
    copTrunk = {
        -- Always: this many ammo boxes, each one picked from the list by its weight.
        ammoBoxes = { min = 1, max = 2 },
        ammo = {
            { item = 'ammo-9',       count = { 12, 24 }, weight = 50 },
            { item = 'ammo-shotgun', count = { 6, 12 },  weight = 35 },
            { item = 'ammo-rifle',   count = { 15, 30 }, weight = 15 },
        },
        -- Sometimes: one police gun.
        gunChance = 0.10,
        guns = {
            { item = 'WEAPON_COMBATPISTOL', weight = 60 },
            { item = 'WEAPON_PUMPSHOTGUN',  weight = 30 },
            { item = 'WEAPON_CARBINERIFLE', weight = 10 },
        },
        -- A call to on-duty police: this often, and always when an officer is in the car.
        alertChance = 0.5,
    },
}
