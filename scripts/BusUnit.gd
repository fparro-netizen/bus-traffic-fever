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


func setup(spec: Dictionary, world_pos: Vector3, yaw: float) -> void:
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

	# Local -Z is the front (matches dir_idx 0 yaw and the drive heading).
	_model_root = Node3D.new()
	_model_root.name = "Visual"
	add_child(_model_root)
	_build_directional_model()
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

	# Floating seat badge, clear of the roof arrow.
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 72
	_label.outline_size = 20
	_label.outline_modulate = Color(0.04, 0.05, 0.08, 1.0)
	_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_label.pixel_size = 0.0105
	_label.position = Vector3(0.0, 1.72, 0.0)
	var font := load("res://assets/fonts/Nunito-ExtraBold.ttf")
	if font is Font:
		_label.font = font
	add_child(_label)
	_update_label()


func _build_directional_model() -> void:
	# Proportions per kind. Front is local -Z so a top-down phone view
	# still shows a nose, a dark windscreen and a roof arrow.
	var length := 1.88
	var width := 0.90
	var body_h := 0.40
	var cabin_h := 0.40
	var cabin_len := 0.86
	var cabin_z := 0.26
	var wheel_z := 0.56
	var side_windows := 0.0
	match kind:
		"minibus":
			length = 2.02
			width = 0.96
			body_h = 0.46
			cabin_h = 0.50
			cabin_len = 1.48
			cabin_z = 0.10
			wheel_z = 0.64
			side_windows = 0.95
		"bus":
			length = 3.02
			width = 1.00
			body_h = 0.50
			cabin_h = 0.54
			cabin_len = 2.28
			cabin_z = 0.14
			wheel_z = 1.02
			side_windows = 1.55

	var wheel_r := 0.20
	var body_mat := _paint(Color.WHITE, 0.88, 0.05)
	_body_materials.append(body_mat)
	var glass := _paint(Color(0.04, 0.07, 0.12), 0.45, 0.04, true)
	var lamp := _paint(Color(1.0, 0.97, 0.82), 1.0, 0.0, true)
	var tail := _paint(Color(0.92, 0.05, 0.08), 1.0, 0.0, true)
	var dark := _paint(Color(0.08, 0.09, 0.11), 0.7, 0.04, true)
	var cream := _paint(Color(0.99, 0.97, 0.90), 1.0, 0.0, true)
	var rubber := _paint(Color(0.08, 0.08, 0.09), 0.92, 0.02)
	var rim := _paint(Color(0.82, 0.85, 0.90), 0.35, 0.2)

	var body_y := wheel_r + body_h * 0.42
	_add_box(_model_root, Vector3(width * 0.98, body_h, length * 0.98), Vector3(0.0, body_y, 0.0), body_mat)
	# Dark skirt so the body separates from the lot.
	_add_box(_model_root, Vector3(width * 0.90, 0.08, length * 0.90), Vector3(0.0, wheel_r * 0.55, 0.0), dark)

	var cabin_y := body_y + body_h * 0.5 + cabin_h * 0.42
	var cabin_w := width * 0.90
	_add_box(_model_root, Vector3(cabin_w, cabin_h, cabin_len), Vector3(0.0, cabin_y, cabin_z), body_mat)

	# Slanted windscreen across the front of the cab. This is the main
	# "this end is the front" cue when the camera is steep.
	var cabin_front_z := cabin_z - cabin_len * 0.5
	var screen := _add_box(
		_model_root,
		Vector3(cabin_w * 0.88, cabin_h * 0.72, 0.07),
		Vector3(0.0, cabin_y + 0.02, cabin_front_z + 0.02),
		glass
	)
	screen.rotation.x = 0.62

	# Side glass, visible once the camera is low enough to show the flanks.
	if side_windows > 0.15:
		for side in [-1.0, 1.0]:
			_add_box(
				_model_root,
				Vector3(0.045, cabin_h * 0.46, side_windows),
				Vector3(side * cabin_w * 0.5, cabin_y + 0.02, cabin_z + 0.06),
				glass
			)

	# Nose: dark grille plus two lamps that sit proud of the front face.
	var nose_z := -length * 0.5 - 0.03
	_add_box(_model_root, Vector3(width * 0.34, 0.12, 0.07), Vector3(0.0, body_y + 0.02, nose_z), dark)
	for side in [-1.0, 1.0]:
		_add_box(
			_model_root,
			Vector3(width * 0.16, 0.13, 0.08),
			Vector3(side * width * 0.30, body_y + 0.02, nose_z),
			lamp
		)
	# One red bar at the back, not a second pair of lamps, so the rear cannot be mistaken for the nose.
	_add_box(
		_model_root,
		Vector3(width * 0.72, 0.11, 0.07),
		Vector3(0.0, body_y + 0.04, length * 0.5 + 0.03),
		tail
	)

	# Cream destination board on the longer vehicles, tucked above the windscreen.
	if kind != "car":
		_add_box(
			_model_root,
			Vector3(cabin_w * 0.46, 0.10, 0.06),
			Vector3(0.0, cabin_y + cabin_h * 0.34, cabin_front_z - 0.02),
			cream
		)

	# Flat dark windscreen painted on the roof. A slanted pane disappears
	# when the camera is nearly overhead, and this band does not.
	var roof_y := cabin_y + cabin_h * 0.5
	var glass_len := maxf(0.28, cabin_len * 0.30)
	_add_box(
		_model_root,
		Vector3(cabin_w * 0.88, 0.055, glass_len),
		Vector3(0.0, roof_y + 0.02, cabin_front_z + glass_len * 0.62),
		glass
	)

	# Large roof chevron. Cream outline under a near-black arrow so it
	# reads on yellow and on blue alike. Tip points at the windscreen.
	var arrow_len := cabin_len * 0.62
	var arrow_w := cabin_w * 0.70
	var arrow_z := cabin_z + cabin_len * 0.14
	var arrow_outline := _add_mesh(_model_root, _arrow_mesh(arrow_len + 0.08, arrow_w + 0.08, 0.035), cream)
	arrow_outline.position = Vector3(0.0, roof_y + 0.03, arrow_z)
	var arrow := _add_mesh(_model_root, _arrow_mesh(arrow_len, arrow_w, 0.04), dark)
	arrow.position = Vector3(0.0, roof_y + 0.05, arrow_z)

	for wz in [-wheel_z, wheel_z]:
		for side in [-1.0, 1.0]:
			var wx: float = float(side) * (width * 0.50 + 0.02)
			_add_wheel(_model_root, Vector3(wx, wheel_r, float(wz)), wheel_r, rubber, rim)


