class_name Placeables
## Everything the player can place, as one list the inventory is built from. Each item is a dictionary:
##   id        unique, "<source>:<key>" (for example "charge:cutter")
##   source    where the item comes from and what placing it does ("charge" for now)
##   category  the heading it is listed under in the inventory
##   key       the item's key in its source (a charge kind in Charges.KINDS)
##   name      its short name
##   about     what it does, in a line
##   facts     its numbers in game terms (reach, throw, what it is best and worst against)
##   icon      the symbol PlaceableIcon draws for it
##
## Today every placeable item is a charge kind, read straight from Charges.KINDS, so a new kind shows up by itself.
## Another kind of item is added by giving it a source: a function here that lists its items, a branch in active()
## and choose() that reads and sets what a click places, and a branch in main.gd that places it.

const SOURCES := ["charge"]


## Every placeable item, grouped by category in the order the inventory shows them.
static func items() -> Array:
	var out: Array = []
	for src in SOURCES:
		match src:
			"charge": out.append_array(_charges())
	return out


## The categories, in order, each with its items: [[category, [item, ...]], ...].
static func by_category() -> Array:
	var out: Array = []
	var seen := {}
	for it in items():
		if not seen.has(it.category):
			seen[it.category] = out.size()
			out.append([it.category, []])
		out[seen[it.category]][1].append(it)
	return out


static func find(id: String) -> Dictionary:
	for it in items():
		if it.id == id:
			return it
	return {}


## The id of the item a click places now.
static func active(rig: Charges) -> String:
	return "charge:" + rig.kind


## Makes an item the one a click places. Returns false for an id that names nothing.
static func choose(id: String, rig: Charges) -> bool:
	var it := find(id)
	if it.is_empty():
		return false
	match it.source:
		"charge":
			rig.select_kind(it.key)
			return true
	return false


static func _charges() -> Array:
	var out: Array = []
	for k in Charges.KINDS:
		var info: Dictionary = Charges.KINDS[k]
		out.append({
			"id": "charge:" + k,
			"source": "charge",
			"category": "Charges",
			"key": k,
			"name": short_name(k),
			"about": str(info.get("about", "")),
			"facts": facts(info),
			"icon": str(info.get("icon", "burst")),
		})
	return out


## A kind's name without the note in brackets after it.
static func short_name(k: String) -> String:
	return str(Charges.KINDS.get(k, {}).get("label", k.capitalize())).get_slice(" (", 0)


## What a kind's numbers mean in play, in one line: how far it reaches and how hard it throws next to a standard
## charge, whether it breaks more than it throws or the other way round, and the materials it does best and worst on.
static func facts(info: Dictionary) -> String:
	var parts: Array[String] = []
	var power: float = info.get("power", 1.0)
	var throw: float = info.get("throw", 1.0)
	parts.append("Reach %s" % _times(power))
	parts.append("throw %s" % _times(throw))
	if info.has("note"):
		parts.append(str(info.note))
	elif throw < power * 0.9:
		parts.append("breaks more than it throws")
	elif throw > power * 1.1:
		parts.append("throws more than it breaks")
	var best: Dictionary = info.get("best", {})
	var strong: Array[String] = []
	var weak: Array[String] = []
	for m in best:
		if best[m] > 1.0:
			strong.append(m)
		elif best[m] < 1.0:
			weak.append(m)
	if strong.is_empty() and weak.is_empty():
		parts.append("the same on every material")
	if not strong.is_empty():
		parts.append("best on " + " and ".join(strong))
	if not weak.is_empty():
		parts.append("weaker on " + " and ".join(weak))
	return ", ".join(parts) + "."


static func _times(v: float) -> String:
	return ("%.1f" % v).trim_suffix(".0") + "×"
