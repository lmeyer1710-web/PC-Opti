import type { Preview } from "@storybook/react-vite"
import { MantineProvider } from "@mantine/core"
import "@fontsource/ibm-plex-sans/400.css"
import "@fontsource/ibm-plex-sans/500.css"
import "@fontsource/ibm-plex-sans/600.css"
import "@fontsource/jetbrains-mono/700.css"
import "@mantine/core/styles.css"
import "@mantine/charts/styles.css"
import "../src/global.css"
import { theme } from "../src/theme"

const preview: Preview = {
  decorators: [(Story) => <MantineProvider theme={theme} forceColorScheme="dark"><div style={{ padding: 24 }}><Story /></div></MantineProvider>],
  parameters: { backgrounds: { disable: true }, layout: "fullscreen" },
}
export default preview
