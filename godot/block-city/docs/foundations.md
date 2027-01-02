# Ground and foundations

Every map stands on one site (`scripts/ground.gd`), a column of layers typical of somewhere real. The classic block
stands on dense sand and gravel over rock; a seeded map draws its site from a generator of its own, so the rest of the
map is as it always was.

| Site | Layers (from the street down) | Water table | Footing on it (2.6 m pad at 0.8 m) |
| --- | --- | --- | --- |
| Shallow bedrock | made ground, weathered limestone from 0.8 m, limestone from 2 m | 8 m | ~300 t/m² |
| Dense sand and gravel over rock | made ground, dense sand and gravel to 13 m, sandstone | 4.5 m | ~260 t/m² |
| Loose river sand | made ground, loose sand to 9 m, dense sand to 24 m, sandstone | 1.8 m | ~55 t/m² |
| Soft estuarine clay | made ground to 1.5 m, soft clay (cu 15→40 kPa) to 16 m, stiff clay to 32 m, mudstone | 1 m | ~22 t/m² |
| Made ground over stiff clay | rubble fill to 4 m, stiff clay to 21 m, mudstone | 3 m | ~23 t/m² (fill) |

The figures come from the usual textbook methods with typical values from public references: bearing capacity by
Terzaghi, Meyerhof and Skempton (fill keeps half, rock its presumptive value); pile shaft friction by the alpha method in
clay and the beta method in sand, end bearing 9 cu in clay, Nq σ' in sand (capped), and a rock socket's own end bearing
and side friction; at-rest earth pressure (Jaky's K0 in sand, about 0.55 to 0.65 in clay, almost nothing in rock) with a
10 kPa street surcharge and full water pressure below the water table.

## Which foundation

`Ground.choose` picks what an engineer would for the site, the building's storeys and its basement:

- **Spread footings and strips** where the ground is strong near the surface (rock; dense sand up to 11 storeys; low
  buildings elsewhere).
- **Pile groups under pile caps** in loose sand (4 storeys and up), soft clay and made ground (3 and up), and under tall
  buildings on dense sand. **Caissons** (one large drilled shaft to rock per column) under the towers on sand.
- Under a basement, a **raft bearing on rock** (bedrock, and a one-level basement on dense sand), else a **raft on
  piles**: two by two under every column and one under any raft cell between, down to rock.

`Foundations.adapt` turns each building's footings into what its site calls for once it is built, and
`Foundations.basement` lays the raft. The map's `ground` and each building's `foundation` are in the map dictionary.

## How they carry load and give way

- **Piles under a basement are real pieces.** The raft on piles is not grounded: both the classic check and the frame
  analysis carry the basement's columns down through the raft into each pile, and the pile into the ground at its toe.
  `Soil` compares each pile's load (less the water's lift on the raft) with what its ground holds: past 60% it settles,
  at 100% it plunges in; pulled past what its shaft holds it comes out. A pile the check crushes gives way the same way.
  A pile that gives way stays where it is (`PieceWorld.sink`), drawn lower, and holds nothing more: the raft reaches to
  its neighbours' piles, or sinks too, and the columns on it come down.
- **Street-level pile caps** keep their columns standing on the street (so toppling is as it was tuned), and `Soil`
  works each cap as a rigid cap on its pile group: the load shared by the piles' positions about the load's centre. The
  groups are designed at build time from the load on each cap (factor of safety 2.5 on the ground). A pile pushed or
  pulled past what it holds goes; the cap tilts onto the rest; when they can't hold it, or the load's centre falls
  outside them, the cap goes and its columns lose their seat.
- **Footings** settle and punch in under `OuterLoads` (loads.gd). Each is sized for its ground (a factor of safety of
  three on bearing), so stronger ground only means a smaller footing; ground too weak for footings gets piles.
- **Basement walls** feel the earth and the water. Each spans between the floors that prop it; with the floor above
  gone it stands up from the one below. Past 60% of its bending strength it cracks; at 100% it caves into the pit. In
  soft clay a two-level basement's walls go once their floors do; on rock they stand.

## Seeing it

K (or View > Ground cutaway) lifts the street off and draws the site's layers, the water table and the street-level
pile groups, so the footings, pile caps, piles and basements show. `--cutaway` does the same for captures, and
`--shot foundations` puts the camera under the street beside the building.

## Cost

Soil looks at the ground five times a second: a few hundred piles, caps and wall panels, well under a millisecond on
a desktop CPU (estimate; the cloud machine has no GPU and these timings come from the checks). The frame analysis has
more to solve under a basement on piles: each pile is a member split into up to eight segments, so a two-level
basement adds a few thousand unknowns to that building's solve.
