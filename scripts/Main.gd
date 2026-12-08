extends Node3D

const Palette = preload("res://scripts/Palette.gd")
const SoundFXScript = preload("res://scripts/SoundFX.gd")
const LevelGenerator = preload("res://scripts/LevelGenerator.gd")
const BusUnitScript = preload("res://scripts/BusUnit.gd")
const RiderUnitScript = preload("res://scripts/RiderUnit.gd")

const CELL_SIZE: float = 1.16
const MIN_BAYS: int = 3
const MAX_BAYS: int = 7
const DEFAULT_BAYS: int = 4
const BAY_SPACING: float = 1.44
const STATION_ROAD_Z: float = -1.05

# Center rotating carousel & dual side feeder constants (4 riders wide, matching the video!)
const LOOP_COLS: int = 16
const LOOP_LANES: int = 4
const LANE_SPACING: float = 0.34
const LOOP_ROT_SPEED: float = 1.85 # continuous constant-speed clockwise rotation!
const FEEDER_ROW_SPACING: float = 0.44
const MAX_FEEDER_ROWS_PER_SIDE: int = 16 # up to 64 visible riders per side!

# Loaded 3D props. Vehicles are built in code so the nose stays readable.
var _scene_passenger: PackedScene
var _scene_tree: PackedScene
var _scene_sign: PackedScene
var _font: Font

# Scene roots
var _world_root: Node3D
var _level_root: Node3D
var _bays_root: Node3D
var _buses_root: Node3D
var _riders_root: Node3D
var _camera: Camera3D
var _sfx: Node

# Rotating carousel + dual feeder tracks
var _loop_curve: Curve3D
var _loop_len: float = 1.0
var _loop_phase: float = 0.0
var _left_merge_dist: float = 0.0
var _right_merge_dist: float = 0.0
var _left_feeder_curve: Curve3D
var _right_feeder_curve: Curve3D

# Carousel slots: Array of size LOOP_COLS * LOOP_LANES (RiderUnit or null)
var _loop_slots: Array = []
# Left & right feeder active riders: 4 lanes per side -> _feeder_lanes[side][lane] = Array[RiderUnit]
var _feeder_lanes: Array = [[[], [], [], []], [[], [], [], []]]
# Pending off-screen colors waiting to come down the left & right feeder paths
var _pending_feeder_colors: Array = [[], []] # [left_colors, right_colors]

# Game state
var _current_level: int = 1
var _grid_w: int = 6
var _grid_h: int = 5
var _grid_origin: Vector3 = Vector3.ZERO
var _grid_occupancy: Array = []
var _unlocked_bays: int = DEFAULT_BAYS
var _bays: Array = []
var _bay_visuals: Array[Dictionary] = []

var _buses: Array = []
var _boarding_riders_count: int = 0
var _total_riders_in_level: int = 0
var _boarded_riders_total: int = 0

var _board_cooldown: float = 0.0
var _hovered_bus: Node3D = null
var _level_won: bool = false
var _jam_banner_shown: bool = false
var _board_chain_count: int = 0
var _chain_reset_timer: float = 0.0

# HUD references
var _hud_layer: CanvasLayer
var _top_bar: PanelContainer
var _bot_bar: PanelContainer
var _lbl_level: Label
var _lbl_riders: Label
var _lbl_spots: Label
var _lbl_spots_title: Label
var _btn_spot_minus: Button
var _btn_spot_plus: Button
var _btn_shuffle: Button
var _btn_mute: Button
var _btn_prev: Button
var _btn_next: Button
var _btn_restart: Button
var _btn_replay: Button
var _btn_next_lvl: Button
var _btn_jam_retry: Button
var _jam_label: Label
var _win_title: Label
var _title_root: Control
var _title_card: PanelContainer
var _title_main: Label
var _title_sub: Label
var _title_tagline: Label
var _btn_play: Button
var _title_open: bool = true
var _toast_label: Label
var _toast_timer: float = 0.0
var _jam_panel: PanelContainer
var _jam_add_btn: Button
var _win_panel: PanelContainer
var _win_subtitle: Label
var _last_touch_ms: int = 0


func _ready() -> void:
	_load_assets()
	_setup_audio()
	_setup_environment_and_camera()
	_setup_static_diorama()
	_setup_hud()
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_load_level(1)


func _load_assets() -> void:
	_scene_passenger = load("res://assets/models/passenger.glb")
	_scene_tree = load("res://assets/models/prop_tree.glb")
	_scene_sign = load("res://assets/models/prop_sign.glb")
	_font = load("res://assets/fonts/Nunito-ExtraBold.ttf")


func _setup_audio() -> void:
	_sfx = Node.new()
	_sfx.set_script(SoundFXScript)
	add_child(_sfx)


func _setup_environment_and_camera() -> void:
	# Flat clear background and a restrained key light. The old filmic sky
	# plus a bright fill was blowing the palette out to pastel.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.18, 0.58, 0.95)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.76)
	env.ambient_light_energy = 0.38
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	env.glow_enabled = false
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.12

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_energy = 0.92
	sun.light_color = Color(1.0, 0.98, 0.94)
	sun.light_specular = 0.15
	sun.shadow_enabled = true
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 0.8
	sun.shadow_blur = 0.35
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 40.0
	sun.rotation_degrees = Vector3(-50.0, 32.0, 0.0)
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.12
	fill.light_color = Color(0.75, 0.84, 1.0)
	fill.light_specular = 0.0
	fill.rotation_degrees = Vector3(-18.0, -150.0, 0.0)
	add_child(fill)

	_camera = Camera3D.new()
	_camera.fov = 36.0
	_camera.near = 0.2
	_camera.far = 80.0
	add_child(_camera)
	_camera.make_current()


func _setup_static_diorama() -> void:
	_world_root = Node3D.new()
	add_child(_world_root)

	# Saturated lawn. Large enough that a closer camera never shows a void.
	_add_box(_world_root, Vector3(90.0, 0.5, 90.0), Vector3(0.0, -0.42, 2.0), Color(0.13, 0.58, 0.22), 0.92)

	# Parking apron just around the lot. Kept short so it doesn't become an empty field.
	_add_box(_world_root, Vector3(36.0, 0.28, 14.0), Vector3(0.0, -0.28, 5.2), Color(0.40, 0.48, 0.58), 0.9)

	# Station plaza under the carousel.
	_add_box(_world_root, Vector3(14.0, 0.18, 4.2), Vector3(0.0, -0.08, -2.55), Color(0.24, 0.28, 0.34), 0.86)
	# White curb between the plaza and the lot.
	_add_box(_world_root, Vector3(52.0, 0.14, 0.18), Vector3(0.0, -0.01, -0.22), Color(0.96, 0.97, 0.98), 0.7)
	# Station road in front of the bays.
	_add_box(_world_root, Vector3(50.0, 0.16, 1.45), Vector3(0.0, -0.06, STATION_ROAD_Z), Color(0.14, 0.16, 0.20), 0.9)
	for i in range(-16, 17):
		_add_box(_world_root, Vector3(0.62, 0.025, 0.09), Vector3(float(i) * 1.35, 0.025, STATION_ROAD_Z), Color(0.98, 0.86, 0.22), 0.55)

	# Build the iconic Rotating Center Carousel + Left & Right Side Feeder Tracks!
	_build_carousel_and_feeders()

	# Build curved/fanned 7 loading bay slots right below the carousel
	_bays_root = Node3D.new()
	_world_root.add_child(_bays_root)
	_build_bay_slots()

	# Cute framing trees & signs on the outer lawn
	var tree_positions := [
		Vector3(-7.6, 0.0, -4.2),
		Vector3(7.6, 0.0, -4.2),
		Vector3(-8.4, 0.0, -7.8),
		Vector3(8.4, 0.0, -7.8),
		Vector3(-8.6, 0.0, 2.2),
		Vector3(8.6, 0.0, 2.2),
	]
	for idx in range(tree_positions.size()):
		if _scene_tree != null:
			var t := _scene_tree.instantiate()
			t.position = tree_positions[idx]
			t.rotation.y = float(idx) * 1.2
			t.scale = Vector3.ONE * (0.90 + float(idx % 3) * 0.12)
			_world_root.add_child(t)

	if _scene_sign != null:
		for sx in [-6.15, 6.15]:
			var sign_node := _scene_sign.instantiate()
			sign_node.position = Vector3(sx, 0.05, -3.5)
			_world_root.add_child(sign_node)

	_level_root = Node3D.new()
	add_child(_level_root)
	_buses_root = Node3D.new()
	add_child(_buses_root)
	_riders_root = Node3D.new()
	add_child(_riders_root)


