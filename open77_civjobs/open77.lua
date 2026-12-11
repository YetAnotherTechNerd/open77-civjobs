resource "open77_civjobs"
version "1.0.0"
open77_version "*"
auto_start true
reload_policy "transactional"

dependencies {
    "open77_appearance >=0.2.0",
    "open77_player_interactions",
    "open77_contextmenu",
    "open77_worldui",
    "open77_uikit",
    "open77_notifications",
    "open77_zones",
    "open77_groundcircle",
    "open77_vehicles",
    -- Phase 1-3 optional platform modules (enable as tracks come online):
    -- "open77_actions >=0.1.0",
    -- "open77_containers",
    -- "open77_devices",
    -- "open77_blips",
    -- "open77_icons",
    -- "open77_seating",
    -- "open77_furniture",
    -- "open77_helditems",
}

permissions {
    "network.events",
    "database.access",
    "state.write",
    "runtime.commands",
    "world.vehicles",
    "world.vehicles.appearance",
    "world.props",
    "world.effects",
    "world.npcs",
    "players.interactions.control",
    "players.interactions.read",
    "players.attachments.control",
    "map.control",
    "map.read",
    "webui.cursor",
    "webui.modal",
    "input.actions",
}

shared_scripts {
    "shared/util.lua",
    "shared/config.lua",
    "shared/uniforms.lua",
    "shared/locations.lua",
    "shared/items_catalogue.lua",
}

server_scripts {
    "server/bridges/persistence.lua",
    "server/bridges/jobs_identity.lua",
    "server/bridges/economy.lua",
    "server/bridges/inventory_needs.lua",
    "server/bridges/wardrobe.lua",
    "server/core/reputation.lua",
    "server/core/duty.lua",
    "server/core/stalls.lua",
    "server/core/supply_chain.lua",
    "server/core/fleet.lua",
    "server/core/dispatcher.lua",
    "server/core/npc_clientele.lua",
    "server/core/pos.lua",
    "server/core/minigames.lua",
    "server/jobs/streetfood.lua",
    "server/jobs/stylist.lua",
    "server/jobs/retrieval.lua",
    "server/jobs/delivery.lua",
    "server/jobs/utility.lua",
    "server/jobs/cab.lua",
    "server/jobs/industrial.lua",
    "server/main.lua",
}

client_scripts {
    "client/core/notifications.lua",
    "client/core/map_blips.lua",
    "client/core/context.lua",
    "client/core/tent_placement.lua",
    "client/core/minigames.lua",
    "client/jobs/streetfood.lua",
    "client/jobs/stylist.lua",
    "client/jobs/retrieval.lua",
    "client/jobs/delivery.lua",
    "client/jobs/utility.lua",
    "client/jobs/cab.lua",
    "client/jobs/industrial.lua",
    "client/main.lua",
}

web_files {
    "web/**",
}

web_ui_page "web/index.html"
web_ui_auto_create false
