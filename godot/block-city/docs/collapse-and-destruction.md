# Block City: realistic collapse and destruction, the plan

How to push Block City's physics and graphics further towards a believable progressive collapse while staying in
Godot 4.8 and Jolt through `PhysicsServer3D`. It builds on what is there: the load-flow check in `solver.gd`
(`StructureSolver`), settle-and-harden and falling sections in `pieces.gd` (`PieceWorld`), jagged chunks in
`fragments.gd`, effects in `fx.gd` and the cables in `cables.gd`. Every item ends in a test that can be run headless.

Blasts here are game mechanics: a pressure that falls off with distance and is shadowed by solid pieces, impulses,
damage and chain reactions. Nothing in this project models real explosives or real demolition methods.

All timings below come from the whole-block test (`godot --headless --path godot/block-city -- --bench`: 152 charges,
one at the foot of every bearing piece on the ground, all set off at once) on a cloud computer with 4 cores and no
graphics card. They show where the time goes and whether a change helps. They are not numbers for a gaming PC.

## What the measurements say

| | Start of round 2 | End of round 3 |
|---|---|---|
| Worst frame (152 charges at once) | 4,086 ms | 136–155 ms |
| 95th-percentile frame during the collapse | 102 ms | 66–76 ms |
| Frames over 50 ms | 97 | 59–69 |
| Game time until everything is still | 17.5 s | 14–17 s |

- **The blast-frame stall** was not physics. Every charge built its own shadow-casting light and its own fog volume
  with a freshly generated 48³ noise texture (about 23 ms each), and every charge scanned all 4,362 pieces. Charges
  close together now share one flash and one dust cloud (`Fx.charges`), only the three biggest flashes cast shadows,
  the cloud textures are made once at start-up, and a blast looks pieces up in a 4 m grid (`PieceWorld._near`).
- **The collapse frames are bound by the main thread, not by Jolt's solver.** A profile of the collapse shows the main
  thread busy 75% of the time and Jolt's four worker threads about 26% each. Cutting Jolt's velocity steps from 10 to
  6, or making bodies sleep sooner, changed nothing measurable. Switching off contact reports cut the 95th-percentile
  frame from 102 ms to 77 ms: collecting contacts for every moving body is the biggest single cost in Godot's Jolt
  bridge. GDScript loops that query every moving body every physics step (knocks, chunk settling, drawing) are about
  a third of the main thread.
- **The structural check is cheap**: under 3 ms a run on its worker thread for a whole building.

## 1. Collapse and debris: changes to the solver and the pieces

### 1.1 Damage instead of pass or fail

Today a piece either stands or falls. `_support_pass` already works out, for every piece, the load it carries
against its crushing strength (`carried / crush`) and the bending at each sideways joint (`part * lever * 0.5 /
hold`). Keep those ratios instead of throwing them away:

- `StructureSolver.util: PackedFloat32Array`, the highest ratio a piece reached in the last run (0 = idle,
  1 = at its limit). Written in pass 2 and 3 at no extra cost.
- `PieceWorld.damage: PackedFloat32Array`, what a piece has taken and keeps: blast pressure, hard knocks, and
  creep from standing overloaded. A piece's real strength is `strength * (1 - damage)`, passed to the solver with the
  still mask.
- A piece fails when `util > 1` for long enough, not at once (1.3). Between 0.7 and 1 it shows cracks (3.1) and, if
  it is a slab, sags (1.4).

Test: `tests/check_structure.gd` gets a case that damages the hotel's front columns to 0.6 without removing them and
checks that nothing falls, then to 0.95 and checks that the floors above start to go.

### 1.2 Joints that tear

Neighbours are faces that touch (`Structure.connect_pieces`). Give each face a strength that can be used up:
`joint_hp: PackedFloat32Array` parallel to the solver's `nb` list, from the face area and the weaker material.
Bending above the limit, a blast, or a hard knock takes hit points off. A joint at zero no longer carries load in
`_support_pass` (skip the edge). This lets a wall tear away from a slab or a slab tear along a line of columns
without either piece being destroyed, and it tells `_make_cluster` where the hinge is: along the joints that still
hold, not at the average of every contact as now.

Cost: one float per face (about 30,000 faces in the block), read in the same loops as now.

### 1.3 Collapse that spreads over time

When a column goes, the floor above should not drop in the same physics step. Real structures shed load onto their
neighbours, sag, and then go one after another. In `_fall`:

- Pieces that lost every way to the ground (pass 1) go at once, as now.
- Pieces that are only overloaded (pass 2 and 3) get a delay of about `0.15 s / (util - 1)`, capped at 2 s, and are
  checked again when it runs out. Just over the limit waits; far over goes almost at once.
- Weight arriving from above when a falling section lands (1.5) counts double for a short while, the way a sudden load
  hits harder than the same load set down gently.

This spreads the collapse storey by storey and, as a side effect, spreads its cost over many frames instead of one.

Test: the bench logs how many pieces start falling in each second after the blast. Today almost everything goes
in the first half second; afterwards it should spread over several seconds.

### 1.4 Slabs that sag and bend

`_make_cluster` already hinges a falling run off the edge that still holds (`HINGE_BREAK`). Next step, before
anything breaks:

- A slab bay whose joints are between 0.7 and 1 of their limit is drawn sagging: its pieces are moved down in the
  multimesh by a curve that is zero at the supports and deepest in the middle (a parabola over the bay, a few cm up to
  about 20 cm). Drawing only: the bodies stay put, so there is no physics cost and no jitter.
- When it does fail, a bay longer than about 6 m is cut into two or three sections along its length joined by
  `PhysicsServer3D.joint_make_generic_6dof` with a small angular limit and soft angular springs, so it folds in the
  middle as it comes down instead of dropping as one stiff plate. A joint tears (is freed) past about 15 degrees,
  the way the hinge does now.

