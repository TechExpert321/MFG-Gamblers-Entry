extends CharacterBody2D

@onready var toddler_see: Node2D = %"Toddler See"
@onready var player: CharacterBody2D = %Player

var speed = 10000
var target_rot = 0

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _physics_process(delta: float) -> void:
	#calculate where toddler should go to get to target
	var target_dir = global_position.direction_to(detect_see() if detect_see() else global_position)
	if target_dir:
		velocity = target_dir * speed * delta
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		velocity.y = move_toward(velocity.x, 0, speed)
	
	move_and_slide()


##figure out if the toddler sees anything
func detect_see():
	for ray: RayCast2D in toddler_see.get_children():
		if ray.is_colliding():
			return to_global(ray.target_position.rotated(deg_to_rad(toddler_see.rotation_degrees)))
	return null

func type():
	return "toddler"
