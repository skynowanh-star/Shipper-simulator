extends Node
const Gate := preload("res://scripts/startup_gate.gd")
func _ready()->void:
	var gate:=Gate.new()
	gate.name="StartupGate"
	add_child(gate)
