<!-- Needs PR #69 (Block City) merged. -->
# Block City (the 3D test for fans and the GPU)

**Block City** is the 3D window the fan test opens when you choose **Block City (3D)**. It replaces the earlier abstract 3D test with a small voxel city you can walk and drive in. Its job is to keep your graphics card busy while Lathe watches temperatures and fan response. It is a load test, not a game and not a score.

## Starting it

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

The HUD says it is a load test, not a score. Frames per second here means nothing about how a real game will run, because the city is built to be heavy, not realistic.

## What is preview

Block City has not been run on a real PC yet, so the level it settles at on a real card is unknown. Temperature and fan readouts inside the city window, and a repeatable multi-pass mode, are planned and not there yet. There are no pedestrians.
