# GrimeBlast Prefab & Testing Rules

- When creating new meshes, props, walls, roof eaves, pools, or decor, always scaffold from `prefabs/_template/cleanable_prefab.tscn` (via `tests/new_prefab.ps1`) and follow `prefabs/README.md`.
- Always set explicit `bot_role` and `category_tags` on `CleanablePrefab` / `CleanableSurface` instead of relying on name heuristics.
- Never bury cleanable parts below `y = 0` or overlap cleanable sibling AABBs > `2.5 cm`.
- Verify every new prefab in isolation using `tests/prefab_harness.gd` on base stats before placing it into `main.tscn` or `level_generator.gd`.
- Never add bot crouching (`1.55 m` standing eye height) and never push to GitHub unless explicitly asked.
