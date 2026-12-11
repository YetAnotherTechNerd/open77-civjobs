# Changelog

All notable changes to `open77_civjobs` are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-11 — Phase 4: Hardening, Adapters & Walked Coordinates

### Added
- **Walked Night City Coordinate Pack (`shared/locations.lua`):** Upgraded vendor zones, fixed stalls, depots, utility fault nodes, sanitation routes, and Rancho salvage wrecks (`thorton`, `quadra`, `mizutani`, `archer`, `makigai`) using walked world coordinates verified against `open77-resources/rp` (`measured = true`), plus `CivJobsLocations.getCoordinateStats()`.
- **Diagnostics & Disconnect Recovery (`server/main.lua`, `server/jobs/stylist.lua`, `server/jobs/cab.lua`):** Added `getDiagnostics` export and `/civjobs diag` command (reporting bridge modes, conflicts, on-duty counts, and coordinate stats), plus `onPlayerDropped` cleanup for non-duty Stylist customers (`clearTemporaryOutfit`) and Cab passengers (open hails & active rides).
- **Phase 4 Test Suite (`tests/test_phase4_hardening_adapters.lua`):** Verifies `rp_*` pack adapters, `opx_infinity` adapters, `rp_streetfood`/`rp_delamain`/`rp_salvage` conflict toggling, disconnect recovery, and walked coordinate bounds.

### Changed
- **Bridge Adapter Hardening (`server/bridges/*.lua`):** Aligned `jobs_identity.lua` (`rp_jobs:eligible`/`setDuty` table requirement format, live `rp_jobs:workEpoch` sync, `rp_identity:fullName`), `economy.lua` (`rp_economy:walletRead` & `rp_bank:getAccount`), `inventory_needs.lua` (`rp_needs:apply(pid, delta, label)` 3-arg signature), and `wardrobe.lua` (`open77_wardrobe_ui` detection).
- Bumped manifest version in `open77.lua` to `"1.0.0"`.

## [0.4.0] - 2026-12-11 — Phase 3: Industrial Operations

### Added
- **Sanitation, Salvage & Vehicle Recovery (`server/jobs/industrial.lua`, `client/jobs/industrial.lua`):**
  - **Sanitation Routes:** District dumpster loops with `open77_containers:consume` integration, duplicate-stop protection, reclamation drop payouts, and route completion bonuses.
  - **Salvage Yards & Tool Durability:** Cutting torch (`tool_cutting_torch`) and prybar (`tool_crowbar`) durability tracking (`0–100%`), `"torch_winch"` minigame yield & wear scaling (*Masterwork* gives `50%` wear + bonus scrap; *Fail* triggers spark VFX and `1.75x` wear), timed wreck regrowth, paid tool repair (`$40`), and `1.25x` co-op yard bonus when multiple industrial workers are on duty.
  - **Vehicle Recovery & Roadside Refuel:** Controlled winch-and-load fallback (`winch_load`), `Open77.vehicles.setTransform` impound delivery, `open77_fuel:refuel` roadside assistance, `ALT+click` vehicle context actions, and `/civjobs tow` command.
- **WebUI Counter / Dispatch Extensions (`web/app.js`):** Added live controls for Sanitation Routes, Salvage Kit & Wrecks, and Recovery / Refuel calls.
- **Phase 3 Test Suite (`tests/test_phase3_industrial.lua`):** Verifies sanitation routes, torch durability/regrowth/repair/co-op scrap sale, winch/setTransform towing, `open77_fuel:refuel`, and `rp_salvage` conflict blocking.

## [0.3.0] - 2026-12-11 — Phase 2: City Utility & Cab / Chauffeur

### Added
- **City Utility & Tech Maintenance (`server/jobs/utility.lua`, `client/jobs/utility.lua`):** Municipal SCSM/relay/holo-ad faults with `open77_devices:disable`/`clear` prompt overrides, `electric.arc` & `electric.industrial_arm` spark VFX, `"circuit"` calibration minigame with spark retry on slip, 2-player synchronized High-Voltage Substation co-op breakers (`1.5x` bonus), and merchant stall service calls.
- **Cab / Chauffeur & Transit (`server/jobs/cab.lua`, `client/jobs/cab.lua`):** Driver availability toggle, `/civjobs hail` waypoint hails, driver-seat check (`seat_front_left`), server-authoritative 2-second distance meter with `120 m` anti-teleport spike filtering, `100 m` minimum billable ride guard, atomic P2P settlement, and post-ride 1–5★ rating prompt.
- **WebUI Counter / Dispatch Extensions (`web/app.js`):** Added live controls for Utility Tech faults/breakers and Cab dispatch/hails/meter.
- **Phase 2 Test Suite (`tests/test_phase2_utility_cab.lua`):** Verifies SCSM overrides, spark slip retry, co-op substation sync, cab meter anti-teleport filtering, and ride settlement/rating.

## [0.2.0] - 2026-12-11 — Phase 1 Vertical Slice

