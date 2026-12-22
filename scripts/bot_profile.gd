class_name BotProfile
extends Resource

## Data-driven personality tuning for the GrimeBlast Auto-Clean Bot.
## Every profile keeps NavMesh-safe, standing-height (1.55m), smooth washer behavior —
## variance only affects high-level strategy, pacing, and gentle standoff offsets.

enum OrderMode {
	NEAREST_CLUSTER = 0,
	STRICT_PRIORITY = 1,
	BIGGEST_FIRST = 2,
	TOP_DOWN = 3,
}

enum WallSweepStyle {
	VERTICAL_COLUMNS = 0, ## Start at nearest end, march vertical columns top<->bottom cleanly to the far end.
	WINDOW_WIPER = 1,     ## Start at nearest end, sweep horizontal rows top-to-bottom alternating L->R / R->L.
	MIXED = 2,            ## Picks Vertical Columns or Window Wiper per wall (locked once per wall).
}

@export var id: String = "pro"
@export var display_name: String = "The Pro"
@export_multiline var description: String = "Demo-calibrated workhorse: 40 deg wide sweeps, vertical walls, horizontal floors and trims."

@export_range(0.50, 0.98, 0.01) var nozzle_narrow_ratio: float = 0.84
@export_range(0.75, 0.99, 0.01) var nozzle_pinpoint_ratio: float = 0.92
@export_range(0.0, 1.0, 0.05) var foam_preference: float = 0.65
@export_range(0.0, 2.5, 0.05) var foam_duration_sec: float = 1.15
@export_range(-0.45, 0.55, 0.05) var standoff_offset_m: float = 0.0
@export_range(0.0, 0.35, 0.02) var standoff_jitter_m: float = 0.08
@export_range(0.65, 1.35, 0.05) var pace_multiplier: float = 1.0
@export_enum("NearestCluster", "StrictPriority", "BiggestFirst", "TopDown") var order_mode: int = OrderMode.NEAREST_CLUSTER
@export_range(0.0, 1.0, 0.05) var tie_break_randomness: float = 0.08
@export_range(0.0, 0.5, 0.05) var direction_flip_chance: float = 0.15
@export_range(0.0, 1.0, 0.05) var finish_prop_strictness: float = 0.8
@export_range(0.0, 3.0, 0.1) var admire_object_sec: float = 1.0 ## Seconds the bot pauses to admire a completed object before moving on.
@export_enum("VerticalColumns", "WindowWiper", "Mixed") var wall_sweep_style: int = WallSweepStyle.WINDOW_WIPER
@export var default_priority_order: PackedStringArray = PackedStringArray()


static func create_default_pro() -> BotProfile:
	var p := BotProfile.new()
	p.id = "pro"
	p.display_name = "The Pro"
	p.description = "Demo-calibrated workhorse: 40 deg wide sweeps, vertical walls, horizontal floors and trims."
	return p
