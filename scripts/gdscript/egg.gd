extends Area2D

@onready var egg: Sprite2D = $Egg
@onready var shadow: Sprite2D = $Shadow

const Eggs_Texture : Array = [
	preload("uid://dnpa4d85tfyed"),
	preload("uid://buvboxnxaet88"),
	preload("uid://skfgqapgw0p2")
]

var time_passed: float = 0.0
var start_y: float = 0.0
var start_scale_x : float = 0.0

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	egg.texture = Eggs_Texture[randi() % Eggs_Texture.size()]
	start_y = egg.position.y
	start_scale_x = shadow.scale.x

func _process(delta: float) -> void:
	time_passed += delta

	var frequency: float = 5.0  #speed
	var amplitude: float = 2.0  #height
	
	#makes a wave
	var wave: float = sin(time_passed * frequency)

	egg.position.y = start_y + wave * amplitude
	shadow.scale.x = start_scale_x + wave * 0.2

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		Globals.eggs += 1
	queue_free()

##some stuff to help the toddlers
func type():
	return "egg"