func _build_carousel_and_feeders() -> void:
	var y := 0.14

	# 1. CLOSED ROTATING CENTER CAROUSEL (rounded triangle / D-loop like the video!)
	# Goes CLOCKWISE when viewed from above (+X right, +Z down):
	# dist=0 is Bottom-Center (~6:00 boarding exit!) -> Left Merge (~8:30-9:00) -> Top Apex (12:00) -> Right Merge (~3:00-3:30) -> Bottom-Center
	_loop_curve = Curve3D.new()
	_loop_curve.bake_interval = 0.06
	_loop_curve.add_point(Vector3(0.0, y, -4.45), Vector3(1.35, 0.0, 0.0), Vector3(-1.35, 0.0, 0.0))
	_loop_curve.add_point(Vector3(-2.65, y, -5.20), Vector3(0.75, 0.0, 0.55), Vector3(-0.40, 0.0, -0.80))
	_loop_curve.add_point(Vector3(-1.70, y, -6.75), Vector3(-0.55, 0.0, 0.65), Vector3(0.55, 0.0, -0.65))
	_loop_curve.add_point(Vector3(0.0, y, -7.75), Vector3(-0.95, 0.0, 0.0), Vector3(0.95, 0.0, 0.0))
	_loop_curve.add_point(Vector3(1.70, y, -6.75), Vector3(-0.55, 0.0, -0.65), Vector3(0.55, 0.0, 0.65))
	_loop_curve.add_point(Vector3(2.65, y, -5.20), Vector3(0.40, 0.0, -0.80), Vector3(-0.75, 0.0, 0.55))
	_loop_curve.add_point(Vector3(0.0, y, -4.45), Vector3(1.35, 0.0, 0.0), Vector3(-1.35, 0.0, 0.0))
	_loop_len = _loop_curve.get_baked_length()

	# Left merge junction (~8:30-9:00) and Right merge junction (~3:00-3:30)
	_left_merge_dist = _loop_curve.get_closest_offset(Vector3(-2.65, y, -5.25))
	_right_merge_dist = _loop_curve.get_closest_offset(Vector3(2.65, y, -5.25))

	# 2. LEFT FEEDER TRACK (dist=0 at ~8:30-9:00 merge mouth, curving up to top-left!)
	_left_feeder_curve = Curve3D.new()
	_left_feeder_curve.bake_interval = 0.06
	_left_feeder_curve.add_point(Vector3(-3.35, y, -5.45), Vector3.ZERO, Vector3(-0.95, 0.0, -0.35))
	_left_feeder_curve.add_point(Vector3(-4.95, y, -6.40), Vector3(0.45, 0.0, 0.70), Vector3(-0.40, 0.0, -0.85))
	_left_feeder_curve.add_point(Vector3(-5.25, y, -8.45), Vector3(0.0, 0.0, 0.90), Vector3(0.15, 0.0, -1.0))
	_left_feeder_curve.add_point(Vector3(-4.50, y, -11.90), Vector3(-0.25, 0.0, 0.95), Vector3.ZERO)

	# 3. RIGHT FEEDER TRACK (exact mirror image curving down from top-right to ~3:00-3:30 merge mouth!)
	_right_feeder_curve = Curve3D.new()
	_right_feeder_curve.bake_interval = 0.06
	_right_feeder_curve.add_point(Vector3(3.35, y, -5.45), Vector3.ZERO, Vector3(0.95, 0.0, -0.35))
	_right_feeder_curve.add_point(Vector3(4.95, y, -6.40), Vector3(-0.45, 0.0, 0.70), Vector3(0.40, 0.0, -0.85))
	_right_feeder_curve.add_point(Vector3(5.25, y, -8.45), Vector3(0.0, 0.0, 0.90), Vector3(-0.15, 0.0, -1.0))
	_right_feeder_curve.add_point(Vector3(4.50, y, -11.90), Vector3(0.25, 0.0, 0.95), Vector3.ZERO)

	# Build crisp 4-wide white-walled curved track geometry for all 3 paths!
	_build_track_mesh(_loop_curve, true, 1.56, true)
	_build_track_mesh(_left_feeder_curve, false, 1.52, false)
	_build_track_mesh(_right_feeder_curve, false, 1.52, false)

	# Visible bottom-center boarding exit mat right at the 6:00 railing break!
	var exit_pos := _loop_curve.sample_baked(0.0)
	_add_box(_world_root, Vector3(1.55, 0.06, 0.72), Vector3(exit_pos.x, 0.09, exit_pos.z + 0.65), Color(0.96, 0.97, 0.99), 0.55)
	_add_box(_world_root, Vector3(1.15, 0.02, 0.14), Vector3(exit_pos.x, 0.13, exit_pos.z + 0.76), Color(0.98, 0.80, 0.18), 0.45)

	# Subtle rotating chevron arrows painted on the center track floor so the rotation reads instantly!
	var arrow_mat := _make_mat(Color(1.0, 0.72, 0.05), 0.55)
	arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for k in range(6):
		var d := (float(k) / 6.0) * _loop_len
		var p := _loop_curve.sample_baked(d)
		var p_next := _loop_curve.sample_baked(fposmod(d + 0.25, _loop_len))
		var fwd := (p_next - p).normalized()
		var yaw := atan2(-fwd.x, -fwd.z)
		var dot := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.26, 0.03, 0.52)
		bm.material = arrow_mat
		dot.mesh = bm
		dot.position = Vector3(p.x, 0.135, p.z)
		dot.rotation.y = yaw
		_world_root.add_child(dot)


func _build_track_mesh(curve: Curve3D, closed: bool, track_width: float, is_center_loop: bool) -> void:
	var total_len := curve.get_baked_length()
	var steps := int(total_len / 0.18)
	var floor_mat := _make_mat(Color(0.90, 0.92, 0.95), 0.78)
	var wall_mat := _make_mat(Color(0.99, 0.99, 1.0), 0.55)
	var half_w := track_width * 0.5

	for i in range(steps + (0 if closed else 1)):
		var d := (float(i) / float(steps)) * total_len
		var p := curve.sample_baked(d)
		var d_next := fposmod(d + 0.16, total_len) if closed else minf(d + 0.16, total_len)
		var d_prev := fposmod(d - 0.16, total_len) if closed else maxf(d - 0.16, 0.0)
		var fwd := (curve.sample_baked(d_next) - curve.sample_baked(d_prev)).normalized()
		var right := Vector3(-fwd.z, 0.0, fwd.x)
		var yaw := atan2(-fwd.x, -fwd.z)

		# Smooth track bed segment
		var bed := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(track_width, 0.14, 0.28)
		bmesh.material = floor_mat
		bed.mesh = bmesh
		bed.position = Vector3(p.x, 0.06, p.z)
		bed.rotation.y = yaw
		_world_root.add_child(bed)

		# Skip outer curb at the two side merge junctions AND at the bottom-center (6:00) boarding exit gate!
		var skip_outer_wall := false
		if is_center_loop:
			var dist_l := _circular_dist(d, _left_merge_dist, total_len)
			var dist_r := _circular_dist(d, _right_merge_dist, total_len)
			var dist_exit := _circular_dist(d, 0.0, total_len)
			if dist_l < 0.95 or dist_r < 0.95 or dist_exit < 0.85:
				skip_outer_wall = true

		# Raised glossy white curbs on left & right edges of the track
		for side in [-1.0, 1.0]:
			# On the center loop (clockwise): right (+1) is INNER island, left (-1) is OUTER perimeter!
			if is_center_loop and side < 0.0 and skip_outer_wall:
				continue
			if (not closed) and i < 2:
				continue
			var wall := MeshInstance3D.new()
			var wmesh := BoxMesh.new()
			wmesh.size = Vector3(0.11, 0.30, 0.27)
			wmesh.material = wall_mat
			wall.mesh = wmesh
			wall.position = Vector3(p.x + right.x * (half_w + 0.04) * side, 0.16, p.z + right.z * (half_w + 0.04) * side)
			wall.rotation.y = yaw
			_world_root.add_child(wall)