Test: one bay of the garage with its middle column removed; check headless that the mid-span sag drawn is larger
than at the supports, and that the section falls in two or more parts.

### 1.5 Floors that bring down the floors below

A section landing on a still slab already frees pieces it hits hard (`_step_clusters`). Feed its momentum into the
structure as well: `extra_load[j] += cluster_mass * landing_speed * k` for the still pieces it lands on, consumed in
the next structural check. If the floor below can't take it, it goes too: a storey-by-storey pancake with nothing
scripted.

### 1.6 Each material breaks its own way

| Material | How it fails | Where |
|---|---|---|
| Concrete, brick, stone | Crushing (`carried > crush`) spalls: the piece is replaced by 2–4 chunks from `fragments.gd` plus dust, as smashing does now. Brick walls part along the courses (they are already one piece per brick run). Concrete keeps a little strength when damaged (its bars), brick and stone none. | `pieces.gd` `_fall`, `fragments.gd` |
| Steel | Yields instead of snapping. Past its bending limit a beam or column is split into two bodies at the middle joined by a hinge with friction (a plastic hinge), so it folds and stays in one piece. A column under too much load bends sideways (buckles) the same way. Steel hitting steel or concrete hard throws sparks (reuse `cables.gd`'s arc particles). | new `_yield(i)` in `pieces.gd` |
| Glass | Cracks first, then shatters. Below the shatter pressure it takes damage and shows a crack pattern (3.1); past it, it bursts into shards as now. | `blast`, glass shader |
| Wood | Breaks across the grain into long splinters (a second set of chunk shapes in `fragments.gd`, stretched along one axis). Near a flash it chars (darker, rougher in the shader). Real fire is costly and is left as an option: a few small emitters on charred wood, capped at 8 at once. | `fragments.gd`, piece shader |

### 1.7 Blast loading as game physics

`PieceWorld.blast` today has three rings: destroyed, thrown, glass shattered. Replace them with one pressure:

- `p(d) = P0 * power / (1 + (d / r0)^2)` with `d` the distance from the charge to the nearest point of the piece.
- Shadowing: pieces behind a solid piece get much less. One ray per candidate from the charge to the piece centre
  against still pieces, capped at about 150 rays a charge; beyond the cap, assume open.
- The impulse on a piece is `p * face_area_towards_the_charge`, through its centre of mass with a little spin, and
  its damage rises by `p / strength`. Over 1 it is destroyed (chunks and dust), over 0.5 it is freed, below that it
  just keeps the damage, so the next charge or the weight above finishes it.
- Chunks thrown out (`fragments.smash`) carry their momentum into what they hit through the knock check, so debris
  from one charge damages and frees pieces further out: secondary impulses with nothing scripted.
- Charge kinds in the game are defined only by these numbers: `P0`, `r0`, and which material their pressure works
  best on.

Test: two charges on either side of a column wall: pieces on the far side of the wall get less damage than those in
the open at the same distance.

### 1.8 Rubble that settles without jitter or growing cost

Settle-and-harden exists (`_settle`, `_harden`, `_wake`). Three additions:

- **Merge still rubble.** Hardened pieces and still chunks in the same 3 m cell are moved into one static body with
  one shape each (a compound). Hundreds of bodies instead of thousands; what is drawn does not change. A blast or a
  hard knock nearby splits the cell back into separate bodies before waking the one hit.
- **Only report contacts while it matters.** A body slower than 1 m/s can't knock anything loose (`IMPACT_K` times
  the softest `safe_impact` is 1.6 m/s), so it doesn't need contact reports. `_settle` turns reporting on and off
  every quarter second by speed.
- **Look at moving bodies less often.** Knocks and chunk settling are checked for half the bodies on even steps and
  half on odd ones: 30 checks a second is plenty to catch a hard hit.

### 1.9 Keeping the structural check fast

- Only the building that changed is checked (`dirty`), already. Narrow it further to the connected region above and
  around what was removed: a breadth-first search from the removed pieces' neighbours, upwards and sideways, marks the
  pieces whose way to the ground may have changed; pass 1 starts from the grounded pieces but only settles marked
  ones.
- The heap and arrays are already flat. If one building's check ever goes over about 5 ms, the same code as a small
  C++ GDExtension would be 20–50 times faster; GDScript is fine at today's 1–3 ms.
- The sort in pass 2 (`seq.sort_custom` with a lambda) is the slowest part of a run. Sorting once at build time by
  height and re-sorting only when `best` changes enough would remove most of it.

## 2. Jolt settings and body management

- Keep `velocity_steps` at 10 and `position_steps` at 2: fewer made no measurable difference here and stacks hold
  better with 10.
- Contact reports (`body_set_max_contacts_reported`) on fast bodies only (1.8).
- Continuous collision only for small pieces that are actually fast: switch it on when a piece under 0.25 m moves
  faster than about 8 m/s and off when it slows, instead of for every small piece for its whole fall.
- Mass ratios clamped (already 0.25–10 for pieces, 2–40 for sections). Keep chunks within the same range as the
  pieces they rest on.
- No restitution (already). Angular damping 0.15 while falling, raised to about 1.0 once a piece is slow, which kills
  the rocking that keeps rubble awake.
- Shapes shrunk by 3 mm (already) so pieces that start touching don't push each other apart.
- `max_physics_steps_per_frame` 4 means a slow frame runs up to four steps in the next one and gets slower still.
  At 2, a very heavy moment plays in slight slow motion instead of stuttering. Worth trying once the main thread is
  lighter.
- Budgets: `AWAKE_BUDGET` 2,200 rigid pieces and `Fragments.MAX_ALIVE` 1,200 chunks. Chunk shapes are convex hulls,
  dearer than boxes; under 0.15 m a chunk should be dust, not a body.

