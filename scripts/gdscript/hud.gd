extends CanvasLayer

var cranks_level : Array = [
	preload("res://images/CrankMeter/level0.png"),
	preload("res://images/CrankMeter/level1.png"),
	preload("res://images/CrankMeter/level2.png"),
	preload("res://images/CrankMeter/level3.png"),
	preload("res://images/CrankMeter/level4.png"),
	preload("res://images/CrankMeter/level5.png"),
	preload("res://images/CrankMeter/level6.png"),
	preload("res://images/CrankMeter/level7.png"),
	preload("res://images/CrankMeter/level8.png"),
	preload("res://images/CrankMeter/level9.png"),
	preload("res://images/CrankMeter/level10.png"),

]

@onready var eggs_score: Label = $Score/EggsScore
@onready var egg_sprite_2d: TextureRect = $Score/EggSprite2D
@onready var instruction: Label = $Score/Instruction
@onready var typing_sfx: AudioStreamPlayer = $Typing
@onready var meter_sprite_2d: Sprite2D = $CrankMeter/MeterSprite2D

@export var instructions: Array[String] = [
	"WASD to move",
	"Shift To Sneak",
	"Find And Collect the eggs to procceed
	watch out for TODDLERS!"
]
@export var chars_per_second: float = 30.0
@export var sneak_hold_time: float = 6.0
@export var interval_delay: float = 6.0
@export var fade_duration: float = 0.6
@export var slam_shake_strength: float = 40.0
@export var slam_shake_duration: float = 0.6

enum InstructionState {
	TYPING_MOVE,
	WAIT_FOR_MOVE,
	TYPING_SNEAK,
	WAIT_AFTER_SNEAK,
	TYPING_FINAL,
	WAIT_BEFORE_HIDE,
	FADING_OUT,
	DONE
}

var time_passed: float = 0.0
var egg_start_y: float = 0.0
var instruction_start_x: float = 0.0

var _state: InstructionState = InstructionState.TYPING_MOVE
var _char_progress: float = 0.0
var _timer: float = 0.0
var _shake_timer: float = 0.0
var _fade_tween: Tween
var _slam_tween: Tween

var _meter_shake_timer : float = 0
var last_accquired_eggs : int = 0
func _ready() -> void:
	egg_start_y = egg_sprite_2d.position.y
	instruction_start_x = instruction.position.x
	instruction.pivot_offset = instruction.size / 2.0
	instruction.modulate = Color.WHITE
	last_accquired_eggs = Globals.accquired_eggs
	if Globals.instructions_completed or instructions.size() < 3:
		_finish_forever()
	else:
		instruction.visible = true
		_begin_line(0, InstructionState.TYPING_MOVE)

	_update(Globals.accquired_eggs, Globals.total_eggs)

func _process(delta: float) -> void:
	time_passed += delta

	var frequency: float = 3.0  # speed
	var amplitude: float = 1.0  # height
	var wave: float = sin(time_passed * frequency)

	egg_sprite_2d.position.y = egg_start_y + wave * amplitude
	egg_sprite_2d.rotation = wave * (amplitude - 0.99)

	eggs_score.position.y = egg_start_y + wave * amplitude
	eggs_score.rotation = wave * (amplitude - 0.99)
	
	meter_sprite_2d.position.y = egg_start_y + wave * amplitude
	meter_sprite_2d.rotation = wave * (amplitude - 0.98)
	
	var meter_shake_offset := Vector2.ZERO
	
	if _meter_shake_timer > 0.0:
		_meter_shake_timer = maxf(_meter_shake_timer - delta, 0.0)
		var strength := 50 * (_meter_shake_timer / 2)
		meter_shake_offset = Vector2(
			randf_range(-strength, strength),
			randf_range(-strength, strength)
		)
	meter_sprite_2d.position = meter_shake_offset
		
	
	if instruction.visible:
		var shake_offset := Vector2.ZERO
		if _shake_timer > 0.0:
			_shake_timer = maxf(_shake_timer - delta, 0.0)
			var strength := slam_shake_strength * (_shake_timer / slam_shake_duration)
			shake_offset = Vector2(
				randf_range(-strength, strength),
				randf_range(-strength, strength)
			)

		instruction.position.x = instruction_start_x + shake_offset.x
		instruction.position.y = egg_start_y + wave * amplitude + shake_offset.y
		instruction.rotation = wave * (amplitude - 0.99)

	_update_instruction(delta)
	_update(Globals.accquired_eggs, Globals.total_eggs)