func _circular_dist(a: float, b: float, total: float) -> float:
	var diff := absf(fposmod(a - b + total * 0.5, total) - total * 0.5)
	return diff


func _build_bay_slots() -> void:
	_bay_visuals.clear()
	_bays.resize(MAX_BAYS)
	_bays.fill(null)

	var total_w := float(MAX_BAYS - 1) * BAY_SPACING
	var start_x := -total_w * 0.5

	for i in range(MAX_BAYS):
		var bx := start_x + float(i) * BAY_SPACING
		# Subtle curved arc hugging the rounded bottom of the center carousel (like the screenshot!)
		var norm_x := bx / (total_w * 0.5)
		var bz := -2.68 - absf(norm_x) * absf(norm_x) * 0.42
		var bay_yaw := -norm_x * 0.16

		var bay_node := Node3D.new()
		bay_node.position = Vector3(bx, 0.0, bz)
		bay_node.rotation.y = bay_yaw
		_bays_root.add_child(bay_node)

		var pad_mat := _make_mat(Color(0.37, 0.42, 0.52), 0.72)
		var pad := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(1.22, 0.10, 2.22)
		pm.material = pad_mat
		pad.mesh = pm
		pad.position = Vector3(0.0, 0.01, 0.0)
		bay_node.add_child(pad)

		# Crisp border trim around each bay
		var line_mat := _make_mat(Color(0.95, 0.96, 0.98), 0.45)
		for side in [-1.0, 1.0]:
			var line := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.06, 0.025, 2.10)
			lm.material = line_mat
			line.mesh = lm
			line.position = Vector3(side * 0.59, 0.07, 0.0)
			bay_node.add_child(line)

		# Clickable collider on locked bay so tapping a locked bay unlocks it immediately
		var click_body := StaticBody3D.new()
		click_body.set_meta("locked_bay_index", i)
		var shape_node := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.24, 0.40, 2.24)
		shape_node.shape = box
		shape_node.position = Vector3(0.0, 0.2, 0.0)
		click_body.add_child(shape_node)
		bay_node.add_child(click_body)

		# Bright green "+" badge matching the screenshot on locked spots!
		var lock_lbl := Label3D.new()
		lock_lbl.text = "+"
		lock_lbl.font_size = 86
		lock_lbl.outline_size = 16
		lock_lbl.modulate = Color(0.28, 0.92, 0.36, 1.0)
		lock_lbl.outline_modulate = Color(0.08, 0.14, 0.10, 0.98)
		lock_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lock_lbl.no_depth_test = true
		lock_lbl.position = Vector3(0.0, 0.52, 0.0)
		bay_node.add_child(lock_lbl)

		_bay_visuals.append({
			"node": bay_node,
			"pad_mat": pad_mat,
			"line_mat": line_mat,
			"lock_lbl": lock_lbl,
			"click_body": click_body,
			"world_pos": Vector3(bx, 0.06, bz),
			"yaw": bay_yaw,
		})

	_refresh_bay_visuals()


func _refresh_bay_visuals() -> void:
	# Count empty unlocked bays so we can highlight the last open bay with a red warning outline!
	var empty_unlocked := 0
	for i in range(_unlocked_bays):
		if _bays[i] == null:
			empty_unlocked += 1

	for i in range(MAX_BAYS):
		var v: Dictionary = _bay_visuals[i]
		var unlocked: bool = i < _unlocked_bays
		var pad_mat: StandardMaterial3D = v["pad_mat"]
		var line_mat: StandardMaterial3D = v["line_mat"]
		var lock_lbl: Label3D = v["lock_lbl"]
		var click_body: StaticBody3D = v["click_body"]

		if unlocked:
			var is_last_open := (empty_unlocked == 1 and _bays[i] == null)
			pad_mat.albedo_color = Color(0.72, 0.16, 0.20) if is_last_open else Color(0.20, 0.46, 0.74)
			line_mat.albedo_color = Color(1.0, 0.82, 0.16) if is_last_open else Color(0.96, 0.98, 1.0)
			lock_lbl.visible = false
			click_body.collision_layer = 0
		else:
			pad_mat.albedo_color = Color(0.16, 0.20, 0.26)
			line_mat.albedo_color = Color(0.38, 0.44, 0.52)
			lock_lbl.visible = true
			click_body.collision_layer = 1

	_update_hud()



