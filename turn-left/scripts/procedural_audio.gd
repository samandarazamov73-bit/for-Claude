class_name ProceduralAudio
extends RefCounted
## Генератор звуков на случай отсутствующего файла: шум с фильтром, резонансные удары, модулированное дыхание.
## Возвращает готовый AudioStreamWAV (16 бит, 22 кГц), поэтому игра никогда не остаётся с пустым плеером.

const SR := 22050


static func make(n: String) -> AudioStreamWAV:
	if n.contains("step") or n.contains("rustle") or n.contains("cloth"):
		return _render(0.32, func(t: float, s: Dictionary) -> float: return _lp(s, _noise(), 0.25) * exp(-t * 14.0) * 1.6)
	if n.contains("twig") or n.contains("branch") or n.contains("bone"):
		return _render(0.35, func(t: float, s: Dictionary) -> float: return (_noise() * exp(-t * 90.0) + _lp(s, _noise(), 0.5) * exp(-fmod(t, 0.09) * 120.0) * exp(-t * 9.0)) * 0.9)
	if n.contains("thud") or n.contains("hit") or n.contains("crash") or n.contains("door"):
		return _render(0.9, func(t: float, s: Dictionary) -> float: return sin(TAU * (60.0 * t + 30.0 * exp(-t * 9.0))) * exp(-t * 6.0) + _lp(s, _noise(), 0.35) * exp(-t * 10.0))
	if n.contains("heart"):
		return _render(0.8, func(t: float, _s: Dictionary) -> float: return sin(TAU * 46.0 * t) * exp(-t * 14.0) + (sin(TAU * 40.0 * t) * exp(-(t - 0.24) * 16.0) * 0.7 if t > 0.24 else 0.0))
	if n.contains("breath") or n.contains("sob") or n.contains("growl"):
		return _render(4.0, func(t: float, s: Dictionary) -> float: return _lp(s, _noise(), 0.12 if n.contains("growl") else 0.3) * pow(absf(sin(PI * t / 2.0)), 1.6) * (0.75 + 0.25 * sin(TAU * 27.0 * t)), true)
	if n.contains("scream"):
		return _render(1.6, func(t: float, _s: Dictionary) -> float: return (sin(TAU * (900.0 + 120.0 * sin(t * 31.0)) * t) * 0.4 + _noise() * 0.15) * sin(PI * t / 1.6))
	if n.contains("engine") or n.contains("car") or n.contains("truck"):
		return _render(2.0, func(t: float, s: Dictionary) -> float: return _lp(s, signf(sin(TAU * 48.0 * t)) * 0.4 + _noise() * 0.4, 0.1), true)
	# всё остальное — ветер
	return _render(6.0, func(t: float, s: Dictionary) -> float: return _lp(s, _noise(), 0.05 + 0.03 * sin(TAU * t / 6.0)) * 1.8, true)


static func _noise() -> float:
	return randf() * 2.0 - 1.0


static func _lp(s: Dictionary, x: float, k: float) -> float:
	s.y = lerpf(s.get("y", 0.0), x, k)
	return s.y


static func _render(length: float, f: Callable, looped := false) -> AudioStreamWAV:
	var n := int(length * SR)
	var b := PackedByteArray()
	b.resize(n * 2)
	var s := {}
	for i in n:
		b.encode_s16(i * 2, int(clampf(f.call(float(i) / SR, s), -1.0, 1.0) * 26000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SR
	w.data = b
	if looped:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n
	return w
