extends RefCounted

# Bold, separated hues. Values stay high enough to read on a phone,
# but none of them are pastels that collapse into each other.
const COLORS: Array[Color] = [
	Color(0.90, 0.08, 0.14), # 0: Crimson
	Color(0.08, 0.34, 0.96), # 1: Blue
	Color(0.00, 0.66, 0.28), # 2: Green
	Color(1.00, 0.78, 0.02), # 3: Yellow
	Color(0.54, 0.12, 0.90), # 4: Purple
	Color(1.00, 0.38, 0.02), # 5: Orange
	Color(0.00, 0.72, 0.82), # 6: Cyan
	Color(0.96, 0.16, 0.52), # 7: Pink
]

const COLOR_NAMES: Array[String] = [
	"Red", "Blue", "Green", "Yellow", "Purple", "Orange", "Cyan", "Pink"
]

static func get_color(idx: int) -> Color:
	return COLORS[posmod(idx, COLORS.size())]

static func get_name(idx: int) -> String:
	return COLOR_NAMES[posmod(idx, COLOR_NAMES.size())]
