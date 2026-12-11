# Changelog

All notable changes to `open77_civjobs` are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