func _setup_hud() -> void:
	_hud_layer = CanvasLayer.new()
	add_child(_hud_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _font != null:
		var theme := Theme.new()
		theme.default_font = _font
		root.theme = theme
	_hud_layer.add_child(root)

	# --- TOP BAR (two rows so phone type stays large) ---
	_top_bar = PanelContainer.new()
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	root.add_child(_top_bar)

	var top_v := VBoxContainer.new()
	top_v.add_theme_constant_override("separation", 8)
	_top_bar.add_child(top_v)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 10)
	top_h.alignment = BoxContainer.ALIGNMENT_CENTER
	top_v.add_child(top_h)

	_btn_prev = _make_button("<", Color(0.16, 0.28, 0.48), 48)
	_btn_prev.pressed.connect(func(): _load_level(maxi(1, _current_level - 1)))
	top_h.add_child(_btn_prev)

	_lbl_level = Label.new()
	_lbl_level.text = "Level 1"
	_lbl_level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_level.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_level.add_theme_color_override("font_color", Color.WHITE)
	top_h.add_child(_lbl_level)

	_btn_next = _make_button(">", Color(0.16, 0.28, 0.48), 48)
	_btn_next.pressed.connect(func(): _load_level(_current_level + 1))
	top_h.add_child(_btn_next)

	var spacer1 := Control.new()
	spacer1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(spacer1)

	_lbl_riders = Label.new()
	_lbl_riders.text = "Riders left: 0"
	_lbl_riders.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_riders.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_riders.add_theme_color_override("font_color", Color(1.0, 0.86, 0.22))
	top_h.add_child(_lbl_riders)

	var top_h2 := HBoxContainer.new()
	top_h2.add_theme_constant_override("separation", 10)
	top_h2.alignment = BoxContainer.ALIGNMENT_CENTER
	top_v.add_child(top_h2)

	_btn_mute = _make_button("Sound On", Color(0.16, 0.32, 0.56), 160)
	_btn_mute.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mute.pressed.connect(_on_toggle_mute)
	top_h2.add_child(_btn_mute)

	_btn_restart = _make_button("Restart", Color(0.84, 0.20, 0.22), 160)
	_btn_restart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_restart.pressed.connect(func(): _load_level(_current_level))
	top_h2.add_child(_btn_restart)

	# --- TOAST ---
	_toast_label = Label.new()
	_toast_label.anchor_left = 0.06
	_toast_label.anchor_right = 0.94
	_toast_label.anchor_top = 0.0
	_toast_label.anchor_bottom = 0.0
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.98, 0.92))
	_toast_label.add_theme_color_override("font_outline_color", Color(0.06, 0.08, 0.12))
	_toast_label.add_theme_constant_override("outline_size", 8)
	_toast_label.visible = false
	root.add_child(_toast_label)

	# --- BOTTOM BAR ---
	_bot_bar = PanelContainer.new()
	_bot_bar.anchor_left = 0.0
	_bot_bar.anchor_right = 1.0
	_bot_bar.anchor_top = 1.0
	_bot_bar.anchor_bottom = 1.0
	root.add_child(_bot_bar)

	var bot_h := HBoxContainer.new()
	bot_h.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_h.add_theme_constant_override("separation", 10)
	_bot_bar.add_child(bot_h)

	_lbl_spots_title = Label.new()
	_lbl_spots_title.text = "Spots"
	_lbl_spots_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_spots_title.add_theme_color_override("font_color", Color(0.92, 0.95, 0.98))
	bot_h.add_child(_lbl_spots_title)

	_btn_spot_minus = _make_button("−", Color(0.80, 0.24, 0.22), 48)
	_btn_spot_minus.pressed.connect(_on_spot_minus)
	bot_h.add_child(_btn_spot_minus)

	_lbl_spots = Label.new()
	_lbl_spots.text = "4 / 7"
	_lbl_spots.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_spots.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_spots.add_theme_color_override("font_color", Color(1.0, 0.88, 0.28))
	bot_h.add_child(_lbl_spots)

	_btn_spot_plus = _make_button("+", Color(0.08, 0.64, 0.32), 48)
	_btn_spot_plus.pressed.connect(_on_spot_plus)
	bot_h.add_child(_btn_spot_plus)

	_btn_shuffle = _make_button("Shuffle", Color(0.48, 0.20, 0.82), 160)
	_btn_shuffle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_shuffle.pressed.connect(_on_shuffle_pressed)
	bot_h.add_child(_btn_shuffle)

	# --- TRAFFIC JAM ---
	_jam_panel = PanelContainer.new()
	_jam_panel.anchor_left = 0.0
	_jam_panel.anchor_right = 1.0
	_jam_panel.anchor_top = 1.0
	_jam_panel.anchor_bottom = 1.0
	_jam_panel.visible = false
	root.add_child(_jam_panel)

	var jam_h := HBoxContainer.new()
	jam_h.alignment = BoxContainer.ALIGNMENT_CENTER
	jam_h.add_theme_constant_override("separation", 10)
	_jam_panel.add_child(jam_h)

	_jam_label = Label.new()
	_jam_label.text = "Traffic jam"
	_jam_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_jam_label.add_theme_color_override("font_color", Color.WHITE)
	jam_h.add_child(_jam_label)

	_jam_add_btn = _make_button("+ Spot", Color(0.08, 0.64, 0.32), 120)
	_jam_add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_jam_add_btn.pressed.connect(_on_spot_plus)
	jam_h.add_child(_jam_add_btn)

	_btn_jam_retry = _make_button("Retry", Color(0.16, 0.28, 0.48), 120)
	_btn_jam_retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_jam_retry.pressed.connect(func(): _load_level(_current_level))
	jam_h.add_child(_btn_jam_retry)

	# --- LEVEL CLEARED ---
	_win_panel = PanelContainer.new()
	_win_panel.anchor_left = 0.5
	_win_panel.anchor_right = 0.5
	_win_panel.anchor_top = 0.5
	_win_panel.anchor_bottom = 0.5
	_win_panel.visible = false
	root.add_child(_win_panel)

	var win_v := VBoxContainer.new()
	win_v.alignment = BoxContainer.ALIGNMENT_CENTER
	win_v.add_theme_constant_override("separation", 14)
	_win_panel.add_child(win_v)

	_win_title = Label.new()
	_win_title.text = "Level cleared"
	_win_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.16))
	win_v.add_child(_win_title)

	_win_subtitle = Label.new()
	_win_subtitle.text = "All riders aboard"
	_win_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_win_subtitle.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	win_v.add_child(_win_subtitle)

	var win_btn_row := HBoxContainer.new()
	win_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	win_btn_row.add_theme_constant_override("separation", 12)
	win_v.add_child(win_btn_row)

	_btn_replay = _make_button("Replay", Color(0.16, 0.28, 0.48), 140)
	_btn_replay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_replay.pressed.connect(func(): _load_level(_current_level))
	win_btn_row.add_child(_btn_replay)

	_btn_next_lvl = _make_button("Next", Color(0.08, 0.64, 0.32), 160)
	_btn_next_lvl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_next_lvl.pressed.connect(func(): _load_level(_current_level + 1))
	win_btn_row.add_child(_btn_next_lvl)

	# --- TITLE / MENU ---
	_title_root = Control.new()
	_title_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_title_root)

	_title_card = PanelContainer.new()
	_title_card.anchor_left = 0.0
	_title_card.anchor_right = 1.0
	_title_card.anchor_top = 0.0
	_title_card.anchor_bottom = 0.0
	_title_root.add_child(_title_card)

	var title_v := VBoxContainer.new()
	title_v.alignment = BoxContainer.ALIGNMENT_CENTER
	title_v.add_theme_constant_override("separation", 4)
	_title_card.add_child(title_v)

	_title_main = Label.new()
	_title_main.text = "Bus Traffic"
	_title_main.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_main.add_theme_color_override("font_color", Color.WHITE)
	title_v.add_child(_title_main)

	_title_sub = Label.new()
	_title_sub.text = "Fever"
	_title_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_sub.add_theme_color_override("font_color", Color(1.0, 0.82, 0.12))
	title_v.add_child(_title_sub)

	_title_tagline = Label.new()
	_title_tagline.text = "Send the buses. Clear the queue."
	_title_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_tagline.add_theme_color_override("font_color", Color(0.82, 0.90, 0.98))
	title_v.add_child(_title_tagline)

	_btn_play = _make_button("Play", Color(0.08, 0.66, 0.32), 220)
	_btn_play.anchor_left = 0.0
	_btn_play.anchor_right = 1.0
	_btn_play.anchor_top = 1.0
	_btn_play.anchor_bottom = 1.0
	_btn_play.pressed.connect(_on_play_pressed)
	_title_root.add_child(_btn_play)

	_apply_responsive_layout()


func _on_play_pressed() -> void:
	_title_open = false
	if _title_root != null:
		_title_root.visible = false
	if _sfx != null:
		_sfx.play_click(true)
	_apply_responsive_layout()


func _make_panel_style(bg: Color, radius: int, margin: int = 14) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin * 0.65
	sb.content_margin_bottom = margin * 0.65
	var border := maxi(2, int(float(radius) * 0.12))
	sb.border_width_left = border
	sb.border_width_right = border
	sb.border_width_top = border
	sb.border_width_bottom = border
	sb.border_color = Color(1.0, 1.0, 1.0, 0.22)
	sb.shadow_size = 0
	return sb


func _make_button(label: String, bg: Color, min_w: int) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(min_w, 48)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = false
	_style_button(b, bg, 18, min_w, 48, 12)
	return b


func _style_button(b: Button, bg: Color, font_px: int, min_w: int, min_h: int, radius: int) -> void:
	if b == null:
		return
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.add_theme_font_size_override("font_size", font_px)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 0.92))
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.45))
	var pad := maxi(8, int(font_px * 0.35))
	b.add_theme_stylebox_override("normal", _make_panel_style(bg, radius, pad))
	b.add_theme_stylebox_override("hover", _make_panel_style(bg.lightened(0.12), radius, pad))
	b.add_theme_stylebox_override("pressed", _make_panel_style(bg.darkened(0.12), radius, pad))
	b.add_theme_stylebox_override("disabled", _make_panel_style(bg.darkened(0.38), radius, pad))


func _style_label(lbl: Label, font_px: int, min_w: int = 0) -> void:
	if lbl == null:
		return
	lbl.add_theme_font_size_override("font_size", font_px)
	if min_w > 0:
		lbl.custom_minimum_size = Vector2(min_w, font_px + 8)

func _slot_idx(col: int, lane: int) -> int:
	return col * LOOP_LANES + lane


func _slot_loop_dist(col: int) -> float:
	var col_spacing := _loop_len / float(LOOP_COLS)
	return fposmod(float(col) * col_spacing + _loop_phase, _loop_len)


