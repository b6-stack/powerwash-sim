# GrimeBlast Prefab Authoring Contract

Every new mesh, prop, pool, wall bay, or trim module MUST be created as a self-contained `.tscn` prefab derived from `prefabs/_template/cleanable_prefab.tscn` (root script: `CleanablePrefab`).

## Rules (Zero Seam / Zero Burial Guarantee)
1. **Grounded pivot**: Root `Node3D` sits at local `y = 0.0`. No cleanable part sinks below `y = -0.03` unless `allow_buried_below_zero = true`.
2. **Zero overlap**: Sibling `CleanableSurface` boxes must butt flush or leave a tiny visual gap — do not interpenetrate > `2.5 cm` (e.g. skimmers sit *on top* of deck top `y = 0.15`, not inside it; copings span *between* corner posts).
3. **Explicit `bot_role`**: Set `default_bot_role` on the prefab root and override individual children where needed:
   - `FLOOR` (1) — walkable flat ground/deck/carpet (`exclude_from_navmesh = false` or group `nav_walkable`)
   - `WALL` (2) — vertical wall/siding/panel (`Vertical` fan, parallel strafe rail)
   - `THIN_HORIZ_STRIP` (3) — coping/fascia/gutter (`Horizontal` fan, parallel rail)
   - `PROP_360` (4) — multi-sided furniture/fixture/jacuzzi (360° ring + NavMesh orbit)
   - `TWO_SIDED_LOW_TRIM` (5) — pool coping / low divider needing opposite-side anchors
   - `DECOR_ONLY` (6) — non-cleanable water, soil, emissive glass/bulbs
4. **Explicit `category_tags`**: Tag every prefab cleanly (`walls`, `floors`, `glass`, `pools`, `furniture`, `seating`, `fixtures`, `trim`, `gutters`, `decor`) for the Priority Queue and `BotProfile` personalities.
5. **Forward Axis, Cleaning Vectors & Placement Coherence**:
   - **Local `+Z` is ALWAYS the front** (where chairs, benches, loungers, wall mounts, signs, and heaters face).
   - **Nested set prefabs** (e.g., chairs inside `cafe_set.tscn`) MUST face inward toward the set center (`dot >= 0.85`) and never overlap sibling footprints.
   - Set `walkway_clearance` (default `0.70 m`), `orient_mode` (`FREE`, `FACE_FOCAL`, `FACE_WALL_OUT`, `PAIR_WITH_SEAT`), and `keep_clear_front_depth` for any directional/wall-mounted prefab so no other prop can block its cleaning vector.
   - Declare **`hot_zones`** (`PackedStringArray` of child `CleanableSurface` node names) for tricky/bracket/grille/rim/leg/slat sub-parts. `CleanablePrefab.validate()` checks every hot zone resolves, and the Auto-Clean Bot finishes each prefab atomically (hot zones first, then body) before moving to another object!
   - Every spawner in `level_generator.gd` MUST call `_reserve_prefab(pf)` (reserving both rotated footprint AND keep-clear corridor), keep doorway aprons clear (`_reserve_entry_apron`), and pair seating with bins (`_spawn_bench_with_bin`).
6. **Approach Anchors**: Add `Marker3D` nodes under `ApproachAnchors/` at safe standing height `y = 0`, outside the solid prop footprint.
7. **Verify in isolation AND across 24 generated levels before shipping**:
   ```powershell
   & "D:\ProgrammingRepo\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path "d:\ProgrammingRepo\PowerWash" --script res://tests/prefab_harness.gd -- res://prefabs/<cat>/<name>.tscn
   & "D:\ProgrammingRepo\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path "d:\ProgrammingRepo\PowerWash" --script res://tests/placement_audit.gd
   ```

## Scaffolding a new prefab
```powershell
.\tests\new_prefab.ps1 -Name fire_pit -Category props
```
