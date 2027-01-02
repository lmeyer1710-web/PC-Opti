# Block City (Godot 4)

Lathe's demolition stress test, rebuilt in Godot 4.8: a city block on a clear late afternoon where every building is made
of pieces that Jolt physics can knock down. It replaces the web version in `src/stress` (three.js and cannon-es).

- **Same block:** the buildings are ported piece for piece from the web version (`scripts/buildings.gd`,
  `scripts/structure.gd`), and the painted textures come from the web version's own painting code
  (`tools/paint_textures.ts`), so both draw the same bricks, concrete and road.
- **Physics:** Jolt, Godot's built-in physics engine, set explicitly in `project.godot`. Jolt splits every step over the
  CPU's cores by itself, so a big collapse uses the whole processor without a thread setting.
- **Graphics:** Godot's Forward+ renderer: physically based materials with normal and roughness maps, soft sun
  shadows, screen-space reflections in the wet street and the glass, ambient occlusion, ACES tone mapping and the web
  version's colour grade. On top of that (G toggles it): light that bounces round the block (SDFGI) and volumetric
  haze and dust lit by the sun.

## Running it

Open the folder in Godot 4.8 and press F5, or `godot --path godot/block-city`.

The game opens on the main menu, over a slowly turning view of the block: play the classic block, a new random map,
or choose a map by its seed. The map picker shows what a seed makes (each building's name, storeys, frame and basement
levels) before you build it, rolls random seeds, and lists the maps you've built this session. About a quarter of maps
end on a tower: a round tower of petal balconies over a spiral car park, a tower of shifting bay windows, twin diagrid
towers, a tapered glass tower, or two leaning towers joined by a bridge (`scripts/towers.gd`).

Hold right mouse to capture the pointer and fly with WASD (Q/E down and up, Shift faster); releasing it returns the
pointer. A left click puts a charge where you click (Ctrl+click takes one away), B fires, T switches slow motion (a
quarter speed) on and off, R builds the block again, N makes a new random map, M goes back to the classic block, G
switches the extra graphics on and off, F switches the structural check between the frame analysis and the classic one,
P switches live structures on and off (the block is built again), F2 cycles the quality preset and F1 hides the key
hints. Esc pauses the game
(charges, physics and dust all stop) and opens the pause menu: resume, rebuild this map, change map, go to the main
menu or quit. The HUD shows the map in use top left, the charges in each group top right, and a short note at the
bottom when something happens. Keys typed into a text field stay in the field.

Live structures (P, kept in your settings; `--live` on the command line): every building stands in the physics as one
structure the whole time, instead of standing still until the structural check lets pieces go. It is cut into blocks a
storey high and about 4 m across, each one rigid body of its pieces, held to the blocks beside, above and below it and
to the ground by locked joints, so it sleeps and costs nothing until something happens to it. Then it moves as what it
is: it leans, rocks on what is left under it, and goes over as a whole. The joints' loads are worked out every other
physics step from the structure's own weight and motion and what strikes it, storey by storey, against the columns,
beams and walls that cross each storey (each as strong as its material and connection): a contact pressed too hard
crushes, one pulled or slid too hard tears, and the last row of columns along a cut, with nothing left to make a couple
with, bends into a hinge, so the building turns about it. A block held by nothing any more falls as a section and breaks
up where it lands. A piece a little past its limit cracks (and sheds its load) before it lets go. `scripts/live_frame.gd`.

O steps through the overlays (Shift+O steps back), which show what the structural check sees, over the block as it
stands and as it comes down: Stress (how hard each piece works, green to red at 100% of its capacity: the worst of
crushing, bending and shear), Load carried (the tonnes each piece holds up, on a log scale), Load paths (a line from
each piece to the one taking most of its weight, down to the ground, thicker for more), Supports (held, at risk, giving
or falling), and Shear and Bending on their own. The Overlay button on the toolbar does the same, and while one is on a
card on the left has a button for each with its colour scale.

