class_name CityData
extends RefCounted
## Loads the baked data files and answers height queries.

var index: Dictionary
var props: Dictionary
var routes: Array
var _h: PackedByteArray
var _hw: int; var _hh: int; var _hpx: float; var _hx: float; var _hz: float
var _land: PackedByteArray
var district: Rect2
var context: Rect2

func _init() -> void:
	index = load_var("res://assets/data/index.dat"); props = load_var("res://assets/data/props.dat"); routes = load_var("res://assets/data/routes.dat")
	_h = load_var("res://assets/data/height.dat")
	_land = load_var("res://assets/data/land.dat")
	var m: Dictionary = index.maps.height
	_hw = int(m.w); _hh = int(m.h); _hpx = m.px; _hx = m.bounds[0]; _hz = m.bounds[1]
	district = _rect(index.dist); context = _rect(index.ctx)

static func _rect(a: Array) -> Rect2: return Rect2(a[0], a[1], a[2] - a[0], a[3] - a[1])

static func load_var(path: String) -> Variant:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null: push_error("Missing data file %s" % path); return {}
	return f.get_var()

## Top of whatever stands at (x, z), in world metres.
func height(x: float, z: float) -> float:
	var i := int((x - _hx) / _hpx); var j := int((z - _hz) / _hpx)
	if i < 0 or j < 0 or i >= _hw or j >= _hh: return 2.75
	return 2.75 + _h.decode_u16((j * _hw + i) * 2) * 0.1

func height_around(x: float, z: float, r: float) -> float:
	return maxf(maxf(height(x, z), maxf(height(x + r, z), height(x - r, z))), maxf(height(x, z + r), height(x, z - r)))

func is_water(x: float, z: float) -> float:
	var m: Dictionary = index.maps.land; var i := int((x - m.bounds[0]) / m.px); var j := int((z - m.bounds[1]) / m.px)
	return 0.0 if i < 0 or j < 0 or i >= int(m.w) or j >= int(m.h) or _land[j * int(m.w) + i] else 1.0