func _begin_line(index: int, next_state: InstructionState) -> void:
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	if _slam_tween and _slam_tween.is_valid():
		_slam_tween.kill()

	_shake_timer = 0.0
	instruction.scale = Vector2.ONE
	instruction.position.x = instruction_start_x
	instruction.modulate = Color.WHITE
	instruction.text = instructions[index]
	instruction.visible_characters = 0
	_char_progress = 0.0
	_state = next_state

func _type_current_line(delta: float) -> bool:
	var total_chars := instruction.get_total_character_count()
	var prev_chars := instruction.visible_characters
	_char_progress += chars_per_second * delta
	var shown_chars := mini(int(_char_progress), total_chars)
	instruction.visible_characters = shown_chars

	if shown_chars > prev_chars and typing_sfx:
		typing_sfx.pitch_scale = randf_range(0.3, 1.8)
		typing_sfx.play()

	return shown_chars >= total_chars

func _trigger_toddler_slam() -> void:
	_shake_timer = slam_shake_duration
	instruction.pivot_offset = instruction.size / 2.0

	if _slam_tween and _slam_tween.is_valid():
		_slam_tween.kill()

	instruction.scale = Vector2(1.4, 1.4)
	instruction.modulate = Color(1.0, 0.25, 0.25, 1.0)

	_slam_tween = create_tween().set_parallel(true)
	_slam_tween.tween_property(instruction, "scale", Vector2.ONE, 0.25)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_slam_tween.tween_property(instruction, "modulate", Color.WHITE, 0.35)

func _start_fade_out() -> void:
	_state = InstructionState.FADING_OUT
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()

	_fade_tween = create_tween()
	_fade_tween.tween_property(instruction, "modulate:a", 0.0, fade_duration)
	_fade_tween.finished.connect(_finish_forever, CONNECT_ONE_SHOT)

func _update_instruction(delta: float) -> void:
	match _state:
		InstructionState.TYPING_MOVE:
			if _type_current_line(delta):
				_state = InstructionState.WAIT_FOR_MOVE

		InstructionState.WAIT_FOR_MOVE:
			if Globals.is_moved:
				_begin_line(1, InstructionState.TYPING_SNEAK)

		InstructionState.TYPING_SNEAK:
			if _type_current_line(delta):
				_timer = 0.0
				_state = InstructionState.WAIT_AFTER_SNEAK

		InstructionState.WAIT_AFTER_SNEAK:
			_timer += delta
			if Globals.is_sneaked or _timer >= sneak_hold_time:
				_begin_line(2, InstructionState.TYPING_FINAL)

		InstructionState.TYPING_FINAL:
			if _type_current_line(delta):
				_trigger_toddler_slam()
				_timer = 0.0
				_state = InstructionState.WAIT_BEFORE_HIDE

		InstructionState.WAIT_BEFORE_HIDE:
			_timer += delta
			if _timer >= interval_delay:
				_start_fade_out()

		InstructionState.FADING_OUT:
			pass

		InstructionState.DONE:
			pass

func _finish_forever() -> void:
	_state = InstructionState.DONE
	_shake_timer = 0.0
	Globals.instructions_completed = true
	instruction.visible = false
	instruction.modulate.a = 0.0
	instruction.scale = Vector2.ONE
	instruction.position.x = instruction_start_x
	instruction.text = ""

func _update(acquired: int, total: int) -> void:
	eggs_score.text = "%s / %s" % [acquired, total]
	meter_sprite_2d.texture = cranks_level[acquired]
	if acquired > last_accquired_eggs:
		last_accquired_eggs = acquired
		_meter_shake_timer = 0.5
		