## 3. Graphics and effects

### 3.1 Damage you can see before a piece fails

The piece shader (`shaders/piece.gdshader`) gets each piece's colour (`COLOR`) and its custom data
(`INSTANCE_CUSTOM`: original position for the box mapping, and a glow amount for lit windows). The colour's alpha
is unused: put damage there (0–1).

- Cracks: a crack mask painted with the other textures (`tools/paint_textures.ts`), shown above 0.3 damage, wider
  and darker as damage rises, with the normal map bent along the cracks.
- Concrete above 0.7 shows spalled patches with darker aggregate and a hint of rusty bar.
- Brick shows open mortar joints, stone chipped corners, wood charred (darker, rougher), glass a radial crack
  pattern from the side the hit came from.
- Broken faces: chunks get the material's broken-surface variant (no paint layer, rougher, a little darker).

Cost: one texture read and a few instructions per pixel. Safe on mid-range cards.

### 3.2 Dust and smoke that react to the collapse

- A dust cloud where a falling section lands, sized by its mass and speed, from the shared noise textures (no new
  textures at run time), capped with the blast clouds (`Fx.MAX_CLOUDS`).
- Clouds pushed outwards and along the street by falling mass (move the volume's centre away from the impact for a
  second or two), then drifting with a light wind.
- Dust particles collide with a height field of the rubble (`GPUParticlesCollisionHeightField3D` updated every
  second near the collapse) instead of the flat ground box, so they roll over the piles.

### 3.3 Sparks, shards and small debris

- Sparks: steel impacts and torn cables (`cables.gd` already arcs and flashes).
- Glass shards: already particles with collision; add sun glints with a high specular and a short flicker.
- Small debris below 0.15 m: particles only (`fx.chips`), never bodies.

### 3.4 Debris that looks solid and lit

- Chunks cast shadows (multimesh shadows on) and get ambient occlusion and bounced light (SSAO, SSIL) like the pieces.
- A sharp contact shadow under each moving chunk would cost a lot; SSAO covers it at no extra cost.

### 3.5 Light and air

- SDFGI (light bouncing round the block) with G: keep cascades at 4 and use the half-resolution option on mid-range
  cards.
- Volumetric fog lit by the sun with the dust volumes in it: `volume_size` 160 and `volume_depth` 96 are heavy. On
  mid-range cards 96 and 64 look almost the same.
- Blast flashes: grouped, three with shadows at most (done this round).
- Height fog in the street to soften the far side of the block.

## 4. Performance risks and how to keep them in hand

| Risk | Why it costs | What keeps it in hand |
|---|---|---|
| Many lights in one frame | Each shadow-casting omni light draws the scene six times | Grouped flashes, 3 with shadows, 16 at most (done) |
| Fog volumes | Each one adds to every froxel it covers | 20 at most, removed after 45 s (done) |
| Contact reports | Collected on the main thread for every body that has them | Only fast bodies (next) |
| GDScript loops over all moving bodies | Thousands of server calls every step | Half the bodies per step, merged static rubble (next) |
| Thousands of static rubble bodies | Broadphase size and memory | Merge by cell (next) |
| Convex chunks | Dearer collisions than boxes | Cap 1,200, dust under 0.15 m |
| Structural check | Grows with building size | Worker thread (done), narrower region, C++ if over 5 ms |
| SDFGI and volumetric fog | Big on mid-range cards | G turns them off; lower settings listed above |

## Done so far (rounds 2 to 5)

- 1.1 damage and strain: `StructureSolver.util`, `PieceWorld.damage`, cracks in the piece shader, weaker damaged pieces.
- 1.3 delayed failure of overloaded pieces (`pending`, `OVER_DELAY`), with dust and grit as they crack.
- 1.4 sag drawn from strain; falling floor sections joined by folding hinges (`_link_sections`).
- 1.5 impact load from landing sections (`impact_load`).
- 1.6 steel plastic hinges (`_yield`), wood splinters, glass that cracks before it shatters.
- 1.7 shelter from solid pieces (`_sheltered`); charge kinds by reach, throw and best material (`charges.gd`).
- 1.8 slow rubble clumps, contacts only on fast pieces, fast-list knock checks, cheaper chunks.
- 3.2 landing clouds that drift, lingering haze; grouped blast flashes; live wiring that sparks while on the grid.
- Charge panel (Tab): groups, delays, spacing.
- Round 4: flying debris cracks and frees what it hits (`Fragments.HIT_SPEED`, `PieceWorld.debris_hit`); burning wood;
  steel sparks; hydrants; motion drawn between physics steps (`_smooth`); the dust height field redrawn while things
  break.
- Round 5: two catch-up physics steps at most (`max_physics_steps_per_frame`); torn conduit drapes (`Cables._drape`);
  dust trails, camera shake, dust decals; rebar in concrete chunks; torn joints (1.2, `PieceWorld.torn`); slow motion.
- Tried and dropped: running physics on its own thread (`physics/3d/run_on_separate_thread`) stalls, because the
  scripts read body states outside the physics step; it would need every read moved into `_physics_process`.

## 5. Next steps, each one small and testable

1. Contact reports only on fast bodies; knock and chunk checks on alternate steps. Test: the bench's 95th-percentile
   frame drops and the destroyed count stays about the same.
2. Merge still rubble by cell, split on wake. Test: body count after settling (printed by the bench) falls from
   thousands to hundreds; frame time after settling.
3. `util` and `damage` arrays out of the solver; cracks in the shader above 0.3. Test: the new structure case, and a
   render of a damaged column.