func _load_level(level_num: int) -> void:
	_current_level = level_num
	_level_won = false
	_jam_banner_shown = false
	_hovered_bus = null
	_boarding_riders_count = 0
	_board_chain_count = 0
	_loop_phase = 0.0
	_win_panel.visible = false
	_jam_panel.visible = false

	for child in _level_root.get_children():
		child.queue_free()
	for child in _buses_root.get_children():
		child.queue_free()
	for child in _riders_root.get_children():
		child.queue_free()

	_buses.clear()
	_bays.fill(null)

	_loop_slots.resize(LOOP_COLS * LOOP_LANES)
	_loop_slots.fill(null)
	_feeder_lanes = [[[], [], [], []], [[], [], [], []]]
	_pending_feeder_colors = [[], []]

	var data: Dictionary = LevelGenerator.generate_level(level_num)
	_grid_w = data["grid_w"]
	_grid_h = data["grid_h"]

	var lot_w := float(_grid_w) * CELL_SIZE
	var lot_h := float(_grid_h) * CELL_SIZE
	var lot_top_z := 0.55
	_grid_origin = Vector3(-lot_w * 0.5 + CELL_SIZE * 0.5, 0.0, lot_top_z + CELL_SIZE * 0.5)

	# Frame camera & HUD responsively for both desktop landscape and iPhone portrait!
	_apply_responsive_layout()

	var lot_center_z := lot_top_z + lot_h * 0.5
	# Driving lane around the lot, then a concrete slab with alternating stalls.
	_add_box(_level_root, Vector3(lot_w + 2.6, 0.08, lot_h + 2.6), Vector3(0.0, -0.08, lot_center_z), Color(0.28, 0.34, 0.42), 0.9)
	_add_box(_level_root, Vector3(lot_w + 0.28, 0.10, lot_h + 0.28), Vector3(0.0, -0.04, lot_center_z), Color(0.58, 0.64, 0.72), 0.86)

	for gy in range(_grid_h):
		for gx in range(_grid_w):
			var c_pos := _grid_to_world(Vector2i(gx, gy))
			var shade := Color(0.74, 0.80, 0.86) if (gx + gy) % 2 == 0 else Color(0.82, 0.86, 0.91)
			_add_box(_level_root, Vector3(CELL_SIZE - 0.08, 0.025, CELL_SIZE - 0.08), Vector3(c_pos.x, 0.02, c_pos.z), shade, 0.84)

	_grid_occupancy.clear()
	for _y in range(_grid_h):
		var row: Array = []
		row.resize(_grid_w)
		row.fill(null)
		_grid_occupancy.append(row)

	for v_spec in data["vehicles"]:
		var bus := Node3D.new()
		bus.set_script(BusUnitScript)
		var center_world := _cells_center_world(v_spec["cells"])
		var yaw := _dir_to_yaw(v_spec["dir_idx"])
		_buses_root.add_child(bus)
		bus.setup(v_spec, center_world, yaw)
		bus.arrived_in_bay.connect(_on_bus_arrived_in_bay)
		bus.departed.connect(_on_bus_departed)
		_buses.append(bus)
		for cell in v_spec["cells"]:
			_grid_occupancy[cell.y][cell.x] = bus

	# Populate the Rotating Center Carousel first (in bold readable color bands!),
	# then split the remaining upcoming color bands between the Left & Right Feeder Tracks!
	var q: Array[int] = data["rider_queue"]
	_total_riders_in_level = q.size()
	_boarded_riders_total = 0
	_populate_carousel_and_feeders(q)

	_refresh_bay_visuals()
	_update_hud()


func _populate_carousel_and_feeders(all_colors: Array[int]) -> void:
	# Fill the 4-wide rotating center carousel first with the earliest riders in extraction order,
	# then put the NEXT wave onto the Left Feeder (which drains first as clockwise gaps hit ~9:00!),
	# and the FINAL wave onto the Right Feeder (visible on deck, pouring in once Left empties!).
	var cursor := 0

	for col in range(LOOP_COLS):
		var d := _slot_loop_dist(col)
		for lane in range(LOOP_LANES):
			if cursor >= all_colors.size():
				break
			var c_idx := all_colors[cursor]
			cursor += 1
			var rider := Node3D.new()
			rider.set_script(RiderUnitScript)
			_riders_root.add_child(rider)
			rider.setup_on_loop(c_idx, _scene_passenger, col, lane, _loop_curve, LANE_SPACING, d)
			rider.finished_boarding.connect(_on_rider_finished_boarding)
			_loop_slots[_slot_idx(col, lane)] = rider

	var remaining := all_colors.size() - cursor
	var left_quota := int(ceil(float(remaining) * 0.5))
	# Align split to a 4-wide row boundary so color blocks stay crisp!
	left_quota = mini(remaining, ((left_quota + 3) / 4) * 4)

	for i in range(left_quota):
		_pending_feeder_colors[0].append(all_colors[cursor + i])
	for i in range(left_quota, remaining):
		_pending_feeder_colors[1].append(all_colors[cursor + i])

	_refill_feeder_visuals(0, true)
	_refill_feeder_visuals(1, true)


func _refill_feeder_visuals(side: int, initial_layout: bool) -> void:
	var curve: Curve3D = _left_feeder_curve if side == 0 else _right_feeder_curve
	var curve_len := curve.get_baked_length()
	var lanes: Array = _feeder_lanes[side]
	var pending: Array = _pending_feeder_colors[side]

	while pending.size() > 0:
		# Pick the shortest of the 4 lanes so 4-wide rows fill cleanly side-by-side
		var best_lane := 0
		var min_len: int = lanes[0].size()
		for ln in range(1, LOOP_LANES):
			if lanes[ln].size() < min_len:
				min_len = lanes[ln].size()
				best_lane = ln
		if min_len >= MAX_FEEDER_ROWS_PER_SIDE:
			break
		var c_idx: int = pending.pop_front()
		var row_idx: int = lanes[best_lane].size()
		var target_d := float(row_idx) * FEEDER_ROW_SPACING
		var start_d := target_d if initial_layout else maxf(curve_len + 0.45, target_d)

		var rider := Node3D.new()
		rider.set_script(RiderUnitScript)
		_riders_root.add_child(rider)
		rider.setup_on_feeder(c_idx, _scene_passenger, side, best_lane, curve, start_d, target_d, LANE_SPACING)
		rider.finished_boarding.connect(_on_rider_finished_boarding)
		lanes[best_lane].append(rider)


func _reassign_feeder_targets(side: int) -> void:
	var lanes: Array = _feeder_lanes[side]
	for lane in range(LOOP_LANES):
		for row_idx in range(lanes[lane].size()):
			var r = lanes[lane][row_idx]
			r.feeder_target_dist = float(row_idx) * FEEDER_ROW_SPACING


func _grid_to_world(cell: Vector2i) -> Vector3:
	return Vector3(
		_grid_origin.x + float(cell.x) * CELL_SIZE,
		0.03,
		_grid_origin.z + float(cell.y) * CELL_SIZE
	)


func _cells_center_world(cells: Array) -> Vector3:
	var sum := Vector3.ZERO
	for c in cells:
		sum += _grid_to_world(c)
	return sum / float(cells.size())


func _dir_to_yaw(dir_idx: int) -> float:
	match dir_idx:
		0: return 0.0
		1: return -PI * 0.5
		2: return PI
		3: return PI * 0.5
	return 0.0


func _dir_to_vec3(dir_idx: int) -> Vector3:
	var d: Vector2i = LevelGenerator.DIRS[dir_idx]
	return Vector3(float(d.x), 0.0, float(d.y))


func _find_blocker_for_bus(bus) -> Node3D:
	var d: Vector2i = LevelGenerator.DIRS[bus.dir_idx]
	var cur: Vector2i = bus.head_cell + d
	while cur.x >= 0 and cur.x < _grid_w and cur.y >= 0 and cur.y < _grid_h:
		var occ = _grid_occupancy[cur.y][cur.x]
		if occ != null and occ != bus:
			return occ
		cur += d
	return null


func _compute_waypoints_to_bay(bus, bay_idx: int) -> Array[Vector3]:
	var wps: Array[Vector3] = []
	var lot_w := float(_grid_w) * CELL_SIZE
	var lot_h := float(_grid_h) * CELL_SIZE
	var lot_top_z := 0.55
	var left_road_x := -lot_w * 0.5 - 0.95
	var right_road_x := lot_w * 0.5 + 0.95
	var bottom_road_z := lot_top_z + lot_h + 0.95
	var bay_pos: Vector3 = _bay_visuals[bay_idx]["world_pos"]

	match bus.dir_idx:
		0:
			wps.append(Vector3(bus.position.x, 0.06, STATION_ROAD_Z))
			wps.append(Vector3(bay_pos.x, 0.06, STATION_ROAD_Z))
		1:
			wps.append(Vector3(right_road_x, 0.06, bus.position.z))
			wps.append(Vector3(right_road_x, 0.06, STATION_ROAD_Z))
			wps.append(Vector3(bay_pos.x, 0.06, STATION_ROAD_Z))
		3:
			wps.append(Vector3(left_road_x, 0.06, bus.position.z))
			wps.append(Vector3(left_road_x, 0.06, STATION_ROAD_Z))
			wps.append(Vector3(bay_pos.x, 0.06, STATION_ROAD_Z))
		2:
			var side_x := left_road_x if bus.position.x <= 0.0 else right_road_x
			wps.append(Vector3(bus.position.x, 0.06, bottom_road_z))
			wps.append(Vector3(side_x, 0.06, bottom_road_z))
			wps.append(Vector3(side_x, 0.06, STATION_ROAD_Z))
			wps.append(Vector3(bay_pos.x, 0.06, STATION_ROAD_Z))

	wps.append(bay_pos)
	return wps



