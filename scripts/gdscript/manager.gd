extends Node
@onready var hud: CanvasLayer = get_tree().get_first_node_in_group("hud")

func _ready() -> void:
	Globals.total_eggs = get_tree().get_nodes_in_group("egg").size()

func _update_hud():
	hud.update(Globals.accquired_eggs, Globals.total_eggs)