4. Delayed failure for overloaded pieces (1.3). Test: pieces freed per second spread out over time in the bench log.
5. Sagging slab bays (drawing only), then folding sections with 6DOF joints. Test: the garage bay case.
6. Pressure-based blast with shadowing and damage (1.7). Test: the wall-shadow case.
7. Steel plastic hinges. Test: a crane or tower steel member bends and stays in one piece.
8. Charge placement panel in game: place, group, stagger, set delays and charge kind. Test: a scripted group with
   delays goes off in order (logged).

## 6. Lessons from real demolitions (Dec 27)

Written accounts of filmed building implosions, and OSHA's demolition standards (29 CFR 1926 Subpart T), set against
the hotel demolition renders (block-city-godot/real-vs-game/hotel-vs-real.jpg). Only what can be seen is used here;
charges in the game stay fictional, defined by their effect.

**What real collapses look like, and where the game stands**

| | Real collapses | The game today |
|---|---|---|
| Start | The whole building above the failed floors starts down within about a second, often with a slight kink | The base goes, then everything above stands still for a second or more |
| Fall | The upper building drops mostly in one piece and breaks up where it lands; a building the hotel's size is down 3 to 5 s after it starts moving | Upper floors stay up and come apart in mid-air; the fall takes 8 s or more |
| Base | Quick flashes, sharp grey puffs, windows bursting; little or no fire | Orange fireballs along the base |
| Dust | Pale tan, lit by the sun; swallows the building from the bottom up, rolls out along the streets, rises to about the building's height, lingers for minutes | A dark column at first; closer to real once it spreads |
| Rubble | A compact pile inside the footprint, about a quarter of the building's height, layered slabs, mostly small and medium pieces, little thrown far | Not yet checked after the dust clears |

**Design: realistic behaviour wherever the charges go.** It's a game: the player won't place charges the way a
professional crew would. So none of this may be scripted. The physics has to give the real pattern when the supports
of a whole floor go at once, and believable partial results when they don't:

- **Falling as a block.** When every support under part of the building fails, the part above becomes one falling
  body (as falling floors already do), not hundreds of pieces each waiting out its own failure delay. It breaks up
  where it lands, by the impact load it delivers, so the breaking moves up the building as it comes down.
- **Shorter hesitation once things move.** The overload delay is there so a briefly overloaded piece can hold;
  once the structure below is moving, the pieces above should give at once.
- **Sloppy placement.** If only one side's supports go, the block above rotates about what still stands and leans or
  topples that way. If a core survives, floors can hang from it, part-collapsed. If too little goes, the building
  cracks and settles and stays up. These follow from the solver's load paths and the folding links; they need test
  cases, not special code.
- **Dust.** Brighter and lit (higher albedo, lower density at the core so light gets in), rising from the bottom of the
  fall and driven outward along the ground by the landing mass, which the collapse surge already starts.
- **Base effects.** Brief flashes and grey puffs instead of fireballs, with the glass bursting first.
- **Rubble.** Check the final pile against a quarter of the building's height inside its footprint, and tune impact
  breakup and chunk sizes until it comes out that way.

**Optional, later: gameplay from how real sites work** (from OSHA's standards: survey first, remove glass, shut off and
cap utilities, clear hazardous materials, keep a debris zone, otherwise demolish from the top down):

- A preparation step before setting charges: strip the glass and cut the power. Unprepared buildings throw more
  glass and leave live wires sparking in the rubble (as they do now); prepared ones come down cleaner.
- A debris zone marked on the ground from the building's height, with the result showing how much landed outside it.
- A top-down mode with machinery instead of charges, floor by floor, rubble sent down a chute.

These wait for a go-ahead; none of them is built.

## 7. Real structure, exterior detail, textures and how materials break (Dec 27)

Done in round 6 on Louis's word ("the buildings should have a realistic setup structurally ... but also added
details to the exteriors"; the textures repeat too often).

**Structure in the load paths.** Every column and wall now stands on a concrete footing below the street (bolted:
the ground holds it), and every floor sits on beams: in the hotel along the middle line between the inner columns
and across to the front and back walls; in the car park down-stand ribs along every row of columns; in the office
tower a raft under the core. The solver sees all of it, so weight goes slab, beam, column, footing, and cutting a
column drops the beams that framed into it. The warehouse keeps its timber roof beams and boards (they are its
joists and decking).

**Exterior detail, as pieces that fall with the building:** stone bases on the shop-front columns, a painted fascia
over the shop windows, cast-stone bands at every floor and a deep cornice, stone sills and painted window frames,
coping on the parapet, a stair house, air-conditioning units and a water tank on the hotel roof; steel fins on the
tower's column lines and plant on its roof; a stone base course, sills and a painted eaves board on the warehouse.
Trim hangs off the face it touches, so it must never sit under anything: window frames stop short of their lintels
(a frame that touched one carried the wall above and was crushed at load). tests/check_structure.gd now fails if
anything comes loose or is overloaded on an untouched block, and tests/check_overlap.gd if any two pieces overlap.
The block went from 4362 pieces to 5004 (+15%).

**Textures.** The roughness file now packs four maps: metalness (red), roughness (green), occlusion (blue) and
height (alpha). The piece shader uses them for a metal map on steel (bare metal only where paint is chipped or
scratched) and parallax on brick, stone and paving, and breaks up the repeat with a second copy of the texture on
concrete and stone, broad light and dark patches, a slight colour and weathering difference per building, dirt
splashed up the bottom of walls, rain streaks and dust on ledges.

**Concrete and brick now break differently.** Brick cracks in steps along the mortar and comes apart into bricks
and small clusters (near-square chunks, more of them); concrete cracks across, breaks into slabs that keep their bars
and spalls thin flakes without them. Chunk weight now comes from the material's density and the chunk's size, so a
concrete slab hits harder than a wood splinter of the same size.

