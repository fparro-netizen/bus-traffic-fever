extends RefCounted

# Directions: 0=North(-Z), 1=East(+X), 2=South(+Z), 3=West(-X)
const DIRS: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
]

# Vehicle types: length in grid cells, seat capacity (multiples of 4 for 4-wide rider blocks!), model key
const VEHICLE_SPECS: Array[Dictionary] = [
	{"kind": "car", "length": 2, "capacity": 8},
	{"kind": "minibus", "length": 2, "capacity": 12},
	{"kind": "bus", "length": 3, "capacity": 16},
]


static func generate_level(level_num: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(level_num * 9176 + 1337)

	# Difficulty curve
	var grid_w: int = 6
	var grid_h: int = 5
	var num_colors: int = 3
	var target_vehicles: int = 8
	var bus_ratio: float = 0.0

	if level_num == 1:
		grid_w = 6; grid_h = 6; num_colors = 4; target_vehicles = 10; bus_ratio = 0.15
	elif level_num == 2:
		grid_w = 7; grid_h = 6; num_colors = 4; target_vehicles = 12; bus_ratio = 0.22
	elif level_num <= 4:
		grid_w = 7; grid_h = 6; num_colors = 4; target_vehicles = 13; bus_ratio = 0.22
	elif level_num <= 7:
		grid_w = 7; grid_h = 7; num_colors = 5; target_vehicles = 16; bus_ratio = 0.28
	else:
		grid_w = 8; grid_h = 7; num_colors = mini(6 + int((level_num - 8) / 4), 8)
		target_vehicles = mini(18 + int((level_num - 8) / 2), 23)
		bus_ratio = 0.30

	# Place non-overlapping vehicles with guaranteed deadlock-free extraction order
	var vehicles: Array[Dictionary] = []
	var grid: Array = []
	for y in range(grid_h):
		var row: Array = []
		row.resize(grid_w)
		row.fill(-1)
		grid.append(row)

	var attempts := 0
	var max_attempts := 600
	while vehicles.size() < target_vehicles and attempts < max_attempts:
		attempts += 1
		var spec_idx := 0
		var r := rng.randf()
		if r < bus_ratio:
			spec_idx = 2
		elif r < bus_ratio + 0.42:
			spec_idx = 1
		else:
			spec_idx = 0
		var spec: Dictionary = VEHICLE_SPECS[spec_idx]
		var length: int = spec["length"]
		var dir_idx: int = rng.randi_range(0, 3)
		var dir: Vector2i = DIRS[dir_idx]

		# Pick a head cell so the full vehicle fits inside the grid
		var hx := rng.randi_range(0, grid_w - 1)
		var hy := rng.randi_range(0, grid_h - 1)
		var cells: Array[Vector2i] = []
		var valid := true
		for step in range(length):
			var cx := hx - dir.x * step
			var cy := hy - dir.y * step
			if cx < 0 or cx >= grid_w or cy < 0 or cy >= grid_h:
				valid = false
				break
			if grid[cy][cx] != -1:
				valid = false
				break
			cells.append(Vector2i(cx, cy))
		if not valid:
			continue

		# Tentatively place vehicle and verify the entire lot remains 100% deadlock-free
		var vid := vehicles.size()
		var candidate := {
			"id": vid,
			"kind": spec["kind"],
			"length": length,
			"capacity": spec["capacity"],
			"dir_idx": dir_idx,
			"head": Vector2i(hx, hy),
			"cells": cells,
			"color_idx": 0,
		}
		for c in cells:
			grid[c.y][c.x] = vid
		vehicles.append(candidate)

		if _compute_extraction_order(vehicles, grid_w, grid_h, rng).size() != vehicles.size():
			# Undo placement — it caused a deadlock cycle
			vehicles.pop_back()
			for c in cells:
				grid[c.y][c.x] = -1

	# Compute a valid extraction order for the final lot
	var extraction_order := _compute_extraction_order(vehicles, grid_w, grid_h, rng)

	# Assign balanced colors across vehicles
	var color_bag: Array[int] = []
	for i in range(vehicles.size()):
		color_bag.append(i % num_colors)
	# Fisher-Yates shuffle with deterministic rng
	for i in range(color_bag.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := color_bag[i]
		color_bag[i] = color_bag[j]
		color_bag[j] = tmp

	for i in range(vehicles.size()):
		vehicles[i]["color_idx"] = color_bag[i]

	# Build the rider queue from the valid extraction order!
	# Because vehicles are extracted in waves (all vehicles currently reachable),
	# interleaving riders within a sliding window of 2-3 vehicles in extraction order
	# produces a genuinely strategic puzzle that is ALWAYS solvable with 4 bays!
	var rider_queue: Array[int] = _build_rider_queue(vehicles, extraction_order, rng, level_num)

	return {
		"level_num": level_num,
		"grid_w": grid_w,
		"grid_h": grid_h,
		"num_colors": num_colors,
		"vehicles": vehicles,
		"rider_queue": rider_queue,
	}


static func _compute_extraction_order(vehicles: Array[Dictionary], grid_w: int, grid_h: int, rng: RandomNumberGenerator) -> Array[int]:
	var remaining := {}
	var grid: Array = []
	for y in range(grid_h):
		var row: Array = []
		row.resize(grid_w)
		row.fill(-1)
		grid.append(row)

	for v in vehicles:
		remaining[v["id"]] = true
		for c in v["cells"]:
			grid[c.y][c.x] = v["id"]

	var order: Array[int] = []
	while remaining.size() > 0:
		var free_ids: Array[int] = []
		for vid in remaining.keys():
			var v: Dictionary = vehicles[vid]
			if _is_path_clear(v, grid, grid_w, grid_h):
				free_ids.append(vid)
		if free_ids.is_empty():
			return order
		# Pick a random free vehicle so extraction orders feel natural & varied
		var pick: int = free_ids[rng.randi_range(0, free_ids.size() - 1)]
		order.append(pick)
		remaining.erase(pick)
		for c in vehicles[pick]["cells"]:
			grid[c.y][c.x] = -1

	return order


static func _is_path_clear(v: Dictionary, grid: Array, grid_w: int, grid_h: int) -> bool:
	var dir: Vector2i = DIRS[v["dir_idx"]]
	var cur: Vector2i = v["head"] + dir
	while cur.x >= 0 and cur.x < grid_w and cur.y >= 0 and cur.y < grid_h:
		if grid[cur.y][cur.x] != -1:
			return false
		cur += dir
	return true


static func _build_rider_queue(vehicles: Array[Dictionary], extraction_order: Array[int], rng: RandomNumberGenerator, level_num: int) -> Array[int]:
	# Create a mutable pool of remaining seats per vehicle in extraction order
	var remaining_seats: Array[int] = []
	for vid in extraction_order:
		remaining_seats.append(int(vehicles[vid]["capacity"]))

	var queue: Array[int] = []
	var window_size: int = 2 if level_num <= 2 else 3
	var cursor: int = 0

	while cursor < extraction_order.size():
		# Advance cursor past emptied vehicles
		while cursor < extraction_order.size() and remaining_seats[cursor] <= 0:
			cursor += 1
		if cursor >= extraction_order.size():
			break

		var upper := mini(cursor + window_size - 1, extraction_order.size() - 1)
		var candidates: Array[int] = []
		for idx in range(cursor, upper + 1):
			if remaining_seats[idx] > 0:
				candidates.append(idx)
		if candidates.is_empty():
			break

		# Bias slightly toward the earliest vehicle so bays don't clog prematurely
		var chosen_slot: int = candidates[0]
		if candidates.size() > 1 and rng.randf() < (0.45 if level_num <= 2 else 0.58):
			chosen_slot = candidates[rng.randi_range(0, candidates.size() - 1)]

		var vid: int = extraction_order[chosen_slot]
		var color_idx: int = vehicles[vid]["color_idx"]
		# Emit a readable 4-wide block (4 or 8 riders of this color) so blocks look crisp on 4-wide tracks!
		var block_choices := 4 if (remaining_seats[chosen_slot] < 8 or rng.randf() < 0.55) else 8
		var chunk := mini(remaining_seats[chosen_slot], block_choices)
		for _i in range(chunk):
			queue.append(color_idx)
		remaining_seats[chosen_slot] -= chunk

	return queue
