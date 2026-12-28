# Block City (the 3D test for fans and the GPU)

**Block City** is a small voxel city you can walk and drive in. It can run as a GPU load during the fan test, but you can also play it without measuring fans. It remains a GPU workload, not a game benchmark or a score.

## Starting it

To play without running a fan test, choose **Play Block City** on the **Fans** page. It opens the game and leaves existing fan control as-is.

To measure fan response:

1. Open **Fans**.
2. Set **Test with** to **Block City (3D)**. ("CPU stress" loads every core; "My game" is for when you start a game yourself and stay in one scene.)
3. Start the test. A separate 3D window opens. **Keep it visible**: a hidden or minimised window gives the GPU little to do.

The temperatures and fan readings come from the fan test in Lathe's main window, not from the city window. Closing the test closes the city.

## Playing

| Key | On foot | In a car |
|---|---|---|
| W / S | walk forward / back | accelerate / brake and reverse |
| A / D | turn | steer |
| F | get into a nearby car | park and get out |
| Q / E or drag | turn the camera | turn the camera |

The city is generated each time: roads with lanes, sidewalks, parks and buildings of different heights, with 48 cars driving in lanes that turn at crossings and stop for each other. Names and art are original.

## The load level

The HUD shows frames per second, frame time and the **load level**. In **Auto** the level steps up while frames are quick and down when they are slow, aiming at 30 to 55 milliseconds per frame so the GPU stays busy but the window stays usable.

- **Load −** / **Load +**, or `[` and `]`, set the level yourself.
- **Auto load**, or `M`, switches automatic stepping on and off.

Higher levels add sharper rendering, bigger shadow maps and more passes. From level 8 the picture gets ambient occlusion (soft shading in corners and under things), and from level 12 bloom. In the demolition block, level 10 adds reflections on glass and wet ground, traced at half size until level 20 and at full size from there.

The HUD says it is a load test, not a score. Frames per second here means nothing about how a real game will run, because the city is built to be heavy, not realistic.

## Temperatures and repeatable runs

The HUD also shows CPU and GPU temperature, from the same sensors as the rest of Lathe. When a sensor can't be read it shows as unavailable, not as zero.

For comparing one run with another, Block City can do a **repeatable run**: one warm-up pass that is thrown away, then several equal passes, each measured on its own, so you can see how much the numbers vary between passes. Compare only against your own earlier runs.

Pedestrians walk the sidewalks.

## Demolition

Press **Tab** (or **Switch game**) for the second game in the same window: a city block late on a hazy afternoon, with buildings to bring down. It loads the graphics card harder than the city, and the physics loads the processor too.

- **Click** to capture the mouse, then look with the mouse and walk with WASD. **Shift** runs, **Space** jumps, **V** swaps to an orbit view.
- **Click** again to put a charge where the cross-hair points, up to 8. **B** (or **Detonate**) sets them all off, one after another. **Z** takes back the last one, **R** (or **Reset**) builds the block again.
- **Debris** sets how much dust, smoke, sparks and rubble may be in the air at once: Off, Light, Normal, Heavy, or Auto, which follows the load level. The graphics card moves every particle itself, so Heavy keeps tens of thousands in the air.
- **Render scale** draws the scene smaller and grows it back to the window's size with a temporal upscaler: Native, Native + temporal AA (smoother edges at full size), Quality (77%), Balanced (67%) or Performance (50%). The upscaler nudges the camera by part of a pixel each frame and blends frames together, so a smaller frame still shows fine detail. It is the closest thing to DLSS that runs in a web view; real DLSS needs NVIDIA's own libraries.
- **Physics threads** sets where the physics runs. Auto (the default) runs it on a thread of its own and starts weighing helpers only as a collapse needs them, up to every core but two. Main thread only keeps everything on one thread. Changing it builds the block again.

### The buildings

| Building | Built from |
|---|---|
| Hotel | Seven storeys. A ground floor of concrete columns with glass shop fronts, brick walls with steel lintels over tall windows, concrete floors, a stone parapet and a sign on a steel frame |
| Office tower | Ten storeys. A steel frame round a concrete core, concrete floors, glass all round |
| Car park | Four levels of concrete columns and slabs, low concrete walls and a steel barrier |
| Warehouse | Brick walls laid in a running bond, tall windows under steel lintels, and a timber roof |
| Church | Thick stone walls with tall windows under stone lintels, a timber roof, and a stone bell tower with open arches, a bell on a timber floor and a timber spire |

A timber tower, a crane, a water tank, a footbridge, crates and fences stand round them. Wooden power poles round the square carry wires between them and down to the buildings, and one carries a transformer. Inside the big buildings, conduit runs along each floor from column to column.

### How things break

Each piece is made of a material, and the material decides how it fails:

- **Glass** carries nothing and shatters at the first real knock, or when the building it is in starts to move.
- **Brick** has weak mortar: walls crumble brick by brick.
- **Concrete** carries a lot, then breaks along the lines of its slabs, all at once.
- **Wood** splinters, and creaks and sags for a moment before it gives.
- **Steel** is hard to blow apart and bends a long way before it lets go, throwing sparks when it does.
- **Stone** carries a lot straight down but little across, so a stone tower stands until its base goes, then drops onto itself.

Parts of a building that stand on their own footing, like the church's bell tower, tip over when what is left under them no longer reaches out as far as their weight: blow the front and sides of the tower's foot and it tears away from the church and falls into the square.

Cables rip when the things they are tied to move apart further than they can stretch, or are blown away. They arc blue-white where they let go, and the loose end swings down and crackles on the ground for a few seconds. A transformer that comes off its pole goes up in a big flash.

A charge sets fire to any timber close to it. Fire spreads along the joints to the timber it touches, chars it black and eats at its joints, so a burning roof or timber frame sags and falls in after a while. At most 60 pieces burn at once.

Buildings stand because their weight reaches the ground through columns and walls. Block City works out that path for every building that changes. Take out the columns under part of a building and the floors over them have to carry the weight sideways to the columns that are left. If that is more than their joints can take, they break, and what they held comes down. Joints that are close to their limit shed dust for a moment first. So taking out one column may only crack things, while taking out a row brings down everything above it.

Big pieces of brick, stone and concrete that land hard break into smaller pieces, and those can break again, so a collapse ends in a pile of rubble rather than a heap of whole slabs. Each break adds pieces for the physics to carry.

### What you see

Dust billows where brick and concrete break and hangs in the low sun, and rolls out along the ground when a floor lands; sparks fly where steel tears; windows burst into shards; chunks of whatever broke scatter; charges go off in a fireball and leave smoke; burning timber gives off flames, embers and smoke and lights what is round it with a flicker. The haze is thickest down in the street and thins with height, and the road and paving are wet in patches, so puddles reflect the buildings and the fires (at load level 10 and up). All surfaces (brick, concrete, stone, wood, steel, glass, road, paving, grass, trees) are painted by code when the window opens, with the wear of a real city: soot and rain streaks, formwork marks, cracks, rust and chipped paint. Nothing is copied from another game or loaded from a file. The drivable city uses the same surfaces.

## What is preview

Block City has not been run on a real PC yet, so the load level it settles at on a real card is unknown, and the repeatable run's spread on real hardware is unmeasured. The demolition block has only been run in a software renderer, so how smoothly a big collapse runs on a real PC is unmeasured too: while a building comes down, a physics step takes about 8 milliseconds on a fast processor, with the odd step up to about 25. When the physics of one frame has taken 14 milliseconds, the rest of that frame's time is dropped, so the heaviest moments play a little slower instead of stuttering.
