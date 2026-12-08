extends Node3D

const Palette = preload("res://scripts/Palette.gd")

enum State {
	FEEDER,
	TRANSFERRING,
	LOOPING,
	BOARDING,
	BOARDED,
}

signal finished_boarding(rider, bus)

var color_idx: int = 0
var state: int = State.FEEDER

# Feeder tracking
var feeder_side: int = 0 # 0 = left, 1 = right
var feeder_lane: int = 0 # 0 = inner, 1 = outer
var feeder_curve: Curve3D
var feeder_len: float = 1.0
var feeder_dist: float = 0.0
var feeder_target_dist: float = 0.0

# Carousel loop tracking
var loop_col: int = -1
var loop_lane: int = 0
var loop_curve: Curve3D
var loop_len: float = 1.0
var loop_lane_offset: float = 0.27

# Smooth transfer into carousel slot
var _transfer_start: Vector3
var _transfer_t: float = 0.0
var _transfer_duration: float = 0.16

# Boarding arc into bus
var _jump_start: Vector3
var _jump_end: Vector3
var _jump_t: float = 0.0
var _jump_duration: float = 0.26
var _target_bus: Node3D

var _model_root: Node3D
var _bob_phase: float = 0.0
var _cached_loop_pos: Vector3 = Vector3.ZERO
var _cached_loop_yaw: float = 0.0


func setup_on_feeder(
	c_idx: int,
	model_scene: PackedScene,
	side: int,
	lane: int,
	curve: Curve3D,
	start_dist: float,
	target_dist: float,
	lane_offset: float
) -> void:
	color_idx = c_idx
	state = State.FEEDER
	feeder_side = side
	feeder_lane = lane
	feeder_curve = curve
	feeder_len = curve.get_baked_length()
	feeder_dist = start_dist
	feeder_target_dist = target_dist
	loop_lane_offset = lane_offset
	_bob_phase = randf() * TAU

	_instantiate_model(model_scene)
	_sync_feeder(0.0, false)


func setup_on_loop(
	c_idx: int,
	model_scene: PackedScene,
	col: int,
	lane: int,
	curve: Curve3D,
	lane_offset: float,
	initial_dist: float
) -> void:
	color_idx = c_idx
	state = State.LOOPING
	loop_col = col
	loop_lane = lane
	loop_curve = curve
	loop_len = curve.get_baked_length()
	loop_lane_offset = lane_offset
	_bob_phase = randf() * TAU

	_instantiate_model(model_scene)
	update_loop_pose(initial_dist, 0.0)


func _instantiate_model(model_scene: PackedScene) -> void:
	_model_root = model_scene.instantiate()
	_model_root.scale = Vector3.ONE * 0.72
	add_child(_model_root)
	_tint_shirt(_model_root)


