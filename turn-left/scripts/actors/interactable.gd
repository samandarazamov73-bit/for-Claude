class_name Interactable
extends Node3D
## Точка действия. hold > 0 — нужно держать E. Сцена слушает сигнал used или опрашивает поле done.

signal used
signal began

var prompt := "p_check"
var hold := 0.0
var reach := 2.3
var cone := 0.8
var enabled := true
var walls := false               ## в доме: сквозь стену не достать
var once := true
var done := false


static func make(parent: Node, pos: Vector3, key: String, hold_s := 0.0, r := 2.3) -> Interactable:
	var i := Interactable.new()
	i.prompt = key
	i.hold = hold_s
	i.reach = r
	parent.add_child(i)
	i.position = pos
	return i


func _ready() -> void:
	add_to_group("interact")


func use() -> void:
	done = true
	if once:
		enabled = false
	used.emit()