**Frame-rate cost**, roughly, most to least (measured on the cloud machine without a GPU; to check on the 3080):
- The extra pieces: still pieces cost little, but a collapse frees up to 15% more bodies at the peak.
- Brick breaking into up to 6 chunks instead of 4: more bodies right after a blast, within the existing cap on
  chunks per physics step.
- Parallax and the second texture copy: one to three more texture reads on the surfaces that use them, faded out
  with distance.
- Weathering and colour variation: a few noise lookups per pixel; small.

**Next, if wanted:** balconies and storefront awnings; varied facades between buildings of the same kind; real
height-based occlusion of the parallax; brick chunks textured to their own brick edges.

## 8. Structural systems (Dec 29)

Every building is now put up the way its kind really is, and says so (`Structure.system`, `Members.SYSTEMS`), so
each kind fails in its own way.

- **Systems by kind.** The hotel: a concrete frame at street level, brick bearing walls above on the slab's edge
  and steel lintels, its footings tied by grade beams. Deep transfer girders over the shop windows (`Members.transfer`)
  were tried and taken out: cast to the columns, they landed on the stumps of a charged front row and propped the
  storeys up, so the hotel stopped going over onto the warehouse (14 of 16 runs, and 12 of 32 without its grade
  beams; 32 of 32 without them). The office tower: a steel frame round a
  concrete core, with steel floor beams from the core to the columns. The car park: concrete columns and slabs on
  down-stand beams. The warehouse and the terraces: brick bearing walls with steel lintels and a timber roof (joists
  bearing on the walls, the deck nailed down). The church: stone bearing walls with stone lintels, tie beams and
  purlins. Seeded offices draw their system from a generator of their own (so the rest of the seed is unchanged): a
  moment frame (girders welded to the columns), or simple bolted connections with X braces or chevrons in one bay of
  each face, set just inside the glass in a pinwheel so a push from any side meets one. Houses are timber frame,
  factories steel portals, seeded masonry a concrete frame with brick (or a concrete frame where its piers are cast).
- **Foundations.** Pads under columns, strips under walls, pile caps under heavy frames, a raft on piles under a
  basement (roles `pile`, `raft`, `retaining_wall`), and grade beams tying the pads together. Grade beams sit 5 cm
  under the street so they touch only the footings: what stands at street level is not tied to the foundations
  through them (an earlier try that let them touch the shop glass stopped the hotel toppling).
- **Connections.** Besides welded, bolted, seated, nailed, mortared and cast, steel frames now have base plates (a
  column on its footing), splices (one length of column on the floor over the next), shear tabs (a beam into a girder
  or column: little bending, so a beam left hanging off one end tears off), gussets (every brace end) and, in timber,
  hangers (a joist butting into the side of a beam). Each has its own shear, bending share and pull
  (`Members.JOINTS`); new kinds are added at the end of `JOINT_NAMES` so old indices never change.
- **Bars in concrete.** Every concrete member carries `Piece.rebar` by role (columns 2.2%, beams 1.4%, slabs 0.8%,
  footings 0.4%). Under damage, reinforced concrete keeps a share of its strength once its concrete has cracked
  (`StructureSolver.REBAR_HOLD`, 30 to 48% by how much bar) until the damage reaches the point where the bars yield
  (`REBAR_YIELD`, 72 to 86%), then goes quickly; plain concrete (rebar 0) loses strength faster than the rest. Its
  bending strength scales with its bars against an ordinary member of its role, so a builder can make a member
  stronger or weaker by giving it more or less bar.
- **Redundancy.** Each building is `robust`, `normal` or `minimal` (`Members.REDUNDANCY`; seeded ones drawn from their
  own generator). A robust one's connections hold 1.45 times as much and its floors and beams reach a third again as
  far before they need something under them, so they can hang on round a lost column; a minimal one's connections
  hold 0.7 times as much and tear sooner. Its intact strength is never cut: every building stands untouched.
- **Ductility.** A piece just past its limit waits a little longer before it gives if it bends rather than snaps
  (steel 1.3, reinforced concrete 1.25, timber 1.15 times the delay; brick, stone, glass and plain concrete 0.85),
  never longer than the longest delay, and not at all once a building is coming down.
- **Members overlay.** The overlay (O) has a Members mode colouring every piece by what it is in the frame: columns,
  beams, transfer girders and lintels, braces, shear walls, bearing walls, infill, floors and foundations. Captures take
  `--overlay members`.
- **Frame model.** `Members.frame_model(structure)` gives the frame-analysis solver one element per member (line or
  plate, its ends, section, area, second moments, modulus, bars, tie) and a connection between every two members that
  touch (its kind, middle, face area, fixity from its bending share, shear and pull).

Test: `tests/check_systems.gd` (each classic building's system, grade beams, the tower's base plates,
splices and shear tabs, bars by role; a cracked plain column gives, a reinforced one hangs on until its bars yield; a
shear tab tears at 2 t when minimal and 4.25 t when tied through; seeds of every office system and redundancy stand
untouched with no new member overlapping anything; the frame model's elements and connection kinds).

## 9. Towers (Dec 29)

Five tall tower types (`scripts/towers.gd`), original designs each built round one structural idea, from the same
members as the other buildings (cores of shear walls, columns, decks, girders, braces, pile caps and rafts), so each
fails its own way. A seeded map's last building is one of them on about a quarter of maps (`Generator.TOWER_SHARE`,
drawn from a generator of its own, so the buildings before it are as they were); `--kind petal` and the rest build one
alone.

