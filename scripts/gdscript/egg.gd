extends Area2D

@onready var egg: Sprite2D = $Egg

const Eggs_Texture : Array = [
	preload("uid://dnpa4d85tfyed"),
	preload("uid://buvboxnxaet88"),
	preload("uid://skfgqapgw0p2"),
	preload("res://images/Eggs/egg4.png"),
	preload("res://images/Eggs/egg6.png"),
	preload("res://images/Eggs/egg7.png"),
	preload("res://images/Eggs/egg8.png"),
	preload("res://images/Eggs/egg9.png"),
	preload("res://images/Eggs/egg10.png"),
	preload("res://images/Eggs/egg11.png"),
	preload("res://images/Eggs/egg12.png")
]

var time_passed: float = 0.0
var start_y: float = 0.0

var _collected : bool = false

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	egg.texture = Eggs_Texture[randi() % Eggs_Texture.size()]
	start_y = egg.position.y


func _process(delta: float) -> void:
	time_passed += delta

	var frequency: float = 3.0  #speed
	var amplitude: float = 0.5  #height
	
	#makes a wave
	var wave: float = sin(time_passed * frequency)

	egg.position.y = start_y + wave * amplitude

func _on_body_entered(body: Node2D) -> void:
	if _collected:
		return
	if body.is_in_group("player"):
		Globals.accquired_eggs += 1
		_collected = true
	elif body.is_in_group("toddler"):
		Globals.eaten_eggs += 1
		_collected = true
		
		if body.has_method("sugar_up"):
			body.sugar_up()

	queue_free()
