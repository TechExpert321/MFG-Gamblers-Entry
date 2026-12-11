extends CharacterBody2D

@onready var hitbox: Area2D = $Hitbox
@onready var sprite_2d: AnimatedSprite2D = $Sprite2D
@onready var running_grass: AudioStreamPlayer = $RunningGrass
@onready var sneaking_grass: AudioStreamPlayer = $SneakingGrass
@onready var guidng_arrow_pivot: Node2D = $GuidngArrow_Pivot
@onready var guiding_arrow: Sprite2D = $GuidngArrow_Pivot/GuidingArrow

@export var speed := 110.0
@export var crouch_speed := 50.0
@export var turn_speed := 0.0
@export var acceleration := 1400.0
@export var deacceleration := 1400.0

@export_category("Guiding-Arrow")
@export var guide_target : Array[Node2D]

var is_crouching: bool = false
var is_in_brush: bool = false

var arrow_wave_timer : float = 0.0
var arrow_start_x : float = 0

var current_guide_index : int = 0



func _ready() -> void:
	arrow_start_x = guiding_arrow.position.x
	
	Globals.total_eggs = get_tree().get_nodes_in_group("egg").size()
	Globals.accquired_eggs = 0
	Globals.eaten_eggs = 0

func _unhandled_input(event: InputEvent) -> void:
	#crouching
	if event.is_action_pressed("crouch"):
		is_crouching = true
	elif event.is_action_released("crouch"):
		is_crouching = false

func _process(delta: float) -> void:
	guide_arrow(delta)
	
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
			Globals.is_sneaked = true
			if not sneaking_grass.playing:
				running_grass.stop()
				sneaking_grass.play()
		else:
			sprite_2d.play("run")
			
			if not running_grass.playing:
				sneaking_grass.stop()
				running_grass.play()
			
		Globals.is_moved = true
	else:
		velocity = velocity.move_toward(Vector2.ZERO, deacceleration * delta)
		sprite_2d.play("idle")
		
		sneaking_grass.stop()
		running_grass.stop()

	move_and_slide()

func guide_arrow(dt : float) -> void:
	if guide_target.is_empty():
		guiding_arrow.hide()
		return
	
	arrow_wave_timer += dt
	var wave = cos(arrow_wave_timer * 8)
	
	guiding_arrow.position.x = arrow_start_x + wave
	
	while not guide_target.is_empty() and not is_instance_valid(guide_target[0]):
		guide_target.remove_at(0)
		
	if guide_target.is_empty():
		return
	
	if current_guide_index >= guide_target.size():
		current_guide_index = 0
	
	var current_target := guide_target[current_guide_index]
	if is_instance_valid(current_target):
		var rot_decay := exp(-100 * dt)
		guidng_arrow_pivot.rotation = lerp_angle(guidng_arrow_pivot.rotation, (global_position - current_target.global_position).angle(), rot_decay)
	else:
		guide_target.remove_at(current_guide_index)

func rotate_to_mouse(dt: float) -> void:
	var target_angle := (get_global_mouse_position() - global_position).angle()
	var decay := 1.0 - exp(-turn_speed * dt)
	rotation = lerp_angle(rotation, target_angle, decay)

func set_in_brush(value: bool) -> void:
	is_in_brush = value
	sprite_2d.modulate.a = 0.6 if is_in_brush else 1.0

func _on_hitbox_body_entered(body: Node2D) -> void:
	if body.is_in_group("toddler"):
		Globals.reset_level()
		get_tree().call_deferred("reload_current_scene")
