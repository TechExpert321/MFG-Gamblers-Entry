extends Area2D

const Eggs : Array = [
	preload("uid://dnpa4d85tfyed"),
	preload("uid://buvboxnxaet88"),
	preload("uid://skfgqapgw0p2")
]

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	$Sprite2D.texture = Eggs[randi() % Eggs.size()]


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		Globals.eggs += 1
	queue_free()

	
##some stuff to help the toddlers
func type():
	return "egg"
