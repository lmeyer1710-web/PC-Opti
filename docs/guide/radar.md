# WiFi radar (preview)

The radar watches how the signal of the Wi-Fi networks your PC can already see changes from moment to moment, and shows when something moves near the PC or between it and the router. Open it from the sidebar under **WiFi radar**.

![The WiFi radar screen with the dial, the Moving state and the network table](../img/radar-moving.png)
_Screenshot from the browser preview, which shows a made-up room. The desktop app shows your own Wi-Fi._

## What you see

- A dial: **yellow is your network, grey are the others**. The closer to the centre, the stronger the signal. The angle only spreads the networks out; Wi-Fi tells the radar how strong a network is, not which direction it is in.
- **Movement:** Learning, Still, Moving, or No signal.
- **Signal to your router** in dBm (and percent), and how many other networks are in range.
- **Last 60 seconds:** a strip of what the radar sensed each second.
- A table of networks with band, channel and signal.

## How to use it

1. Open the screen. It spends 30 seconds **learning** how steady your signal is when the room is quiet. Stay still, or leave the room.
2. After that it reads **Still**. Walk between the PC and the router, or wave a hand next to the antenna, and it should flip to **Moving**, then back to **Still** about 15 seconds after you stop.
3. **Recalibrate** relearns the quiet level. Do it after you move the PC or the router.
4. **Sensitivity** (Low to High): higher catches smaller movement, and can false-alarm on a noisy link.

If you leave the screen and come back, it learns again rather than guessing.

## What it can and can't tell you

It senses movement from one signal reading per second. It can't tell who, how many or where, and someone sitting still looks like an empty room. A neighbour's router, a microwave, a closing door, or moving the laptop can look like movement too.

## Privacy

- Everything stays on your PC. Nothing from this screen is sent anywhere, including to Claude.
- Network names are never shown or kept. Networks are numbered (`network-1`) in the order the app first sees them.
- It needs no administrator rights.

## Windows' location permission

Windows only lets apps scan for Wi-Fi networks when location access is allowed (Settings > Privacy & security > Location, including "Let desktop apps access your location"). If it is blocked, the radar says "Wi-Fi can't be read" instead of guessing. It does not show Still when it can't see anything. Turn location access back on and it recovers.

## One thing to know before a game

Every 15 seconds the radar asks the Wi-Fi adapter to refresh its list of networks, which can briefly slow a game's connection. If you notice ping spikes about every 15 seconds, close the radar screen.

## What is preview

The radar is new. It has been tested with simulated signals, not yet on a range of real PCs and routers. The exact way Windows reports "location is off" hasn't been confirmed on real hardware, so the message in that case may differ.
