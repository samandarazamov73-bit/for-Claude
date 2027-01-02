class_name Quality
extends RefCounted
## LOW / MEDIUM / HIGH presets plus the sustained-FPS controller (never reacts to a single slow frame).

signal changed
enum {LOW, MEDIUM, HIGH}
const NAMES: Array[String] = ["LOW", "MEDIUM", "HIGH"]
const PRESETS: Array[Dictionary] = [
	{"render_scale": 0.65, "shadows": 0, "texture": 1.0, "lod0": 420.0, "hero": 24.0, "props": 0.55, "vehicles": 260, "people": 350, "trees": 0.5, "water": 0, "atmosphere": 0, "msaa": 0},
	{"render_scale": 0.80, "shadows": 1, "texture": 0.0, "lod0": 750.0, "hero": 36.0, "props": 0.80, "vehicles": 480, "people": 800, "trees": 0.8, "water": 1, "atmosphere": 1, "msaa": 1},
	{"render_scale": 1.00, "shadows": 2, "texture": -0.4, "lod0": 1200.0, "hero": 50.0, "props": 1.0, "vehicles": 750, "people": 1400, "trees": 1.0, "water": 1, "atmosphere": 1, "msaa": 1},
]
var v: Dictionary = PRESETS[MEDIUM].duplicate()
var preset := MEDIUM
var auto := true
var auto_step := 0                     # 0 = full preset, each step trims the most expensive settings further
var _low := 0.0
var _high := 0.0
var _cool := 6.0

func apply_preset(p: int) -> void:
	preset = p; auto_step = 0; v = PRESETS[p].duplicate(); changed.emit()

func set_value(k: String, x: Variant) -> void:
	v[k] = x; changed.emit()

func tick(dt: float, fps: float) -> void:
	if not auto: return
	_cool -= dt
	_low = _low + dt if fps < 28.0 else 0.0
	_high = _high + dt if fps > 50.0 else 0.0
	if _cool > 0.0: return
	if _low > 4.0 and auto_step < 5: _step(1)
	elif _high > 25.0 and auto_step > 0: _step(-1)

func _step(d: int) -> void:
	auto_step += d; _low = 0.0; _high = 0.0; _cool = 8.0
	var b := PRESETS[preset]; var k := auto_step
	v["render_scale"] = maxf(0.5, b.render_scale - 0.09 * k)
	v["lod0"] = b.lod0 * (1.0 - 0.12 * k)
	if k >= 2: v["shadows"] = mini(b.shadows, 1); v["msaa"] = 0
	else: v["shadows"] = b.shadows; v["msaa"] = b.msaa
	v["vehicles"] = int(b.vehicles * (1.0 - 0.12 * maxi(0, k - 1))); v["people"] = int(b.people * (1.0 - 0.14 * maxi(0, k - 1)))
	changed.emit()
