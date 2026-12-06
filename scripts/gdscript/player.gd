extends CharacterBody2D

const SPEED = 18000.0

func _physics_process(delta: float) -> void:
	
	#movement
	var dir = Input.get_vector("left", "right", "up", "down")
	if dir:
		velocity = dir.normalized() * SPEED * delta
		Globals.is_moving = true
		Globals.player_coords = global_position
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.y = move_toward(velocity.x, 0, SPEED)
		Globals.is_moving = false
	
	move_and_slide()

##some stuff to help the toddlers
func type():
	return "player"
