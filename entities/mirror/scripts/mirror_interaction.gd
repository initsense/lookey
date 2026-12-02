extends Node3D
## Remembers whether this mirror's glass is currently on the player's screen.
## The node stays in the scene so mirror bodies can still be told apart from other colliders.


## True while this mirror's bounding box is on the player's screen.
var is_mirror_visible: bool = false


func _on_mirror_notifier_screen_entered() -> void:
	is_mirror_visible = true


func _on_mirror_notifier_screen_exited() -> void:
	is_mirror_visible = false