### Added
- **Street Food Stand (`server/jobs/streetfood.lua`, `client/jobs/streetfood.lua`):** Timed grill cooking with `fire.tiny` VFX (`Open77.effects.create`), Pass Tray quality tiers (*Scorched* / *Standard* / *Prime* / *Masterchef*), player POS serving (`rp_needs` + `Open77.heldItems.hold`), Pass Tray NPC serving without double-deducting ingredients, and Corporate Catering crate fallback.
- **Boutique & Stylist (`server/jobs/stylist.lua`, `client/jobs/stylist.lua`):** Fitting Pad sessions (`ALT+click` context menu & ground circle), single-owner shift-uniform pre-check, 64-item paginated Lookbook filtered to live boutique rack stock, live `open77_appearance:setTemporaryOutfit` previews, Tailoring minigame commission bonus, permanent wardrobe commit (`Open77.clothing.set` snake_case mapping), and guaranteed `clearTemporaryOutfit` rollback on decline or exit.
- **Goods Retrieval & Last-Mile Delivery (`server/jobs/retrieval.lua`, `server/jobs/delivery.lua`, `client/jobs/retrieval.lua`, `client/jobs/delivery.lua`):** Live merchant order runs + standing dock restock and Megabuilding parcel-locker contracts, Cargo & Hand-Off minigames, dynamic GPS & drop-off mat ground markers, and face-to-face courier express bonuses.
- **WebUI Live Counter / Dispatch Tab (`web/`):** Added contextual UI controls for grilling, catering, stylist tailoring/POS offers, retrieval manifests, and courier deliveries.
- **Phase 1 Test Suite (`tests/test_phase1_vertical_slice.lua`):** Added end-to-end vertical-slice tests covering the full supply chain, live try-on, grill cooking, and solo fallbacks.

### Fixed
- Fixed `server/bridges/wardrobe.lua` to match Open77's 2-arg `Open77.clothing.equip(playerId, itemRecord)` and snake_case slot keys in `Open77.clothing.set`.

## [0.1.0] - 2026-12-11 — Phase 0 Release

### Added
- **Resource Skeleton & Manifest (`open77.lua`):** Configured least-privilege OPEN//77 permissions (including `world.npcs`), explicit Lua 5.4 script load ordering, `web_files`, and server exports.
- **SQL & KVP Persistence (`sql/001_civjobs.sql`, `server/bridges/persistence.lua`):** Added 9-table SQL schema (`civjobs_profiles`, `civjobs_job_reputation`, `civjobs_shifts`, `civjobs_stalls`, `civjobs_stall_inventory`, `civjobs_supply_orders`, `civjobs_transactions`, `civjobs_wardrobe_purchases`, `civjobs_ratings`) with automatic `Open77.kvp` (`compareAndSet`) fallback.
- **5 Framework Bridge Adapters (`server/bridges/`):** Auto-detecting `standalone`, `opx_infinity`, and `rp_*` (`rp_economy`, `rp_bank`, `rp_jobs`, `rp_inventory`, `rp_needs`, `open77_equipment`) integration for economy, jobs/identity, inventory/needs, wardrobe, and persistence.
- **Server Core Engines (`server/core/`):**
  - `duty.lua`: Clock-in/out, monotonic `workEpoch` validation, `open77_appearance` temporary uniforms, and AFK-gated periodic paychecks.
  - `stalls.lua`: Deployable street tents inside approved Night City vendor zones with spacing/per-player limits, persistent rack/pantry stock, and disconnect auto-pack.
  - `supply_chain.lua`: End-to-end wholesale order state machine (`ordered -> retrieving -> staged_at_depot -> out_for_delivery -> delivered -> unpacked`), escrow handling, anti-self-deal guards, and low-pop auto-stage/self-pickup fallbacks.
  - `reputation.lua`: Uber-like 1–5 star player rating system, reliability percentage (`completed / (completed + cancelled)`), optional service tags, pair cooldown anti-boosting, and dynamic service tiers (`Low Rated`, `New`, `Verified`, `Top Rated`, `Premier`).
  - `npc_clientele.lua`: Built-in NPC Clientele across all 7 tracks (`streetfood`, `stylist`, `retrieval`, `delivery`, `utility`, `cab`, `industrial`) when no live players use a worker's service, deducting real merchant stock, equipping purchased stylist garments via `Open77.npcs.setEquipment`, and scaling tips by minigame performance without altering player star ratings.
  - `fleet.lua`, `dispatcher.lua`, `pos.lua`, `minigames.lua`: Fleet vehicle leasing/deposits, exclusive contract claiming, consented two-player POS (`Open77.playerInteractions`), and one-shot server-validated minigame challenge tokens.
- **Client & Offline WebUI SPA (`client/`, `web/`):** Click-through Active Shift Mini-HUD, Job Agency & Shift Terminal, Merchant Stock & Tent Dashboard (with 64-item paginated catalogue and live supply tracker), and reusable pure-ASCII Cyberpunk Skill Minigame Host (`grill`, `tailoring`, `cargo`, `circuit`, `torch_winch`).
- **Automated Test Suite (`tests/test_civjobs_core.lua`):** Standalone Lua 5.4 test suite covering all Phase 0 core engines, bridge modes, reputation tiers, and NPC clientele lifecycles.
- **Project Documentation:** Added MIT `LICENSE`, `README.md`, and `docs/DESIGN.md`.