func _ui_scale(vp: Vector2) -> float:
	var short_side := minf(vp.x, vp.y)
	var ratio := maxf(vp.x, vp.y) / maxf(short_side, 1.0)
	# Phone-shaped windows (about 19.5:9) map the short side to 390 CSS px,
	# so a 48px control lands on at least a 44pt touch target.
	if ratio >= 1.95:
		return short_side / 390.0
	return clampf(short_side / 780.0, 1.0, 1.45)


func _apply_responsive_layout() -> void:
	if _camera == null:
		return
	var vp_size := get_viewport().get_visible_rect().size
	_frame_camera(vp_size)
	if _top_bar == null:
		return
	var s := _ui_scale(vp_size)
	var margin := int(round(12.0 * s))
	var safe_top := int(round(54.0 * s)) if vp_size.y > vp_size.x else int(round(14.0 * s))
	var safe_bot := int(round(28.0 * s)) if vp_size.y > vp_size.x else int(round(12.0 * s))
	var btn_h := int(round(48.0 * s))
	var font_btn := int(round(18.0 * s))
	var font_title := int(round(22.0 * s))
	var font_body := int(round(18.0 * s))
	var radius := int(round(14.0 * s))
	var gap := int(round(8.0 * s))
	var top_inner := btn_h * 2 + gap + int(round(18.0 * s))

	_top_bar.offset_left = margin
	_top_bar.offset_right = -margin
	_top_bar.offset_top = safe_top
	_top_bar.offset_bottom = safe_top + top_inner
	_top_bar.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.12, 0.20, 0.96), radius, int(10.0 * s)))
	_top_bar.visible = not _title_open

	_style_button(_btn_prev, Color(0.16, 0.28, 0.48), font_btn, btn_h, btn_h, int(radius * 0.8))
	_style_button(_btn_next, Color(0.16, 0.28, 0.48), font_btn, btn_h, btn_h, int(radius * 0.8))
	_style_label(_lbl_level, font_title, int(108.0 * s))
	_style_label(_lbl_riders, font_body, int(148.0 * s))
	var sound_bg := Color(0.42, 0.24, 0.24) if (_sfx != null and _sfx.muted) else Color(0.16, 0.32, 0.56)
	_btn_mute.text = "Sound Off" if (_sfx != null and _sfx.muted) else "Sound On"
	_style_button(_btn_mute, sound_bg, font_btn, int(140.0 * s), btn_h, int(radius * 0.8))
	_style_button(_btn_restart, Color(0.84, 0.20, 0.22), font_btn, int(120.0 * s), btn_h, int(radius * 0.8))

	if _toast_label != null:
		_toast_label.offset_top = safe_top + top_inner + int(8.0 * s)
		_toast_label.offset_bottom = _toast_label.offset_top + int(36.0 * s)
		_toast_label.add_theme_font_size_override("font_size", font_body)
		_toast_label.add_theme_constant_override("outline_size", int(5.0 * s))

	var bot_h := btn_h + int(20.0 * s)
	_bot_bar.offset_left = margin
	_bot_bar.offset_right = -margin
	_bot_bar.offset_bottom = -safe_bot
	_bot_bar.offset_top = -safe_bot - bot_h
	_bot_bar.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.12, 0.20, 0.96), radius, int(10.0 * s)))
	_bot_bar.visible = not _title_open
	_style_label(_lbl_spots_title, font_body, int(64.0 * s))
	_lbl_spots_title.text = "Spots"
	_style_button(_btn_spot_minus, Color(0.80, 0.24, 0.22), int(26.0 * s), btn_h, btn_h, int(radius * 0.8))
	_style_label(_lbl_spots, font_title, int(72.0 * s))
	_style_button(_btn_spot_plus, Color(0.08, 0.64, 0.32), int(26.0 * s), btn_h, btn_h, int(radius * 0.8))
	_btn_shuffle.text = "Shuffle"
	_style_button(_btn_shuffle, Color(0.48, 0.20, 0.82), font_btn, int(120.0 * s), btn_h, int(radius * 0.8))

	if _jam_panel != null:
		var jam_h := btn_h + int(18.0 * s)
		_jam_panel.offset_left = margin
		_jam_panel.offset_right = -margin
		_jam_panel.offset_bottom = _bot_bar.offset_top - int(8.0 * s)
		_jam_panel.offset_top = _jam_panel.offset_bottom - jam_h
		_jam_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.62, 0.12, 0.16, 0.98), radius, int(10.0 * s)))
		_style_label(_jam_label, font_body, int(120.0 * s))
		_style_button(_jam_add_btn, Color(0.08, 0.64, 0.32), font_btn, int(100.0 * s), btn_h, int(radius * 0.75))
		_style_button(_btn_jam_retry, Color(0.16, 0.28, 0.48), font_btn, int(90.0 * s), btn_h, int(radius * 0.75))

	if _win_panel != null:
		var win_w := int(minf(vp_size.x - margin * 2.0, 340.0 * s))
		var win_h := int(210.0 * s)
		_win_panel.offset_left = -win_w * 0.5
		_win_panel.offset_right = win_w * 0.5
		_win_panel.offset_top = -win_h * 0.5
		_win_panel.offset_bottom = win_h * 0.5
		_win_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.07, 0.11, 0.20, 1.0), int(radius * 1.2), int(16.0 * s)))
		_style_label(_win_title, int(28.0 * s))
		_style_label(_win_subtitle, font_body)
		_win_subtitle.custom_minimum_size = Vector2(win_w - int(40.0 * s), 0)
		_style_button(_btn_replay, Color(0.16, 0.28, 0.48), font_btn, int(120.0 * s), btn_h, int(radius * 0.8))
		_style_button(_btn_next_lvl, Color(0.08, 0.64, 0.32), font_btn, int(120.0 * s), btn_h, int(radius * 0.8))

	if _title_root != null:
		_title_root.visible = _title_open
		var card_h := int(168.0 * s)
		_title_card.offset_left = margin
		_title_card.offset_right = -margin
		_title_card.offset_top = safe_top
		_title_card.offset_bottom = safe_top + card_h
		_title_card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.07, 0.12, 0.22, 1.0), int(radius * 1.3), int(16.0 * s)))
		_style_label(_title_main, int(36.0 * s))
		_style_label(_title_sub, int(40.0 * s))
		_style_label(_title_tagline, int(16.0 * s))
		_btn_play.offset_left = margin
		_btn_play.offset_right = -margin
		_btn_play.offset_bottom = -safe_bot
		_btn_play.offset_top = -safe_bot - int(58.0 * s)
		_style_button(_btn_play, Color(0.08, 0.66, 0.32), int(26.0 * s), int(200.0 * s), int(58.0 * s), int(radius))