- **Round tower of petals** (`petal`, system `rc_core_flat_slab`). A round concrete tower on a square core and a ring
  of columns, its flat slabs running out into scalloped balconies all round: each petal is cut into strips square to
  the axis its part of the edge faces (pieces are boxes), each strip a cantilever cast into the slab's edge with a
  white upstand, nothing under it. Under the flats an open storey, and under that a podium of parking decks winding up
  round the core in one continuous spiral: every deck piece sits at the ramp's height at its middle, so the decks climb
  a storey a turn, and the last turn runs out under the first flat floor. Columns stand under the same deck piece on
  every turn, and every piece along the ramp's step and the decks' outer edge has a column of its own. Cut the ring and
  the floors come down off the core.
- **Tower of shifting bays** (`bays`, `rc_core_flat_slab`). A concrete core and perimeter columns; every face is
  divided into bays about 2.2 m wide that push out of the slab edge 0 to 1.2 m, read off a wave that moves along the
  face each storey, so the faces seem to twist. Each bay is a cantilever slab (as deep as the deeper of the bay under
  and over it), white-clad, glass on its front and on whichever side its neighbour leaves open; some of the deepest are
  open balconies with a railing.
- **Twin diagrid towers** (`diagrid`, `steel_diagrid`). Two slim steel towers, one taller, joined by a glazed lobby.
  The structure is on the outside: a lattice of diagonals (stairs of boxes, `Towers.diagonal`) meeting at cast nodes
  every two storeys, carrying the floor edges through a steel ring girder under every slab, round a small concrete
  core. No columns inside. Take out one foot of the lattice and it carries its load round the diamond and stands.
- **Tapered glass tower** (`tapered`, `rc_core_perimeter`). Rounded corners, narrowing faster near the top; its
  perimeter columns step in a little at every floor to follow the taper (each stands on the one below over most of its
  foot), and an open crown of fins rises over the roof. Cut one side's columns and half the core and it comes down.
- **Leaning towers joined by a bridge** (`leaning`, `steel_diagrid_linked`, always tied through). Two steel towers
  leaning toward each other a little every storey (cores and columns stepped with them), a diagrid on their fronts and
  backs, joined over their top two storeys by a bridge framed in welded girders that cantilevers 2 to 3.6 m out over
  the street, X braced in its overhanging bays. The bridge's girders along z stand on the towers' side columns (which
  stop under them), so the frame has a way down besides the lattices. Cut one tower's legs and the other comes down too.

Test: `tests/check_towers.gd` (each stands untouched; the leaning towers' right tower comes down when only the left
one's legs are cut; the diagrid stands with one foot gone; the petals' strips have nothing under them and the floors
come down when the ring is cut; the bays are cantilevers and the front comes down with its columns; the tapered tower
comes down with one side cut). `tests/check_kinds.gd` and `tests/check_rooms.gd` cover the towers with the other kinds.

## 10. Loads from outside the frame (Dec 29)

What acts on a building from outside its own members, in `scripts/loads.gd` (`OuterLoads`). Research notes in
the project files (`physics-research-loads.md`): progressive-collapse guidance and falling-debris studies, ground
vibration criteria, geotechnical bearing capacity, the Eurocode fire curves, and what Red Faction, Teardown, Valheim
and Far Cry 2 do. Each effect feeds the structural systems the way the rest of the game does (damage, impact load,
a lost seat), so the classic check and the frame analysis both decide what falls.

- **The blow of a landing mass** (`OuterLoads.blow`): a falling section adds `W * sqrt(1 + v^2 / (g d))` to what
  it lands on, the dynamic amplification of a load dropped onto a spring, `d` being how far the struck floor and the
  debris between give (timber floors far more than concrete slabs). From no height it is the weight again (the
  suddenly applied load). `PieceWorld.IMPACT_SHARE` keeps the overall level where the old linear rule had it at
  the speeds the topple and pancake checks see, so existing collapses play as before; what changed is the shape
  (by energy, by material).
- **Ground shock**: every hard landing (and heavy piece thudding down) and every charge sends a wave out through the
  ground at 160 m/s. Its peak particle velocity falls off with scaled distance (`R / sqrt(E)`), as blasting
  vibration is measured. Plaster and ceilings crack first, then glass (cracked panes break sooner), then weak and
  already-cracked masonry; sound frames only very close. Light fittings and ceiling tiles shake down. Shaking
  damage goes by the hardest shaking a piece has felt, not how often: buildings beside a long collapse crack, they
  are not shaken down. The camera rumbles when the wave reaches it.
- **Soil and footings**: every footing and pile cap is found with what stands on it, and designed with a safety
  factor of 3 on its soil's bearing capacity for the weight it carries as built (at least 250 kPa; pile caps 3x).
  The pressure under it is read from each structural check (impacts and rubble resting on floors are in it). Past
  55% of capacity it settles, faster the harder it is pushed; shaking over 120 mm/s settles it a little more;
  at the full capacity (or 12 cm settled) it punches in, and the column or wall on it loses its seat.
- **Fire heat**: burning wood and fabric (from charges, and spreading) heat what is near them, the hot layer under
  a ceiling more. Each material follows the gas round it at its own rate (thin steel in minutes, masonry and
  concrete barely). Steel keeps its strength to 400 C and then follows the Eurocode 3 reduction (47% at 600 C, 23%
  at 700 C), aluminium far sooner; timber chars at 0.8 mm a minute per face and loses strength with the section
  left, burning through in the end; glass cracks and falls out; wood that reaches 300 C catches. A fire's minutes
  pass 60 times faster than play. At most 120 pieces burn at once.

Cost (cloud CPU, no GPU): over the 12 s hotel topple, 74 ms all told, 5 ms at most in one step; the shock's first
step (finding what it reaches) about 3 ms for a 600 t landing. Pieces are found through grids of their own (a 2 m
grid for heat, 8 m columns for shocks) with each piece in every cell it touches.

