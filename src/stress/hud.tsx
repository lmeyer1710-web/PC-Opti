// Mounts the HUD over the game. stress.html loads this next to main.ts, which drives it through stressStore.
import React from "react"
import ReactDOM from "react-dom/client"
import { MantineProvider } from "@mantine/core"
import "@fontsource/ibm-plex-sans/400.css"
import "@fontsource/ibm-plex-sans/500.css"
import "@fontsource/ibm-plex-sans/600.css"
import "@fontsource/jetbrains-mono/700.css"
import "@mantine/core/styles.css"
import "../global.css"
import { Hud } from "./hud/Hud"
import { stressTheme } from "./hud/theme"

const root = document.createElement("div")
root.id = "hud-root"
document.body.appendChild(root)
ReactDOM.createRoot(root).render(
  <React.StrictMode>
    <MantineProvider theme={stressTheme} forceColorScheme="dark"><Hud /></MantineProvider>
  </React.StrictMode>
)
