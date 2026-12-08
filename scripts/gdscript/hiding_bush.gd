extends Area2D

@export var inside_bush_modulate := Color(0.82, 0.922, 0.82, 0.486)
@export var normal_modulate := Color(1.0, 1.0, 1.0, 1.0)
@export var rustle_on_enter := true

@onready var visual_node: CanvasItem = get_node_or_null("Sprite2D") as CanvasItem

var _occupants: Array[Node2D] = []


func _ready() -> void:
	if visual_node == null:
		visual_node = self

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node2D) -> void:
	if body == null or not body.is_in_group("player"):
		return

	if not _occupants.has(body):
		_occupants.append(body)

	_refresh_occupant_state(body)
	_update_visual_state()


func _on_body_exited(body: Node2D) -> void:
	if body == null:
		return

	_occupants.erase(body)
	_set_player_hidden(body, false)
	_update_visual_state()


func _refresh_occupant_state(player_node: Node2D) -> void:
	if not is_instance_valid(player_node):
		return
	_set_player_hidden(player_node, true)


func _set_player_hidden(player_node: Node2D, hidden: bool) -> void:
	if not is_instance_valid(player_node):
		return

	if not hidden and _is_in_any_other_bush(player_node):
		hidden = true

	if "is_in_brush" in player_node:
		player_node.set("is_in_brush", hidden)


func _is_in_any_other_bush(player_node: Node2D) -> bool:
	for bush in get_tree().get_nodes_in_group("bush"):
		if bush == self or not is_instance_valid(bush):
			continue
		if bush is Area2D and bush.overlaps_body(player_node):
			return true
	return false


func _update_visual_state() -> void:
	_occupants = _occupants.filter(func(n: Node2D) -> bool: return is_instance_valid(n))

	if visual_node != null:
		visual_node.modulate = inside_bush_modulate if not _occupants.is_empty() else normal_modulate
