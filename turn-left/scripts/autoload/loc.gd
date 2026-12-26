extends Node
## Локализация интерфейса: data/ui.json -> { ключ: { ru, uz, en } }. Реплики лежат отдельно, в data/dialogue.json.

signal language_changed

var _t: Dictionary = {}


func _ready() -> void:
	var f := FileAccess.open("res://data/ui.json", FileAccess.READ)
	if f:
		_t = JSON.parse_string(f.get_as_text())


func t(key: String) -> String:
	var e: Variant = _t.get(key)
	if e == null:
		return key
	return e.get(Settings.language, e.get("en", key))


func set_language(l: String) -> void:
	if l in Settings.LANGS and l != Settings.language:
		Settings.language = l
		Settings.save()
		language_changed.emit()


func speaker(id: String) -> String:
	return t("name_" + id)
