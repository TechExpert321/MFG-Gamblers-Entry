extends CharacterBody2D

@onready var sprite_2d: AnimatedSprite2D = $Sprite2D

@export var speed := 110.0
@export var crouch_speed := 50.0
@export var turn_speed := 0.0
@export var acceleration := 1400.0
@export var deacceleration := 1400.0

var is_crouching: bool = false
var is_in_brush: bool = false

func _unhandled_input(event: InputEvent) -> void:
	#crouching
	if event.is_action_pressed("crouch"):
		is_crouching = true
	elif event.is_action_released("crouch"):
		is_crouching = false

func _physics_process(delta: float) -> void:
	var dir := Input.get_vector("left", "right", "up", "down")

	if dir.x < 0:
		sprite_2d.flip_h = false
	elif dir.x > 0:
		sprite_2d.flip_h = true

	var current_speed := crouch_speed if is_crouching else speed

	if dir != Vector2.ZERO:
		velocity = velocity.move_toward(dir.normalized() * current_speed, acceleration * delta)
		if is_crouching:
			sprite_2d.play("sneak")
		else:
			sprite_2d.play("run")
	else:
		velocity = velocity.move_toward(Vector2.ZERO, deacceleration * delta)
		sprite_2d.play("idle")


	move_and_slide()

func rotate_to_mouse(dt: float) -> void:
	var target_angle := (get_global_mouse_position() - global_position).angle()
	var decay := 1.0 - exp(-turn_speed * dt)
	rotation = lerp_angle(rotation, target_angle, decay)

func set_in_brush(value: bool) -> void:
	is_in_brush = value
	sprite_2d.modulate.a = 0.6 if is_in_brush else 1.0

func type() -> String:
	return "player"