func _frame_camera(vp_size: Vector2) -> void:
	var lot_w := float(_grid_w) * CELL_SIZE
	var lot_h := float(_grid_h) * CELL_SIZE
	var lot_top_z := 0.55
	var lot_bottom_z := lot_top_z + lot_h
	var bay_z := -2.7
	# Bias toward the lot so the feeder queue slips off the top of the phone.
	# Look toward the bays so the lot sits in the lower half of a tall phone
	# and the empty apron drops off the bottom. The queue may leave the top.
	var focus_z := lerpf(bay_z, lot_bottom_z, 0.36)
	var span := maxf(lot_w + 1.5, float(MAX_BAYS - 1) * BAY_SPACING + 2.05)
	var is_portrait := vp_size.y > vp_size.x

	if is_portrait:
		_camera.keep_aspect = Camera3D.KEEP_WIDTH
		_camera.fov = 30.0
		var half := deg_to_rad(_camera.fov * 0.5)
		var dist := (span / 0.90) / (2.0 * tan(half))
		var elev := deg_to_rad(68.0)
		_camera.position = Vector3(0.0, dist * sin(elev), focus_z + dist * cos(elev))
		_camera.look_at(Vector3(0.0, 0.0, focus_z), Vector3.UP)
	else:
		_camera.keep_aspect = Camera3D.KEEP_HEIGHT
		_camera.fov = 30.0
		var half_l := deg_to_rad(_camera.fov * 0.5)
		var vspan := (lot_bottom_z - bay_z) + 2.4
		var dist_l := (vspan / 0.82) / (2.0 * tan(half_l))
		var elev_l := deg_to_rad(50.0)
		var focus_l := (bay_z + lot_bottom_z) * 0.48
		_camera.position = Vector3(0.0, dist_l * sin(elev_l), focus_l + dist_l * cos(elev_l))
		_camera.look_at(Vector3(0.0, 0.0, focus_l), Vector3.UP)

