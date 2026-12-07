extends Node3D

const Palette = preload("res://scripts/Palette.gd")

enum State {
	PARKED,
	DRIVING_TO_BAY,
	WAITING_IN_BAY,
	DEPARTING,
	DONE,
}

signal arrived_in_bay(bus)
signal departed(bus)

var bus_id: int = 0
var kind: String = "car"
var grid_length: int = 2
var capacity: int = 4
var boarded: int = 0
var reserved_seats: int = 0
var color_idx: int = 0
var dir_idx: int = 0
var head_cell: Vector2i = Vector2i.ZERO
var cells: Array[Vector2i] = []
var bay_index: int = -1
var state: int = State.PARKED

var _model_root: Node3D
var _body_materials: Array[StandardMaterial3D] = []
var _label: Label3D
var _collider_body: StaticBody3D
var _waypoints: Array[Vector3] = []
var _wp_idx: int = 0
var _drive_speed: float = 12.5
var _final_yaw: float = 0.0
var _hovered: bool = false
var _base_y: float = 0.0
var _bump_tween: Tween
var _bounce_tween: Tween


func setup(spec: Dictionary, model_scene: PackedScene, world_pos: Vector3, yaw: float) -> void:
	bus_id = spec["id"]
	kind = spec["kind"]
	grid_length = spec["length"]
	capacity = spec["capacity"]
	color_idx = spec["color_idx"]
	dir_idx = spec["dir_idx"]
	head_cell = spec["head"]
	cells = spec["cells"].duplicate()
	boarded = 0
	reserved_seats = 0
	state = State.PARKED

	position = world_pos
	_base_y = world_pos.y
	rotation.y = yaw

	# Instantiate Blender GLB
	_model_root = model_scene.instantiate()
	add_child(_model_root)
	_collect_and_clone_body_materials(_model_root)
	apply_color(color_idx)

	# Add pinpoint click collider matching vehicle dimensions
	_collider_body = StaticBody3D.new()
	_collider_body.set_meta("bus_unit", self)
	var shape_node := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var col_len := 2.05 if grid_length == 2 else 3.20
	box.size = Vector3(1.06, 1.35, col_len)
	shape_node.shape = box
	shape_node.position = Vector3(0.0, 0.68, 0.0)
	_collider_body.add_child(shape_node)
	add_child(_collider_body)

	# Floating seat badge
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 52
	_label.outline_size = 14
	_label.outline_modulate = Color(0.08, 0.10, 0.14, 0.95)
	_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_label.pixel_size = 0.0085
	_label.position = Vector3(0.0, 1.58, 0.0)
	add_child(_label)
	_update_label()


