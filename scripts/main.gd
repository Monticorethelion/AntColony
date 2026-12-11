extends Node2D
## Main game scene. Composes the pieces; each piece lives in its own folder.

@onready var view: WorldView = $WorldView
@onready var cam: CameraRig = $Camera

func _ready() -> void:
	Game.world = WorldGen.generate()
	view.setup(Game.world)
	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -300, Game.world.width * ts, Game.world.height * ts + 300)
	cam.set_zoom_level(1.0)
	cam.position = WorldData.cell_to_pos(Game.nest_cell)
	cam.clamp_to_bounds()
