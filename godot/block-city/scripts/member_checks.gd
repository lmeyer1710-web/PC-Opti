class_name MemberChecks
extends RefCounted
## What happens inside members and at their joints that a plain "weight against strength" check misses, as structural
## engineering software and progressive-collapse methods check it (docs: physics-research-members.md in the project
## files). Both structural checks use it: StructureSolver (the classic check) and FrameSolver (the C++ frame analysis),
## so a column buckles, a slab punches through and timber dents across its grain the same way in either.
##
## - Buckling: a column, stud, pile or wall fails sideways well before it crushes once it is slender: tall for its
##   thickness between the floors and beams that brace it. Each pass works out how far each one is free to bow (its
##   unbraced length, which grows as the floors framing into it fall away), its slenderness, and from that the share
##   of its crushing strength it keeps (chi, from the buckling curves of the design codes: Eurocode 3's for steel, the
##   same form with its own curve for each material) and the load at which it buckles outright (Ncr). The classic
##   check weighs what a column carries against chi times its crushing strength; the frame analysis adds the bending its
##   lean gives it, made larger as the load nears Ncr (P-delta).
## - Punching shear: a concrete slab resting on a column's head carries its weight to the column through a ring of slab
##   round the head. Past what that ring holds in shear a cone of concrete tears out and the slab drops off the column,
##   the way flat-slab buildings pancake. What the ring holds grows with the slab's depth, the column's size and the
##   slab's bars (Eurocode 2's punching formula, in game units).
## - Timber across its grain: wood is many times weaker pressed across its grain (a beam lying on a post, a plate under
##   studs) than along it (the post itself): such pieces keep GRAIN_ACROSS of their crushing strength on their top and
##   bottom faces.
## - Floors hanging as a cable: see StructureSolver (catenary), which uses can_hang() from here.
## - Damage that builds up: see PieceWorld._take_strain (fatigue), which uses fatigue_rate() from here.

## Buckling curves, by material family. lambda1: the slenderness at which a column of the material would buckle at
## exactly its crushing strength (pi times the square root of stiffness over strength, from the real material: S355
## steel 76, structural aluminium 59, timber 72; concrete and masonry with their long-term creep counted in, so lower
## than their short-term stiffness gives). alpha: how much real members fall short of a perfectly straight one (their
## crookedness, residual stresses, cracking): Eurocode 3's curve b for steel (0.34), a little less for aluminium, curve c
## for concrete (0.49), timber's 0.3 (Eurocode 5's beta_c 0.2 on its own threshold), masonry and stone far more (0.6),
## as their mortar beds open on the tension side once they bow.
const CURVE := {
	"steel": {"lambda1": 76.0, "alpha": 0.34},
	"aluminium": {"lambda1": 59.0, "alpha": 0.32},
	"concrete": {"lambda1": 70.0, "alpha": 0.49},
	"wood": {"lambda1": 72.0, "alpha": 0.3},
	"brick": {"lambda1": 60.0, "alpha": 0.6},
	"stone": {"lambda1": 70.0, "alpha": 0.6},
}
## The radius of gyration of each family's section, as a share of the piece's thickness: a solid box's is 0.289 of its
## side. Steel and aluminium pieces stand for H-sections and tubes (their density in Structure is below the metal's
## own), whose weak-axis radius is a larger share of their outline: about a third.
const GYRATION := {"steel": 0.32, "aluminium": 0.34}
const GYRATION_SOLID := 0.289
## Below this relative slenderness a member is stocky: it crushes, it does not buckle (the curves' plateau).
const LAMBDA_0 := 0.2
## A column standing free at its top (everything over it gone) bows as a flagpole does: twice its height.
const K_FREE := 2.0
## Braced at both ends by floors or beams: its own height between them.
const K_BRACED := 1.0
## How close to its top or foot (m) a floor or beam framing into its side must be to brace it there.
const BRACE_REACH := 0.9

## The members that can buckle: what carries weight straight down and is tall for its thickness.
const COMPRESSION := ["column", "stud", "pile", "bearing_wall", "shear_wall", "retaining_wall"]
## The members that brace a column or wall where they frame into its side: floors, beams and roofs. (Braces are the
## materials worker's own buckling members; they brace too.)
const BRACING := ["deck", "beam", "girder", "joist", "transfer", "raft", "grade_beam", "rafter", "purlin", "ridge", "brace"]

## Timber pressed across its grain keeps this share of its crushing strength (Eurocode 5: about 2.5 MPa across against
## 21 MPa along the grain, raised by its bearing factor where the load spreads in the wood).
const GRAIN_ACROSS := 0.35

