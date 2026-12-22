# GrimeBlast Prefab & Testing Rules

- When creating new meshes, props, walls, roof eaves, pools, or decor, always scaffold from `prefabs/_template/cleanable_prefab.tscn` (via `tests/new_prefab.ps1`) and follow `prefabs/README.md`.
- Always set explicit `bot_role`, `category_tags`, `orient_mode`, `walkway_clearance`, `keep_clear_front_depth` (for directional/wall-mounted prefabs), `hot_zones` (priority/tricky child node names cleaned first inside the prefab), and keep **local `+Z` as the front/facing axis** on every prefab.
- Never bury cleanable parts below `y = 0`, never overlap cleanable sibling AABBs > `2.5 cm`, and always point nested seats/chairs **inward toward their parent table/center** (`CleanablePrefab.validate()` enforces this and verifies every `hot_zone` resolves!).
- In `level_generator.gd`, every prop spawner MUST reserve both its real rotated footprint and its `+Z` cleaning-vector corridor (`_reserve_prefab` / `_find_open_spot`), keep doorway aprons clear (`_reserve_entry_apron`), face benches/loungers toward the focal point (`_yaw_toward`), and pair related items (e.g. `_spawn_bench_with_bin`).
- Auto-Clean Bot finishes all sub-parts of one object cluster atomically (`hot_zones` first, then body) before moving to another object when `BotProfile.finish_prop_strictness >= 0.70`.
- Verify every new prefab in isolation using `tests/prefab_harness.gd` (base stats) AND run `tests/placement_audit.gd` (24-level multi-seed coherence check) after touching placement logic.
- Never add bot crouching (`1.55 m` standing eye height) and never push to GitHub unless explicitly asked.
