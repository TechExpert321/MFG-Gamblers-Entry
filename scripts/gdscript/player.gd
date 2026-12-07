extends CharacterBody2D

@onready var sprite_2d: AnimatedSprite2D = $Sprite2D

@export var speed := 200
@export var turn_speed := 20
@export var acceleration := 7
@export var deacceleration := 7

func _physics_process(delta: float) -> void:
	#movement
	var dir = Input.get_vector("left", "right", "up", "down")
	
	if dir.x < 0:
		sprite_2d.flip_h = false
	elif dir.x > 0:
		sprite_2d.flip_h = true
	
	if dir:
		var decay := 1.0 - exp(-acceleration * delta)
		velocity = velocity.move_toward(dir.normalized() * speed, speed * decay)
		
		sprite_2d.play("run")
		Globals.is_moving = true
		Globals.player_coords = global_position
	else:
		var decay := 1.0 - exp(-deacceleration * delta)
		velocity = velocity.move_toward(Vector2.ZERO, speed * decay)
		sprite_2d.play("idle")
		Globals.is_moving = false
	
	rotate_to_mouse(delta)
	move_and_slide()

# rotate player toward mouse smoothly
func rotate_to_mouse(dt : float) -> void:
	var target_angle = (get_global_mouse_position() - global_position).angle()
	var decay = 1 - exp(-turn_speed * dt)
	rotation = lerp_angle(rotation, target_angle, decay)

##some stuff to help the toddlers
func type():
	return "player"