## Punching shear: tonnes per square metre that the ring of slab round a column's head holds in shear, for a slab
## reinforced as usual (Members.REBAR deck, 0.8 per cent). A real one holds about 1 MPa for 30 MPa concrete (Eurocode
## 2's 0.18 k (100 rho fck)^(1/3)), a thirtieth of what it holds pressed, which in game units would be 60. The game's
## floors carry no people, furniture load or screed of their own (the furniture's weight goes to the structure under
## it, but nothing like the 2.5 to 5 kN/m2 a floor is designed for), so the ring is sized against their lighter
## weight at half that: an untouched slab then works at about a third of it, as a real one does at its design load,
## and a floor landing on it from above punches it.
const PUNCH_STRESS := 30.0
## The ring is taken this share of the slab's depth out from the column's face (ACI 318: half the effective depth),
## and the effective depth is this share of the slab's thickness (to the bars, under their cover).
const PUNCH_OUT := 0.5
const PUNCH_DEPTH := 0.85


static func family_of(m: String) -> String:
	return Structure.family(m)


## The share of its crushing strength a member keeps against buckling at relative slenderness lb (its slenderness over
## lambda1): Eurocode 3's chi = 1 / (phi + sqrt(phi^2 - lb^2)), phi = (1 + alpha (lb - 0.2) + lb^2) / 2. 1 below 0.2.
static func chi(lb: float, fam: String) -> float:
	if lb <= LAMBDA_0:
		return 1.0
	var alpha: float = CURVE.get(fam, CURVE.concrete).alpha
	var phi := 0.5 * (1.0 + alpha * (lb - LAMBDA_0) + lb * lb)
	return clampf(1.0 / (phi + sqrt(maxf(phi * phi - lb * lb, 0.0))), 0.0, 1.0)


## Relative slenderness: effective length over radius of gyration, over the family's lambda1.
static func rel_slenderness(eff_len: float, thick: float, fam: String) -> float:
	var r: float = GYRATION.get(fam, GYRATION_SOLID) * maxf(thick, 0.01)
	return eff_len / r / float(CURVE.get(fam, CURVE.concrete).lambda1)


## The load at which it buckles outright (Euler), in the game's own strength units: its crushing load over lb squared
## (lb^2 is exactly crushing load over Euler load).
static func euler_load(crush_load: float, lb: float) -> float:
	return crush_load / maxf(lb * lb, 1e-6)


## Whether a family has a buckling curve at all (glass, plaster, ceiling tiles and the like carry nothing to buckle).
static func buckles(fam: String) -> bool:
	return CURVE.has(fam)


## What the ring of slab round a column's head holds (tonnes) before the slab punches through: PUNCH_STRESS over the
## ring's perimeter times the slab's effective depth, more for more bars (as the cube root of the bar share) and less
## for a deep slab (Eurocode 2's size factor k = 1 + sqrt(0.2 / d), at most 2, against a 0.2 m slab's 2.0).
static func punch_capacity(slab_thick: float, col_x: float, col_z: float, rebar: float) -> float:
	var d := maxf(slab_thick * PUNCH_DEPTH, 0.05)
	var out := PUNCH_OUT * d * 2.0
	var perim := 2.0 * (col_x + out) + 2.0 * (col_z + out)
	var r := rebar if rebar > 0.0 else Members.REBAR.deck
	var bars := pow(clampf(r / Members.REBAR.deck, 0.25, 3.0), 1.0 / 3.0)
	var k := minf(1.0 + sqrt(0.2 / d), 2.0) / 2.0
	return PUNCH_STRESS * bars * k * perim * d


## How quickly damage builds up in a member worked near its limit, by how it gives: plain concrete, masonry and glass
## crack and lose strength fastest, timber splits, reinforced concrete hangs on its bars, steel yields with the least
## loss each time (low-cycle fatigue, as the damage indices of seismic engineering count it: Park and Ang's sum of the
## worst excursion and the energy of every cycle).
const FATIGUE := {"steel": 0.22, "rebar": 0.4, "wood": 0.5, "brittle": 0.7}

static func fatigue_rate(mat: String, rebar: float) -> float:
	var fam := family_of(mat)
	if fam == "steel" or fam == "aluminium":
		return FATIGUE.steel
	if rebar > 0.0:
		return FATIGUE.rebar
	if fam == "wood":
		return FATIGUE.wood
	return FATIGUE.brittle


## Floors that can hang as a cable once the column under them has gone: concrete members with bars running through
## them, and steel. Plain concrete, masonry and timber can't: they crack through, or their joints pull apart.
## What a hanging floor's material holds pulled apart (t per m2), where its connection gives no figure (cast concrete,
## continuous steel): concrete through its bars at the usual share (about 0.8 per cent of bar at 500 MPa against the
## concrete's 30 MPa crush), steel and aluminium themselves (the frame check's tension figures).
const HANG_TENSION := {"concrete": 260.0, "steel": 6000.0, "aluminium": 2500.0}

const HANGING_ROLES := ["deck", "beam", "girder", "joist", "transfer"]

static func can_hang(p: Structure.Piece) -> bool:
	if not p.role in HANGING_ROLES:
		return false
	var fam := family_of(p.mat)
	if fam == "steel" or fam == "aluminium":
		return true
	return fam == "concrete" and p.rebar > 0.0
