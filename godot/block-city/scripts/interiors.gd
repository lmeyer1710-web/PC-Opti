class_name Interiors
extends RefCounted
## The insides of the buildings, fitted out storey by storey once the structure and the outside are built and before
## the ceiling lights go in: partition walls, doors, and stair and lift cores (interior_walls.gd), then suspended
## ceilings and ductwork (interior_ceilings.gd), then furniture and fittings for what the building is used for
## (furniture.gd). Each part places its pieces only where nothing is built yet, so they never overlap the structure
## or each other, and every piece is an ordinary piece: it falls, breaks and is lit or goes dark like the rest.
##
## The plan each builder hands over describes the building in its own coordinates (its footprint centred on 0, 0, the
## street at y = 0):
##   kind     "hotel", "office", "car_park", "warehouse", "church", "apartments", "shops"
##   W, D     footprint along x and z (m)
##   wall     how thick the outer walls are (the inside starts that far in from the footprint's edge)
##   xs, zs   the column grid lines (empty where the building has none)
##   col      the size of the columns above the ground floor (0 where there are none)
##   floors   one entry a storey, from the ground up: {"y0": the floor's top, "h": clear height to the slab above,
##            "ground": true for the street-level storey}
##   beam     how deep the beams under each floor are (the clear height under them is h minus this)
##   core     Rect2 (x, z) of an existing core to keep clear of, or an empty Rect2
##   front    the side the entrance faces: "+z"

static func fit_out(b: Structure.Builder, plan: Dictionary) -> void:
	InteriorWalls.add(b, plan)
	InteriorCeilings.add(b, plan)
	Furniture.add(b, plan)
