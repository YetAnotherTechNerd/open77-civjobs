-- Central configuration for open77_civjobs (Phase 0+).

CivJobsConfig = {
    -- "auto" | "standalone" | "opx_infinity" | "rp_pack" | "custom"
    bridgeMode = "auto",
    debug = false,

    -- Standalone initial wallet balance for brand-new characters
    standaloneStartingCash = 2500,
    standaloneStartingBank = 5000,

    -- Uber-like Reputation & Rating Tiers (no XP/level grinding)
    reputation = {
        minRatingsForStatus = 3,
        pairRatingCooldownSec = 300,
        tiers = {
            probation = {
                order = 0,
                badge = "Low Rated",
                minRatings = 5,
                maxRatingExclusive = 3.50,
                paycheckMult = 0.85,
                maxRackSlots = 12,
                stylistMaxCommission = 0.10,
            },
            new = {
                order = 1,
                badge = "New",
                paycheckMult = 1.00,
                maxRackSlots = 16,
                stylistMaxCommission = 0.15,
            },
            standard = {
                order = 1,
                badge = "Verified",
                paycheckMult = 1.00,
                maxRackSlots = 16,
                stylistMaxCommission = 0.15,
            },
            top_rated = {
                order = 2,
                badge = "Top Rated",
                minRatings = 5,
                minRating = 4.50,
                minReliability = 0.85,
                paycheckMult = 1.15,
                maxRackSlots = 20,
                stylistMaxCommission = 0.20,
            },
            premier = {
                order = 3,
                badge = "Premier",
                minRatings = 15,
                minRating = 4.80,
                minReliability = 0.92,
                paycheckMult = 1.25,
                maxRackSlots = 24,
                stylistMaxCommission = 0.25,
            },
        },
    },

    -- 7 Modular Civilian Job Tracks (conflictResource disables cleanly when overlapping rp_* runs;
    -- optional rpJobName = "<rp_jobs_role>" restricts clock-in to a specific rp_jobs job when set)
    jobOrder = {
        "streetfood",
        "stylist",
        "retrieval",
        "delivery",
        "utility",
        "cab",
        "industrial",
    },

    jobs = {
        streetfood = {
            id = "streetfood",
            enabled = true,
            label = "Street Food Stand",
            category = "Social Hospitality",
            description = "Deploy pop-up food tents or claim yakitori grills, order wholesale ingredients, cook with heat minigames, and serve players.",
            icon = "utensils",
            paycheckBase = 180,
            paycheckIntervalSec = 600,
            conflictResource = "rp_streetfood",
            autoDisableOnConflict = true,
            supportsTent = true,
            societyAccount = "civjobs_hospitality",
            fleetTiers = {
                { minTier = nil,         label = "Apollo Scooter",      model = "Vehicle.v_sportbike3_brennan_apollo_player" },
                { minTier = "top_rated", label = "Columbus Supply Van", model = "Vehicle.v_standard25_villefort_columbus_player" },
            },
        },
        stylist = {
            id = "stylist",
            enabled = true,
            label = "Boutique & Stylist",
            category = "Social Retail",
            description = "Pitch street boutique tents, stock curated garments via the Merchant Dashboard, project live try-ons, and sell outfits.",
            icon = "shirt",
            paycheckBase = 190,
            paycheckIntervalSec = 600,
            conflictResource = nil,
            autoDisableOnConflict = false,
            supportsTent = true,
            societyAccount = "civjobs_retail",
            fleetTiers = {
                { minTier = nil,         label = "Cortes Sedan",          model = "Vehicle.v_standard2_villefort_cortes_player" },
                { minTier = "top_rated", label = "Columbus Boutique Van", model = "Vehicle.v_standard25_villefort_columbus_player" },
            },
        },
        retrieval = {
            id = "retrieval",
            enabled = true,
            label = "Goods Retrieval",
            category = "Upstream Supply Chain",
            description = "Haul wholesale pallets from Northside docks and warehouses to Regional Fulfillment Depots to stock merchant orders.",
            icon = "truck",
            paycheckBase = 240,
            paycheckIntervalSec = 600,
            conflictResource = nil,
            autoDisableOnConflict = false,
            supportsTent = false,
            societyAccount = "civjobs_logistics",
            fleetTiers = {
                { minTier = nil,         label = "Colby Pickup",         model = "Vehicle.v_standard25_thorton_colby_pickup_player" },
                { minTier = "standard",  label = "Mackinaw Freight",     model = "Vehicle.v_standard3_thorton_mackinaw_player" },
                { minTier = "top_rated", label = "Kaukaz Bratsk Hauler", model = "Vehicle.cs_savable_kaukaz_bratsk_containers" },
            },
        },
        delivery = {
            id = "delivery",
            enabled = true,
            label = "Last-Mile Delivery",
            category = "Downstream Supply Chain",
            description = "Deliver staged depot crates directly to player-deployed tent drop-off mats and city parcel lockers.",
            icon = "package",
            paycheckBase = 220,
            paycheckIntervalSec = 600,
            conflictResource = nil,
            autoDisableOnConflict = false,
            supportsTent = false,
            societyAccount = "civjobs_courier",
            fleetTiers = {
                { minTier = nil,         label = "Apollo Express Bike",  model = "Vehicle.v_sportbike3_brennan_apollo_player" },
                { minTier = "top_rated", label = "Columbus Courier Van", model = "Vehicle.v_standard25_villefort_columbus_player" },
            },
        },
        utility = {
            id = "utility",
            enabled = true,
            label = "City Utility Tech",
            category = "Field Engineering",
            description = "Diagnose and repair malfunctioning SCSM machines, street relays, and holo-ad transmitters with circuit calibration.",
            icon = "wrench",
            paycheckBase = 230,
            paycheckIntervalSec = 600,
            conflictResource = nil,
            autoDisableOnConflict = false,
            supportsTent = false,
            societyAccount = "civjobs_utilities",
            fleetTiers = {
                { minTier = nil,         label = "Supron Utility Van",     model = "Vehicle.v_standard25_mahir_supron_player" },
                { minTier = "top_rated", label = "Mackinaw Service Truck", model = "Vehicle.v_standard3_thorton_mackinaw_player" },
            },
        },
        cab = {
            id = "cab",
            enabled = true,
            label = "Cab & Chauffeur",
            category = "Passenger Transit",
            description = "Run a Night City cab or executive chauffeur car with a server-authoritative distance meter and 1-5 star ratings.",
            icon = "car",
            paycheckBase = 200,
            paycheckIntervalSec = 600,
            conflictResource = "rp_delamain",
            autoDisableOnConflict = true,
            supportsTent = false,
            societyAccount = "civjobs_transit",
            fleetTiers = {
                { minTier = nil,         label = "Cortes City Cab",       model = "Vehicle.v_standard2_villefort_cortes_player" },
                { minTier = "top_rated", label = "Thrax Executive Sedan", model = "Vehicle.v_standard2_chevalier_thrax_player" },
                { minTier = "premier",   label = "Emperor Chauffeur",     model = "Vehicle.v_standard3_chevalier_emperor_player" },
            },
        },
        industrial = {
            id = "industrial",
            enabled = true,
            label = "Sanitation & Recovery",
            category = "Industrial & Towing",
            description = "Clear district waste routes, torch salvage wrecks for scrap, and recover stranded vehicles to impound depots.",
            icon = "recycle",
            paycheckBase = 240,
            paycheckIntervalSec = 600,
            conflictResource = "rp_salvage",
            autoDisableOnConflict = true,
            supportsTent = false,
            societyAccount = "civjobs_industrial",
            fleetTiers = {
                { minTier = nil,         label = "Colby Yard Pickup",       model = "Vehicle.v_standard25_thorton_colby_pickup_player" },
                { minTier = "top_rated", label = "Mackinaw Recovery Truck", model = "Vehicle.v_standard3_thorton_mackinaw_player" },
                { minTier = "premier",   label = "Kaukaz Heavy Hauler",     model = "Vehicle.cs_savable_kaukaz_bratsk_containers" },
            },
        },
    },

    duty = {
        paycheckIntervalSec = 600,
        activityWindowSec = 600, -- Must have verified activity within window to collect paycheck
        applyUniform = true,
    },

    stalls = {
        maxActiveTentsPerPlayer = 1,
        minTentSpacingMeters = 8.0,
        disconnectAutoPackSec = 300,
        infiniteStock = false,
        -- Verified Open77 prop aliases from open77-resources
        tentBlueprints = {
            streetfood = {
                { role = "counter",  model = "furniture.table.outdoor", forward = 1.6, right = 0.0,  up = 0.0, yawOffset = 0.0 },
                { role = "seating",  model = "furniture.chair.metal",   forward = 1.6, right = -1.6, up = 0.0, yawOffset = 90.0 },
                { role = "drop_mat", model = "pallet.wood.loaded",      forward = 0.0, right = 2.0,  up = 0.0, yawOffset = 0.0 },
                { role = "lamp",     model = "light.spot",              forward = 1.6, right = 1.2,  up = 1.8, yawOffset = 0.0 },
            },
            stylist = {
                { role = "counter",  model = "furniture.table.outdoor", forward = 1.6, right = 0.0,  up = 0.0, yawOffset = 0.0 },
                { role = "rack",     model = "sign.street",             forward = 1.8, right = -1.4, up = 0.0, yawOffset = 30.0 },
                { role = "drop_mat", model = "pallet.wood.loaded",      forward = 0.0, right = 2.0,  up = 0.0, yawOffset = 0.0 },
                { role = "lamp",     model = "light.spot",              forward = 1.6, right = 1.2,  up = 1.8, yawOffset = 0.0 },
            },
        },
    },

    supplyChain = {
        baseDeliveryFee = 60,
        perUnitDeliveryFee = 8,
        autoStageTimeoutSec = 300, -- Low-pop fallback: promotes 'ordered' -> 'staged_at_depot'
        selfPickupTimeoutSec = 600, -- Merchant may self-pickup after this age
        expiryRefundSec = 1800,     -- Refunds escrow if unfulfilled
        antiSelfDeal = true,
        retrieverPayoutBase = 160,
        courierPayoutBase = 140,
    },

    fleet = {
        depositAmount = 250,
        idleDespawnSec = 900,
        disconnectDespawnSec = 180,
        platePrefix = "CIV",
    },

    pos = {
        maxDistanceMeters = 6.0,
        offerTimeoutSec = 45,
        societyCutRate = 0.10,
    },

    minigames = {
        enabled = true,
        accessibilityMode = false,
        minDurationSec = 3.0,
        maxDurationSec = 25.0,
        tokenTtlSec = 45,
    },

    -- Built-in NPC Clientele fallback across all 7 jobs when no live player uses the service
    npcClientele = {
        enabled = true,
        idleBeforeSpawnSec = 45,    -- Seconds without live interaction before spawning an NPC client
        maxActivePerWorker = 1,
        maxGlobalNpcs = 24,
        clientTimeoutSec = 180,     -- NPC leaves cleanly if ignored
        npcPayoutMultiplier = 0.80, -- Keeps live player RP more rewarding than NPC jobs
        npcRecords = {
            "Character.AsianFemale",
            "Character.AsianMale",
            "Character.CitizenRichFemale",
            "Character.CitizenRichMale",
            "Character.CitizenRichFemaleCasual",
            "Character.CitizenRichMaleCasual",
            "Character.CitizenAldecaldosFemale",
            "Character.CitizenAldecaldosMale",
            "Character.CitizenBikerFemale",
            "Character.CitizenBikerMale",
            "Character.Arasaka_Coworker",
            "Character.CitizenArasakaHatoCorpoMale",
        },
        perJob = {
            streetfood = { enabled = true, requireDeployedTent = true,  basePayout = 55,  tipMax = 15 },
            stylist    = { enabled = true, requireDeployedTent = true,  basePayout = 140, tipMax = 35 },
            retrieval  = { enabled = true, requireDeployedTent = false, basePayout = 145, tipMax = 20 },
            delivery   = { enabled = true, requireDeployedTent = false, basePayout = 125, tipMax = 20 },
            utility    = { enabled = true, requireDeployedTent = false, basePayout = 155, tipMax = 25 },
            cab        = { enabled = true, requireDeployedTent = false, basePayout = 135, tipMax = 30 },
            industrial = { enabled = true, requireDeployedTent = false, basePayout = 165, tipMax = 25 },
        },
    },

    utility = {
        basePayout = 175,
        coopMultiplier = 1.50,
        coopSyncWindowSec = 15,
        maxOpenFaults = 4,
    },

    cab = {
        baseFare = 35,
        farePer100m = 18,
        minBillableMeters = 100.0,
        maxTickJumpMeters = 120.0,
        meterIntervalSec = 2,
        premierMultiplier = 1.35,
    },

    industrial = {
        dumpsterPayout = 65,
        routeCompletionBonus = 80,
        salvageScrapValue = 45,
        wreckRegrowSec = 300,
        toolRepairCost = 40,
        towBasePayout = 210,
        refuelPayout = 95,
        coopCrewBonus = 1.25,
        depotDropRadius = 15.0,
        towMode = "winch_load",
        maxOpenRecoveryCalls = 4,
    },

    ui = {
        agencyKey = "F6",
        merchantKey = "F7",
        cataloguePageSize = 64, -- Respects Lua-to-WebUI 1,024-value payload limit
    },
}