func _tint_shirt(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var mesh := mi.mesh
		if mesh != null:
			for s in range(mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					if dup != null:
						dup.roughness = 0.82
						dup.metallic = 0.0
						dup.metallic_specular = 0.06
						if mat.resource_name.begins_with("ShirtMat"):
							dup.albedo_color = Palette.get_color(color_idx)
						mi.set_surface_override_material(s, dup)
	for child in node.get_children():
		_tint_shirt(child)


func begin_transfer_to_loop(col: int, lane: int, curve: Curve3D, lane_offset: float) -> void:
	state = State.TRANSFERRING
	loop_col = col
	loop_lane = lane
	loop_curve = curve
	loop_len = curve.get_baked_length()
	loop_lane_offset = lane_offset
	_transfer_start = position
	_transfer_t = 0.0
	visible = true
	scale = Vector3.ONE


func start_boarding(bus: Node3D) -> void:
	state = State.BOARDING
	_target_bus = bus
	_jump_start = global_position
	_jump_end = bus.global_position + Vector3(0.0, 0.72, 0.0)
	_jump_t = 0.0
	_jump_duration = clampf(_jump_start.distance_to(_jump_end) * 0.045, 0.19, 0.34)
	visible = true
	scale = Vector3.ONE


func _compute_curve_slot_pose(curve: Curve3D, total_len: float, dist: float, lane: int, closed: bool) -> Dictionary:
	var d := fposmod(dist, total_len) if closed else clampf(dist, 0.0, total_len)
	var pos := curve.sample_baked(d)
	var ahead_d := fposmod(d + 0.18, total_len) if closed else maxf(d - 0.18, 0.0)
	var behind_d := fposmod(d - 0.18, total_len) if closed else minf(d + 0.18, total_len)
	var p_ahead := curve.sample_baked(ahead_d)
	var p_behind := curve.sample_baked(behind_d)
	var fwd := p_ahead - p_behind
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0.0, 0.0, 1.0)
	else:
		fwd = fwd.normalized()

	# Right-hand perpendicular vector on XZ plane; supports 4 lanes (0..3) centered across track width
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var lateral := (float(lane) - 1.5) * loop_lane_offset
	var final_pos := pos + right * lateral
	var yaw := atan2(-fwd.x, -fwd.z)
	return {"pos": final_pos, "yaw": yaw}


func update_loop_pose(dist_on_loop: float, delta: float) -> void:
	if loop_curve == null:
		return
	var pose := _compute_curve_slot_pose(loop_curve, loop_len, dist_on_loop, loop_lane, true)
	_cached_loop_pos = pose["pos"]
	_cached_loop_yaw = pose["yaw"]

	if state == State.LOOPING:
		position = _cached_loop_pos
		if delta > 0.0:
			rotation.y = lerp_angle(rotation.y, _cached_loop_yaw, minf(delta * 16.0, 1.0))
		else:
			rotation.y = _cached_loop_yaw
		visible = true
		scale = Vector3.ONE
		if delta > 0.0 and _model_root != null:
			_bob_phase += delta * 9.5
			_model_root.position.y = absf(sin(_bob_phase)) * 0.075
			_model_root.rotation.z = sin(_bob_phase) * 0.06
	elif state == State.TRANSFERRING:
		_transfer_t += delta / _transfer_duration
		if _transfer_t >= 1.0:
			state = State.LOOPING
			position = _cached_loop_pos
			rotation.y = _cached_loop_yaw
			return
		var t := _transfer_t
		var p := _transfer_start.lerp(_cached_loop_pos, t)
		p.y += sin(t * PI) * 0.25
		position = p
		rotation.y = lerp_angle(rotation.y, _cached_loop_yaw, minf(delta * 18.0, 1.0))


func _process(delta: float) -> void:
	if state == State.FEEDER:
		var diff := feeder_dist - feeder_target_dist
		var moving := absf(diff) > 0.015
		if moving:
			var speed := 7.2 if diff > 1.2 else 5.6
			var step := minf(absf(diff), speed * delta)
			feeder_dist -= signf(diff) * step
		else:
			feeder_dist = feeder_target_dist
		_sync_feeder(delta, moving)
	elif state == State.BOARDING:
		_jump_t += delta / _jump_duration
		if _jump_t >= 1.0:
			state = State.BOARDED
			finished_boarding.emit(self, _target_bus)
			queue_free()
			return
		if is_instance_valid(_target_bus):
			_jump_end = _target_bus.global_position + Vector3(0.0, 0.72, 0.0)
		var t := _jump_t
		var pos := _jump_start.lerp(_jump_end, t)
		pos.y += sin(t * PI) * 1.15
		global_position = pos
		var look_dir := _jump_end - _jump_start
		look_dir.y = 0.0
		if look_dir.length_squared() > 0.001:
			rotation.y = atan2(-look_dir.x, -look_dir.z)
		var sc := lerpf(1.0, 0.32, maxf(0.0, (t - 0.65) / 0.35))
		scale = Vector3.ONE * sc


func _sync_feeder(delta: float, moving: bool) -> void:
	if feeder_curve == null:
		return
	var pose := _compute_curve_slot_pose(feeder_curve, feeder_len, feeder_dist, feeder_lane, false)
	position = pose["pos"]
	var target_yaw: float = pose["yaw"]
	if delta > 0.0:
		rotation.y = lerp_angle(rotation.y, target_yaw, minf(delta * 14.0, 1.0))
	else:
		rotation.y = target_yaw

	# Smoothly emerge into view at the top of the feeder track
	if feeder_dist > feeder_len - 0.6:
		var vis_t := clampf((feeder_len + 0.55 - feeder_dist) / 1.15, 0.0, 1.0)
		visible = vis_t > 0.02
		scale = Vector3.ONE * maxf(vis_t, 0.01)
	else:
		visible = true
		scale = Vector3.ONE

	if moving and _model_root != null:
		_bob_phase += delta * 14.0
		_model_root.position.y = absf(sin(_bob_phase)) * 0.11
		_model_root.rotation.z = sin(_bob_phase) * 0.09
	elif _model_root != null:
		_model_root.position.y = lerpf(_model_root.position.y, 0.0, minf(delta * 10.0, 1.0))
		_model_root.rotation.z = lerpf(_model_root.rotation.z, 0.0, minf(delta * 10.0, 1.0))
