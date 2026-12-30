class_name ResIcons
## Resource names as the evolution screens word them.

const NAME := {"sugar": "Sugar", "fungus": "Fungus", "amber": "Amber", "iron": "Iron", "fiber": "Root fiber",
	"clay": "Clay", "dirt": "Dirt", "stone": "Stone"}

static func label(id: String) -> String:
	return NAME.get(id, id.capitalize())