Checks: `check_loads.gd` (the blow, the footings on three maps, overload and punching, a heavy landing's shock, a
warehouse roof fire and steel beside a burning office), `check_loads_collapse.gd` (the hotel topple with everything
running: shocks break windows, the hotel still goes over, untouched buildings keep their frame).

Not done yet: wind (worth adding with a storm setting, for tall and leaning towers), rubble pushing sideways on the
walls it is heaped against (needs a sideways load in the checks), the ground's surface cratering, burst water mains.
## 11. Dust, debris and fire (Dec 30)

Louis found collapses "super foggy" and wanted pieces flying, fireballs, and flammable things burning down to coal.

### Why it was foggy

- **Every dust puff was drawn white.** Godot's particle process material sets each particle's colour from its own
  settings every frame unless `particle_flag_preserve_color` is on, so the grey-brown, per-material colour each puff
  was emitted with was thrown away (an earlier note in fx.gd had found this for the chips; it applied to the dust,
  the ground banks and the smoke too). Pale grey-white billows read as steam or fog. The flag is now on.
- **Huge, long-lived sprites.** Puffs started 4.6 m across and grew to 11 m; ground banks started 8 m and grew to 25 m,
  hanging for 12 to 16 s. Now 2.8 m growing to about 6 m (7.5 s), and 4.2 m banks growing to about 10 m (9 s): many
  smaller, denser shapes with air between them.
- **Fog volumes everywhere.** Up to 28 cloud volumes (to 20 m wide, density 0.6, 45 s) and 24 pockets round breaks
  dense enough to swallow storeys. Now at most 10 clouds, 6 to 10 m, density 0.2 thinning after 2.5 s and sinking as
  the dust settles out; pockets a quarter as dense, smaller, half as long.
- **The whole city's haze thickened.** Every blast and landing raised `World.dust_haze`, which multiplied the
  map-wide fog by up to 1.9 (volumetric 2.2) and lasted about 45 s. Now a fifth of the gain, a 0.45 cap, 18 s decay
  and far smaller multipliers: dust is drawn where it is.
- Dust now drifts with the breeze and settles: heavy damping at first (the air stops what was thrown), then barely
  any, with the sideways part of gravity along `Fx.WIND` and a slight downward part.

### Solid debris

`Fx.throw_debris`: five GPU pools (`Fx.DEBRIS_POOL`: concrete and stone chunks, whole and half bricks, timber
splinters, glass panes, bent steel and sheet bits), coloured by what they broke from, thrown with the velocity of the
piece that burst plus scatter, real arcs under gravity, tumbling, bouncing on the street and rubble height field, lying
where they stop for 32 s and then sinking into the heap. Charges throw fast spall; heavy landings kick pieces out of the
heap. No physics bodies, no growth: the pools are fixed and scale with the quality preset.

### Fire

`scripts/fire.gd` (`Fire`) owns burning and the fire's heat; OuterLoads (section 10) reads the heat (`heat_from` =
`Fire.heat_map`, `char_from` = `Fire.char_map`) and works out only what it does to strength.

- **Ratings**: each material's fire entry in the material registry (`MaterialLib`, `fire`: combustible, ignition_c,
  char_mm_min, burn_g_m2_s x heat_mj_kg for heat release, smoke) wins; `Fire.PROPS` fills gaps (wood 300 C, 0.8
  mm/min; upholstery 250 C, 12 mm/min, full flame in 25 fire-seconds; asphalt shingle).
- **Burning**: a piece catches small and grows to full flame over its growth time (faster in hot air), chars from its
  faces, and its flame dies down as its fuel runs out. Charred to 12% of its section it stops flaming: if it was still
  standing it gives way and drops (OuterLoads has been taking strength away from its char all along), loose ones lose
  two thirds of their mass, and it glows as embers for its ember time, then lies as black charcoal, out for good.
- **Heat**: burning pieces heat a 1.5 m grid of the air in world space, over every cell their box lies across, most in
  their own cells and the plume above, some to the sides. Standing pieces (by the cells they were built across) and
  loose rubble (re-binned once a second) warm toward the hottest cell they touch at their material's pace (OuterLoads'
  `HEAT_TAU`), and what burns catches at its ignition temperature. Calibrated to the radiant fall-off section 10 used.
  This also made the heat cheap: the per-source neighbour search cost about 100 ms a step at 240 fires; the air grid
  costs about 10 ms every quarter second at the 240-fire cap (cloud CPU), under 2 ms for a typical demolition's fires.
- **What starts fires**: charges' fireballs (`Fire.charges`, grouped within 4 m, heat by distance, thin things and
  low ignition temperatures first), timber thrown by a blast (`PieceWorld.ignited`), sparks from cut live wiring and
  ripped cables (`Cables.arc` -> `Fire.spark`), a pole transformer bursting (a small fireball), and fire itself.
- **Look**: flame tongues (`shaders/flame.gdshader`, added light, noise rising through a teardrop), fireballs
  (`shaders/fireball.gdshader`, white-yellow to orange to soot), smoke columns (sooty for fabric and shingle, grey-brown
  for timber), sparks on the hot air, six pooled lights following the biggest fires, and charred timber in the piece
  shader (black, crazed into char blocks, embers glowing in the cracks and fading), set by `PieceWorld.set_burn_look`
  through a negative `INSTANCE_CUSTOM.w`.
- **Settings for the menu**: `Fx.dust_amount` (0 to 1), `Fire.enabled`, `Fire.spread`, `Fire.speed`, `Fire.fireballs`.

Checks: `check_fire.gd` (ratings, spread and burn-out in the warehouse roof, spread over loose rubble, fireball
ignition by distance, caps) and `check_active.gd` (the hotel demolition with effects, chunks and fire: chunks within
`Fragments.MAX_ALIVE`, debris pools never grow, fires within `Fire.MAX_BURNING`, everything at rest by 20 s).
## 12. Live structures, and a building that turned to debris instead of toppling (Dec 29)

