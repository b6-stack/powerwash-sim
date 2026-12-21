extends Node3D

## Hosts any fixed or procedurally generated GrimeBlast level built by LevelGenerator.

const LEVEL_GEN_SCRIPT := preload("res://scripts/level_generator.gd")

@onready var level_root: Node3D = $LevelRoot
@onready var player: CharacterBody3D = $Player
@onready var hud: CanvasLayer = $HUD


func _ready() -> void:
	var theme := "office_courtyard"
	var seed_val := 1042
	var density := 1.0
	var dirt_level := 1.0
	var scale_mult := 1.6
	var pool_mode := "auto"

	if has_node("/root/GameState"):
		var gs = get_node("/root/GameState")
		theme = gs.proc_theme
		seed_val = gs.proc_seed
		density = gs.proc_density
		dirt_level = gs.proc_dirt_level
		scale_mult = gs.proc_scale
		pool_mode = gs.proc_pool_mode

	var gen: Node3D = LEVEL_GEN_SCRIPT.new()
	gen.name = "GeneratedLevel"
	level_root.add_child(gen)
	gen.generate(theme, seed_val, density, dirt_level, player, scale_mult, pool_mode)
	call_deferred("_bake_nav")

	if hud and hud.has_method("refresh_surfaces"):
		hud.refresh_surfaces()


func _bake_nav() -> void:
	LevelNavBaker.bake_level_navmesh(self, true)