Tab opens the charge panel: pick the kind of charge a click places and the group it goes in (six groups, each its own
colour). Each group has a delay (how long after Fire it goes off) and a spacing (how far apart its charges go off, in
the order you placed them), so a building can come down in stages. The kinds are game pieces: Standard; Cutter, small
and best against steel and concrete; Breaker, best against brick and stone walls; and Shove, which reaches wider and
throws more than it breaks.

The Payload panel (P, the Charges menu, or the button in Charge setup) sets what each new charge carries on top of its
kind; the Charges menu also has a few sizes and every shape one click away. Size is a dial from 1 to 10 (5
is a standard charge; each step reaches about 15% further and hits that much harder, and the marker grows with it).
Shape spreads the reach: Round, as the kind does by itself; Cut, a narrow line straight into what it sits on that goes
deep through one column and hardly touches its neighbours; Band, a flat wide strip along a storey; Heave, which throws
what it frees up and over. Mix runs from Shatter (breaks more right by it and cracks harder further out, throws little)
to Shove (breaks less, throws much harder). Pulses sets how many times it goes off at its spot. These are game settings
only: what comes down is the building's own answer to the members it lost. Placed charges keep the payload they were
placed with; with charges picked in the sequence, Give to picked hands them the current one. Captures take
`--payload size=8,shape=cut,mix=-1,pulses=2`.

I opens the inventory (or its button at the top right of the screen, or in the charge panel): everything you can place, with a symbol,
what it does and its numbers next to a standard charge (how far it reaches, how hard it throws, the materials it does
best and worst on). Pick one and clicks place it; the top right of the screen shows what a click places and in which group.

L opens the demolition sequence (or its button at the top right of the screen, in the charge panel or in the pause
menu): every placed charge on a time axis, one lane per group. Drag a group's bar to change its delay and its right end
to change the spacing, or type them in. Drag a charge along its lane to change its place in the group, or onto another
lane to move it there. Picked charges (Shift+click picks several) glow in the world and can be put in a group, moved
sooner or later, or taken away (Delete). The group buttons move a whole group sooner or later in the firing order.
Preview runs a marker along the axis and lights each charge in turn, in the order they will go off, without setting
anything off; Fire sets the plan going. The charge panel and the sequence edit the same plan.

K lifts the street off (View > Ground cutaway): the ground's layers, its water table, the footings, pile caps, piles and
basements. Every map stands on its own ground, from shallow bedrock to soft clay, and its foundations are built for it:
footings where the ground is strong, piles where it is not, and under a basement a raft on rock or on piles that really
carry the building and can give way (docs/foundations.md).

## Timing the whole block

`godot --headless --path godot/block-city -- --bench` sets a charge at the foot of every bearing piece on the ground
(152 of them), fires them all at once, and times every frame until everything is still: it prints the worst frame,
the 95th percentile and how long it took, and writes every frame to `bench.csv` in Godot's user folder. Add
`--shot hotel` to time just the scripted hotel demolition instead.

## Screenshots without a graphics card

`godot --path godot/block-city --rendering-driver vulkan --fixed-fps 60 -- --capture <folder> [--shot hotel|street|orbit] [--classic]`
plays the scripted hotel demolition and saves frames before, during and after. With no GPU it runs on Mesa's software
Vulkan driver (lavapipe) under a virtual display, at a few seconds a frame.

## Textures

The textures are painted from code and are not kept in the repository (at 2048 pixels they come to about 180 MB).
After cloning, and whenever `tools/paint_textures.ts` changes, run from the repo root (Node 22 or later):

`node --experimental-strip-types godot/block-city/tools/paint_textures.ts`

It writes every surface into `textures/` in about a minute and a half; CI does the same before it imports the
project. The `.import` files beside them stay in the repository: they set every texture to a compressed
graphics-card format (BC7 for colour and the packed metal, roughness, occlusion and height map, BC5 for normal maps),
with mipmaps.