func _unhandled_input(event: InputEvent) -> void:
	if _title_open or _level_won:
		return
	if event is InputEventScreenTouch and event.pressed:
		_last_touch_ms = Time.get_ticks_msec()
		_handle_click(event.position)
	elif event is InputEventMouseMotion:
		_update_hover(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		# Ignore emulated mouse event immediately following a real touchscreen tap on iOS
		if Time.get_ticks_msec() - _last_touch_ms < 250:
			return
		_handle_click(event.position)


func _raycast_at_screen(screen_pos: Vector2) -> Dictionary:
	var from := _camera.project_ray_origin(screen_pos)
	var to := from + _camera.project_ray_normal(screen_pos) * 120.0
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return get_world_3d().direct_space_state.intersect_ray(query)


func _update_hover(screen_pos: Vector2) -> void:
	var hit := _raycast_at_screen(screen_pos)
	var new_bus: Node3D = null
	if not hit.is_empty():
		var col: Object = hit["collider"]
		if col != null and col.has_meta("bus_unit"):
			var candidate = col.get_meta("bus_unit")
			if is_instance_valid(candidate) and candidate.state == BusUnitScript.State.PARKED:
				new_bus = candidate

	if new_bus != _hovered_bus:
		if is_instance_valid(_hovered_bus):
			_hovered_bus.set_hovered(false)
		_hovered_bus = new_bus
		if is_instance_valid(_hovered_bus):
			_hovered_bus.set_hovered(true)


func _handle_click(screen_pos: Vector2) -> void:
	var hit := _raycast_at_screen(screen_pos)
	if hit.is_empty():
		return
	var col: Object = hit["collider"]
	if col == null:
		return

	if col.has_meta("locked_bay_index"):
		_on_spot_plus()
		return

	if not col.has_meta("bus_unit"):
		return
	var bus = col.get_meta("bus_unit")
	if not is_instance_valid(bus) or bus.state != BusUnitScript.State.PARKED:
		return

	_try_dispatch_bus(bus)


func _try_dispatch_bus(bus) -> void:
	var blocker := _find_blocker_for_bus(bus)
	if blocker != null:
		_sfx.play_blocked()
		bus.play_blocked_bump(_dir_to_vec3(bus.dir_idx))
		blocker.play_blocked_bump(_dir_to_vec3(bus.dir_idx) * 0.45)
		return

	var target_bay := -1
	for i in range(_unlocked_bays):
		if _bays[i] == null:
			target_bay = i
			break

	if target_bay == -1:
		_sfx.play_blocked()
		bus.play_blocked_bump(_dir_to_vec3(bus.dir_idx) * 0.5)
		if _unlocked_bays < MAX_BAYS:
			_show_toast("All bus spots full! Tap + below to unlock an extra spot.")
		else:
			_show_toast("All 7 bus spots are full!")
		return

	for cell in bus.cells:
		if _grid_occupancy[cell.y][cell.x] == bus:
			_grid_occupancy[cell.y][cell.x] = null

	_bays[target_bay] = bus
	_refresh_bay_visuals()
	_jam_panel.visible = false
	_jam_banner_shown = false
	_sfx.play_dispatch()

	var waypoints := _compute_waypoints_to_bay(bus, target_bay)
	var bay_yaw: float = _bay_visuals[target_bay]["yaw"]
	bus.dispatch_to_bay(target_bay, waypoints, bay_yaw)


func _on_bus_arrived_in_bay(_bus) -> void:
	_board_cooldown = 0.02
	_check_jam_state()


func _on_bus_departed(bus) -> void:
	_buses.erase(bus)
	_check_win_state()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_label.visible = false

	if _chain_reset_timer > 0.0:
		_chain_reset_timer -= delta
		if _chain_reset_timer <= 0.0:
			_board_chain_count = 0

	if _level_won:
		return

	# 1. Continuously rotate the center carousel!
	_loop_phase = fposmod(_loop_phase + LOOP_ROT_SPEED * delta, _loop_len)
	for col in range(LOOP_COLS):
		var d := _slot_loop_dist(col)
		for lane in range(LOOP_LANES):
			var rider = _loop_slots[_slot_idx(col, lane)]
			if rider != null and is_instance_valid(rider):
				rider.update_loop_pose(d, delta)

	# 2. Fill empty rotating carousel slots from the Left & Right Feeder Tracks as gaps pass the merge points!
	_fill_loop_gaps_from_feeders()

	# 3. Board matching riders from the bottom arc of the rotating carousel into waiting buses!
	_board_cooldown = maxf(0.0, _board_cooldown - delta)
	if _board_cooldown <= 0.0:
		_try_board_from_carousel()


func _fill_loop_gaps_from_feeders() -> void:
	var merge_window := 0.56
	for col in range(LOOP_COLS):
		var d := _slot_loop_dist(col)
		var near_left := _circular_dist(d, _left_merge_dist, _loop_len) < merge_window
		var near_right := _circular_dist(d, _right_merge_dist, _loop_len) < merge_window
		if not near_left and not near_right:
			continue

		for lane in range(LOOP_LANES):
			var s_idx := _slot_idx(col, lane)
			if _loop_slots[s_idx] != null:
				continue

			var side := 0 if near_left else 1
			var rider = _pop_ready_feeder_rider(side, lane)
			if rider != null:
				_loop_slots[s_idx] = rider
				rider.begin_transfer_to_loop(col, lane, _loop_curve, LANE_SPACING)
				_reassign_feeder_targets(side)
				_refill_feeder_visuals(side, false)
				_check_jam_state()


func _pop_ready_feeder_rider(side: int, preferred_lane: int):
	var lanes: Array = _feeder_lanes[side]
	# Prefer matching lane, then scan other lanes on the same side so rows drain completely
	for offset in range(LOOP_LANES):
		var ln := (preferred_lane + offset) % LOOP_LANES
		var arr: Array = lanes[ln]
		if arr.size() > 0:
			var front = arr[0]
			if is_instance_valid(front) and front.state == RiderUnitScript.State.FEEDER and front.feeder_dist < 0.72:
				arr.pop_front()
				return front
	return null


func _try_board_from_carousel() -> void:
	# Gather waiting buses with open seats, prioritizing partially filled buses so they depart quickly!
	var candidate_buses: Array = []
	for i in range(_unlocked_bays):
		var b = _bays[i]
		if b != null and is_instance_valid(b) and b.has_open_seat():
			candidate_buses.append(b)
	if candidate_buses.is_empty():
		return

	candidate_buses.sort_custom(func(a, b): return a.reserved_seats > b.reserved_seats)

	# Riders leave ONLY from the single bottom-center exit opening (~6:00, dist near 0.0)!
	# Gaps then travel clockwise straight to the Left Feeder (~9:00) first, and to the Right Feeder (~3:00) once Left empties!
	var exit_window := 1.05
	for bus in candidate_buses:
		var best_slot := -1
		var best_score := 9999.0
		for col in range(LOOP_COLS):
			var d := _slot_loop_dist(col)
			var dist_to_exit := _circular_dist(d, 0.0, _loop_len)
			if dist_to_exit > exit_window:
				continue
			for lane in range(LOOP_LANES):
				var s_idx := _slot_idx(col, lane)
				var r = _loop_slots[s_idx]
				if r == null or not is_instance_valid(r):
					continue
				if r.state != RiderUnitScript.State.LOOPING:
					continue
				if r.color_idx != bus.color_idx:
					continue
				# Prefer riders closest to the outer edge of the 6:00 gate (lane 0 is outer on clockwise bottom!)
				var score: float = dist_to_exit + float(lane) * 0.12
				if score < best_score:
					best_score = score
					best_slot = s_idx

		if best_slot != -1:
			var chosen_rider = _loop_slots[best_slot]
			_loop_slots[best_slot] = null
			bus.reserve_seat()
			_boarding_riders_count += 1
			chosen_rider.start_boarding(bus)

			_sfx.play_board(_board_chain_count)
			_board_chain_count = mini(_board_chain_count + 1, 9)
			_chain_reset_timer = 0.65
			_board_cooldown = 0.055
			return


func _on_rider_finished_boarding(_rider, bus) -> void:
	_boarding_riders_count = maxi(0, _boarding_riders_count - 1)
	_boarded_riders_total += 1
	_update_hud()

	if is_instance_valid(bus):
		var now_full: bool = bus.complete_board()
		if now_full:
			var bay_idx: int = bus.bay_index
			if bay_idx >= 0 and bay_idx < MAX_BAYS and _bays[bay_idx] == bus:
				_bays[bay_idx] = null
				_refresh_bay_visuals()
			_sfx.play_depart()
			var exit_wps: Array[Vector3] = [
				Vector3(bus.position.x, 0.06, STATION_ROAD_Z),
				Vector3(19.5, 0.06, STATION_ROAD_Z),
			]
			bus.start_departure(exit_wps)
			_jam_panel.visible = false
			_jam_banner_shown = false

	_check_win_state()
	_check_jam_state()


func _has_any_remaining_riders() -> bool:
	if _boarding_riders_count > 0:
		return true
	for r in _loop_slots:
		if r != null and is_instance_valid(r):
			return true
	for side in range(2):
		if not _pending_feeder_colors[side].is_empty():
			return true
		for ln in range(LOOP_LANES):
			if not _feeder_lanes[side][ln].is_empty():
				return true
	return false


func _get_carousel_colors() -> Dictionary:
	var colors := {}
	for r in _loop_slots:
		if r != null and is_instance_valid(r):
			colors[r.color_idx] = true
	return colors


func _check_win_state() -> void:
	if _level_won:
		return
	if not _has_any_remaining_riders():
		_level_won = true
		_jam_panel.visible = false
		_sfx.play_win()
		_win_subtitle.text = "Level %d cleared — %d riders delivered!" % [_current_level, _total_riders_in_level]
		_win_panel.visible = true


func _check_jam_state() -> void:
	if _level_won or _boarding_riders_count > 0:
		return
	for b in _buses:
		if is_instance_valid(b) and (b.state == BusUnitScript.State.DRIVING_TO_BAY or b.state == BusUnitScript.State.DEPARTING):
			return

	# Check if all unlocked bays are occupied
	var loop_colors := _get_carousel_colors()
	# If the carousel has any empty slot while feeders still have riders, a matching color might merge in shortly!
	var has_feeder_riders := false
	for side in range(2):
		if not _pending_feeder_colors[side].is_empty():
			has_feeder_riders = true
		for ln in range(LOOP_LANES):
			if not _feeder_lanes[side][ln].is_empty():
				has_feeder_riders = true
	var has_empty_loop_slot := false
	for r in _loop_slots:
		if r == null:
			has_empty_loop_slot = true
			break
	if has_empty_loop_slot and has_feeder_riders:
		return

	for i in range(_unlocked_bays):
		var b = _bays[i]
		if b == null:
			_jam_panel.visible = false
			_jam_banner_shown = false
			return
		if is_instance_valid(b) and loop_colors.has(b.color_idx) and b.has_open_seat():
			_jam_panel.visible = false
			_jam_banner_shown = false
			return

	_jam_add_btn.visible = _unlocked_bays < MAX_BAYS
	_jam_panel.visible = true
	if not _jam_banner_shown:
		_jam_banner_shown = true
		_sfx.play_jam()


func _on_spot_plus() -> void:
	if _unlocked_bays >= MAX_BAYS:
		_show_toast("Maximum 7 bus spots already unlocked!")
		return
	_unlocked_bays += 1
	_sfx.play_click(true)
	_refresh_bay_visuals()
	_jam_panel.visible = false
	_jam_banner_shown = false
	_show_toast("Unlocked Bus Spot #%d!" % _unlocked_bays)


func _on_spot_minus() -> void:
	if _unlocked_bays <= MIN_BAYS:
		_show_toast("Minimum %d bus spots required." % MIN_BAYS)
		return
	var last_idx := _unlocked_bays - 1
	if _bays[last_idx] != null:
		_sfx.play_blocked()
		_show_toast("Wait for Bus Spot #%d to clear before removing it." % _unlocked_bays)
		return
	_unlocked_bays -= 1
	_sfx.play_click(false)
	_refresh_bay_visuals()
	_check_jam_state()


func _on_shuffle_pressed() -> void:
	if _level_won:
		return

	var parked: Array = []
	for b in _buses:
		if is_instance_valid(b) and b.state == BusUnitScript.State.PARKED:
			parked.append(b)

	if parked.size() < 2:
		_show_toast("Not enough parked buses left to shuffle.")
		return

	# Group parked buses by exact seat capacity and permute colors (100% solvability preserved!)
	var groups := {}
	for b in parked:
		var cap: int = b.capacity
		if not groups.has(cap):
			groups[cap] = []
		groups[cap].append(b)

	for cap in groups.keys():
		var group: Array = groups[cap]
		if group.size() < 2:
			continue
		var colors: Array[int] = []
		for b in group:
			colors.append(b.color_idx)
		var has_distinct := false
		for c in colors:
			if c != colors[0]:
				has_distinct = true
				break
		if has_distinct:
			var orig := colors.duplicate()
			for _attempt in range(8):
				colors.shuffle()
				if colors != orig:
					break
		for i in range(group.size()):
			group[i].apply_color(colors[i])

	# Smart assist: ensure at least one unblocked parked bus matches a color on the rotating carousel!
	var carousel_colors := _get_carousel_colors()
	if not carousel_colors.is_empty():
		var unblocked: Array = []
		var matching_parked: Array = []
		var already_reachable := false
		for b in parked:
			var is_free := _find_blocker_for_bus(b) == null
			if is_free:
				unblocked.append(b)
				if carousel_colors.has(b.color_idx):
					already_reachable = true
			if carousel_colors.has(b.color_idx):
				matching_parked.append(b)

		if not already_reachable and not unblocked.is_empty() and not matching_parked.is_empty():
			var swapped := false
			for m in matching_parked:
				for u in unblocked:
					if m.capacity == u.capacity:
						var tmp: int = u.color_idx
						u.apply_color(m.color_idx)
						m.apply_color(tmp)
						swapped = true
						break
				if swapped:
					break

	_sfx.play_shuffle()
	for i in range(parked.size()):
		parked[i].play_shuffle_hop(float(i) * 0.022)
	_show_toast("Shuffled parked bus colors!")


func _on_toggle_mute() -> void:
	_sfx.muted = not _sfx.muted
	_btn_mute.text = "Sound Off" if _sfx.muted else "Sound On"
	if not _sfx.muted:
		_sfx.play_click(true)


func _show_toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = 2.6


func _update_hud() -> void:
	if _lbl_level == null:
		return
	var remaining := maxi(0, _total_riders_in_level - _boarded_riders_total)
	_lbl_level.text = "Level %d" % _current_level
	_lbl_riders.text = "Riders Left: %d" % remaining
	_lbl_spots.text = "%d / %d" % [_unlocked_bays, MAX_BAYS]
	_btn_spot_minus.disabled = _unlocked_bays <= MIN_BAYS
	_btn_spot_plus.disabled = _unlocked_bays >= MAX_BAYS


func _make_mat(col: Color, rough: float = 0.82, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.06
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, rough: float = 0.7) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _make_mat(col, rough)
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi
