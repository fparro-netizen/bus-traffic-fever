extends RefCounted

const COLORS: Array[Color] = [
	Color(0.95, 0.24, 0.26), # 0: Crimson Red
	Color(0.18, 0.56, 0.98), # 1: Sky Blue
	Color(0.20, 0.78, 0.36), # 2: Emerald Green
	Color(0.99, 0.78, 0.14), # 3: Sunny Yellow
	Color(0.68, 0.30, 0.94), # 4: Royal Purple
	Color(0.99, 0.49, 0.12), # 5: Tangerine Orange
	Color(0.12, 0.80, 0.84), # 6: Aqua Cyan
	Color(0.96, 0.36, 0.68), # 7: Bubblegum Pink
]

const COLOR_NAMES: Array[String] = [
	"Red", "Blue", "Green", "Yellow", "Purple", "Orange", "Cyan", "Pink"
]

static func get_color(idx: int) -> Color:
	return COLORS[posmod(idx, COLORS.size())]

static func get_name(idx: int) -> String:
	return COLOR_NAMES[posmod(idx, COLOR_NAMES.size())]