func _collect_and_clone_body_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var mesh := mi.mesh
		if mesh != null:
			for s in range(mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat != null and mat.resource_name.begins_with("BodyMat"):
					var dup := mat.duplicate() as StandardMaterial3D
					if dup != null:
						mi.set_surface_override_material(s, dup)
						_body_materials.append(dup)
	for child in node.get_children():
		_collect_and_clone_body_materials(child)


func apply_color(new_color_idx: int) -> void:
	color_idx = new_color_idx
	var col := Palette.get_color(color_idx)
	for mat in _body_materials:
		mat.albedo_color = col
		mat.emission_enabled = false


func set_hovered(active: bool) -> void:
	if state != State.PARKED:
		active = false
	if _hovered == active:
		return
	_hovered = active
	for mat in _body_materials:
		mat.emission_enabled = active
		mat.emission = Palette.get_color(color_idx)
		mat.emission_energy_multiplier = 0.25 if active else 0.0
	if _model_root != null:
		_model_root.position.y = 0.08 if active else 0.0


func _update_label() -> void:
	if _label == null:
		return
	if state == State.PARKED:
		_label.text = str(capacity)
		_label.modulate = Color(1.0, 1.0, 1.0, 0.94)
	elif state == State.DRIVING_TO_BAY or state == State.WAITING_IN_BAY:
		# Count DOWN remaining seats needed (matching the video!)
		var left := maxi(0, capacity - boarded)
		_label.text = str(left)
		_label.modulate = Color(1.0, 0.98, 0.78, 1.0)
	else:
		_label.visible = false


func play_blocked_bump(forward_dir: Vector3) -> void:
	if _bump_tween != null and _bump_tween.is_running():
		_bump_tween.kill()
	var start_pos := position
	var nudge := forward_dir.normalized() * 0.26
	_bump_tween = create_tween()
	_bump_tween.tween_property(self, "position", start_pos + nudge, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_bump_tween.tween_property(self, "position", start_pos - nudge * 0.22, 0.07).set_trans(Tween.TRANS_QUAD)
	_bump_tween.tween_property(self, "position", start_pos, 0.09).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func play_shuffle_hop(delay: float = 0.0) -> void:
	var tw := create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(_model_root, "position:y", 0.42, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_model_root, "scale", Vector3(1.10, 0.92, 1.10), 0.12)
	tw.tween_property(_model_root, "position:y", 0.0, 0.15).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_model_root, "scale", Vector3.ONE, 0.15)


func dispatch_to_bay(target_bay: int, waypoints: Array[Vector3], final_yaw: float) -> void:
	set_hovered(false)
	bay_index = target_bay
	state = State.DRIVING_TO_BAY
	_waypoints = waypoints
	_wp_idx = 0
	_final_yaw = final_yaw
	_drive_speed = 13.5
	if _collider_body != null:
		_collider_body.collision_layer = 0
	_update_label()


func has_open_seat() -> bool:
	return state == State.WAITING_IN_BAY and reserved_seats < capacity


func reserve_seat() -> void:
	reserved_seats += 1


func complete_board() -> bool:
	boarded += 1
	_update_label()
	# Happy squash-and-stretch bounce
	if _bounce_tween != null and _bounce_tween.is_running():
		_bounce_tween.kill()
	_bounce_tween = create_tween()
	_bounce_tween.tween_property(_model_root, "scale", Vector3(1.12, 0.86, 1.08), 0.06).set_trans(Tween.TRANS_QUAD)
	_bounce_tween.tween_property(_model_root, "scale", Vector3(0.96, 1.08, 0.98), 0.08).set_trans(Tween.TRANS_QUAD)
	_bounce_tween.tween_property(_model_root, "scale", Vector3.ONE, 0.09).set_trans(Tween.TRANS_QUAD)
	return boarded >= capacity


func start_departure(exit_waypoints: Array[Vector3]) -> void:
	state = State.DEPARTING
	_waypoints = exit_waypoints
	_wp_idx = 0
	_drive_speed = 15.5
	_update_label()
	_spawn_confetti_burst()


func _spawn_confetti_burst() -> void:
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.amount = 20
	particles.lifetime = 0.65
	particles.direction = Vector3(0, 1, 0)
	particles.spread = 65.0
	particles.initial_velocity_min = 2.8
	particles.initial_velocity_max = 5.2
	particles.gravity = Vector3(0, -9.8, 0)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.14, 0.14, 0.14)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Palette.get_color(color_idx)
	mat.emission_enabled = true
	mat.emission = Palette.get_color(color_idx)
	mat.emission_energy_multiplier = 0.6
	mesh.material = mat
	particles.mesh = mesh
	particles.position = Vector3(0, 1.15, 0)
	add_child(particles)
	particles.emitting = true


func _process(delta: float) -> void:
	if state != State.DRIVING_TO_BAY and state != State.DEPARTING:
		return
	if _wp_idx >= _waypoints.size():
		return

	var target := _waypoints[_wp_idx]
	var to_target := target - position
	to_target.y = 0.0
	var dist := to_target.length()
	var step := _drive_speed * delta

	if dist > 0.01:
		var dir := to_target / dist
		var desired_yaw := atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, desired_yaw, minf(delta * 16.0, 1.0))

	if step >= dist:
		position.x = target.x
		position.z = target.z
		_wp_idx += 1
		if _wp_idx >= _waypoints.size():
			if state == State.DRIVING_TO_BAY:
				state = State.WAITING_IN_BAY
				var tw := create_tween()
				tw.tween_property(self, "rotation:y", _final_yaw, 0.14).set_trans(Tween.TRANS_QUAD)
				_update_label()
				arrived_in_bay.emit(self)
			elif state == State.DEPARTING:
				state = State.DONE
				departed.emit(self)
				queue_free()
	else:
		position += to_target.normalized() * step