**What went wrong.** With the frame check, a building cut on one side that didn't fall at once often dropped as a heap
a moment later and never toppled. The cause: once a cut (or the delayed overloads giving after it) left the rest free to
rock on its remaining columns' edges, the frame analysis saw a mechanism. It is linear, and nothing held that motion
but the very soft tie that keeps its system solvable, so the whole upper hotel came out moving 10^4 to 10^5 m as one
body. Every piece of it read as "loose" (more than 0.75 m) and failed on its own: ~1,130 pieces in one pass after the
hotel's front-left half cut, cut by PieceWorld into 86 storey sections with nothing to hinge on, so they dropped straight
down. Its joints, pulled apart by metres in the same solve, were torn as well.

**The fix in the frame check** (`frame_solver.gd`, `_loose_parts`): loose pieces are grouped into connected parts. A part
of at least 40 structural pieces and 4 m tall whose movement a rigid turn explains (a slide at its centre and a turn
fitted to every piece's movement, within 35%, the turn times its height at least 0.8 of its slide) goes over as one
mass about the line it turns on, as StructureSolver's toppling does. A part that drops straight, or a few loose pieces,
still fail one by one. Joints the analysis tears are now taken only from a solve of a structure that is held.

**Live structures** (`live_frame.gd`, P in the game, off by default, `--live`, `BLOCK_CITY_LIVE=1`). Options weighed:

- Every piece a Jolt body joined by breakable constraints: the most detail, but 2,000 to 3,000 bodies and 6,000+
  constraints a building, and Jolt's iterative solver lets tall stacks of fixed constraints sag and drift.
- Solver-driven deformation (kinematic until failure): cheap, but the building never moves by physics, which was the ask.
- Compound bodies per storey and bay joined at their contacts (chosen): about 90 blocks for the hotel and 120 for the
  glass tower, ~1,150 locked joints across the whole classic block, all asleep until disturbed, so nothing costs a thing
  standing; once moving, Jolt solves them on its worker threads as one island.
- Hybrid: the structural check (classic or frame) still runs on any part that hasn't moved, so a beam or slab still
  fails locally, while the physics moves the whole.

Jolt in Godot reports no constraint force, and its 6DOF springs blew up at a building's stiffness (1e8; 1e6 was soft and
crept), while locked 6DOF joints held a 10-block tower to 1 cm and slept. So the joints are locked, and their loads are
worked out by a statics check of the moving structure (d'Alembert: each block's m (g - a) from its measured motion, plus
the contact impulses on it from other bodies), per storey cut and per hanging part, each crossing contact taking a share
in proportion to its strength (a bolt group: a couple across the cut, shear and twist by distance). A contact pressed past
its strength crushes and its bearing piece breaks; pulled or slid, it tears; asked to bend where the cut has no spread
left to make a couple (one row of columns), it yields, and a pair of blocks whose contacts have all yielded becomes a
hinge about the cut's axis through the cut's middle, tearing off past 26 degrees. A column foot pulled up off its
footing yields the same way and pivots there (its bars stretch, the far edge bears) rather than popping out of the
ground, so a building cut but for its back row turns on that row's feet instead of lifting off them and sinking onto its
own front. Contact impulses are gathered every physics step between checks (Jolt reports them for the last step alone),
so a landing that falls on a step between checks still counts. A block held by nothing is handed to
PieceWorld as a falling section. In a live building the frame check leaves anything it finds free to move to the physics
(no failures from that solve, no torn joints), the check skips a whole structure once part of it has moved, and a piece
up to 1.6 times its limit cracks (damage, which also softens it in the frame analysis) instead of letting go.

Results (classic block, frame check, cloud CPU, no GPU; `tests/check_live.gd`):

| Case | Before (frame check) | Live |
| --- | --- | --- |
| Hotel front-left corner columns cut | crumbled: 350 of 2,816 pieces left standing after 6 s | stands: 2,806 stand, 0 degrees of lean, cracks only |
| Hotel front-left half cut | crumbled (2,383 pieces freed in 1 s) | stands, slumped a little |
| Hotel front and middle rows cut, back row 1.5 s later | (old topple model) | leans, then goes over as one structure (91% of blocks joined at 30 degrees) to 73 degrees, onto the warehouse |
| Glass tower cut but for its back row | dropped 18 m into its ground storey | goes over as a unit (99% joined at 30 degrees), top 19 m sideways, breaks up where it lands |
| Hotel, ten real charges on its front and middle columns (`check_topple_charges`, live) | (old topple model) | goes over onto the warehouse in 8 of 8 runs: past 45 degrees at about 4 s, 71 to 94 degrees, upper storeys 14 to 18 m south, 12 to 179 warehouse pieces knocked loose |

Cost: the load check is GDScript, about 1.2 ms for an 80-block structure that moves (CPU-only figures on the cloud
machine), run every other physics step and only for structures awake and not at rest (a resting one is looked at every
tenth check); the blocks themselves are Jolt's. Whole hotel topple (`--bench --shot hotel --topple --frame`, 4 cloud
cores): live 95th-percentile frame 23 ms with 1 frame over 33 ms, against 19 ms and 6 with the frame check and 35 ms and
60 classic; the check peaks at 8 to 10 ms; the blast's first frame is the slowest in every mode (about 98 ms live, 90 frame,
75 classic). If it ever shows in a profile, the check is a good candidate for the
native extension: it is a few loops over flat arrays.

Limits: a block's pieces move rigidly with it (a floor bends only at the block edges, not inside a 4 m bay); blasts on a
building that has already moved find its pieces where they are, but the frame check no longer looks at it; knocks on a
block are taken by the member nearest the contact.