func _paint(color: Color, rough: float, spec: float, unshaded: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = rough
	mat.metallic = 0.0
	mat.metallic_specular = spec
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_wheel(parent: Node3D, pos: Vector3, radius: float, tire: Material, rim_mat: Material) -> void:
	var tire_mi := MeshInstance3D.new()
	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = radius
	tire_mesh.bottom_radius = radius
	tire_mesh.height = 0.14
	tire_mesh.radial_segments = 16
	tire_mi.mesh = tire_mesh
	tire_mi.material_override = tire
	tire_mi.position = pos
	tire_mi.rotation.z = PI * 0.5
	tire_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(tire_mi)

	var rim_mi := MeshInstance3D.new()
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = radius * 0.48
	rim_mesh.bottom_radius = radius * 0.48
	rim_mesh.height = 0.16
	rim_mesh.radial_segments = 14
	rim_mi.mesh = rim_mesh
	rim_mi.material_override = rim_mat
	rim_mi.position = pos
	rim_mi.rotation.z = PI * 0.5
	rim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(rim_mi)


func _arrow_mesh(length: float, width: float, thickness: float) -> ArrayMesh:
	var head_len := length * 0.48
	var shaft_w := width * 0.36
	var z_tip := -length * 0.5
	var z_notch := z_tip + head_len
	var z_tail := length * 0.5
	var outline := PackedVector2Array([
		Vector2(0.0, z_tip),
		Vector2(width * 0.5, z_notch),
		Vector2(shaft_w * 0.5, z_notch),
		Vector2(shaft_w * 0.5, z_tail),
		Vector2(-shaft_w * 0.5, z_tail),
		Vector2(-shaft_w * 0.5, z_notch),
		Vector2(-width * 0.5, z_notch),
	])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := outline.size()
	for i in range(1, count - 1):
		_arrow_vert(st, outline[0], thickness)
		_arrow_vert(st, outline[i], thickness)
		_arrow_vert(st, outline[i + 1], thickness)
		_arrow_vert(st, outline[0], 0.0)
		_arrow_vert(st, outline[i + 1], 0.0)
		_arrow_vert(st, outline[i], 0.0)
	for i in range(count):
		var j := (i + 1) % count
		var a := outline[i]
		var b := outline[j]
		_arrow_vert(st, a, 0.0)
		_arrow_vert(st, b, 0.0)
		_arrow_vert(st, b, thickness)
		_arrow_vert(st, a, 0.0)
		_arrow_vert(st, b, thickness)
		_arrow_vert(st, a, thickness)
	st.generate_normals()
	return st.commit()


func _arrow_vert(st: SurfaceTool, p: Vector2, y: float) -> void:
	st.add_vertex(Vector3(p.x, y, p.y))


func apply_color(new_color_idx: int) -> void:
	color_idx = new_color_idx
	var col := Palette.get_color(color_idx)
	for mat in _body_materials:
		mat.albedo_color = col
		mat.roughness = 0.88
		mat.metallic = 0.0
		mat.metallic_specular = 0.05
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
		mat.emission_energy_multiplier = 0.12 if active else 0.0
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
