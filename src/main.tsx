import React from "react"
import ReactDOM from "react-dom/client"
import { MantineProvider } from "@mantine/core"
import { Notifications } from "@mantine/notifications"
import "@fontsource/ibm-plex-sans/400.css"
import "@fontsource/ibm-plex-sans/500.css"
import "@fontsource/ibm-plex-sans/600.css"
import "@fontsource/jetbrains-mono/700.css"
import "@mantine/core/styles/baseline.css"
import "@mantine/core/styles/default-css-variables.css"
import "@mantine/core/styles/global.css"
import "@mantine/core/styles/UnstyledButton.css"
import "@mantine/core/styles/VisuallyHidden.css"
import "@mantine/core/styles/Paper.css"
import "@mantine/core/styles/Overlay.css"
import "@mantine/core/styles/CloseButton.css"
import "@mantine/core/styles/ActionIcon.css"
import "@mantine/core/styles/Loader.css"
import "@mantine/core/styles/Input.css"
import "@mantine/core/styles/InlineInput.css"
import "@mantine/core/styles/Popover.css"
import "@mantine/core/styles/Combobox.css"
import "@mantine/core/styles/ScrollArea.css"
import "@mantine/core/styles/FloatingIndicator.css"
import "@mantine/core/styles/ModalBase.css"
import "@mantine/core/styles/Alert.css"
import "@mantine/core/styles/Anchor.css"
import "@mantine/core/styles/AppShell.css"
import "@mantine/core/styles/Avatar.css"
import "@mantine/core/styles/Badge.css"
import "@mantine/core/styles/Button.css"
import "@mantine/core/styles/Checkbox.css"
import "@mantine/core/styles/CheckboxIndicator.css"
import "@mantine/core/styles/Chip.css"
import "@mantine/core/styles/Code.css"
import "@mantine/core/styles/DataList.css"
import "@mantine/core/styles/Divider.css"
import "@mantine/core/styles/Grid.css"
import "@mantine/core/styles/Group.css"
import "@mantine/core/styles/List.css"
import "@mantine/core/styles/Modal.css"
import "@mantine/core/styles/NavLink.css"
import "@mantine/core/styles/NumberInput.css"
import "@mantine/core/styles/Notification.css"
import "@mantine/core/styles/PasswordInput.css"
import "@mantine/core/styles/Progress.css"
import "@mantine/core/styles/SegmentedControl.css"
import "@mantine/core/styles/Slider.css"
import "@mantine/core/styles/Stack.css"
import "@mantine/core/styles/Stat.css"
import "@mantine/core/styles/Switch.css"
import "@mantine/core/styles/Table.css"
import "@mantine/core/styles/Tabs.css"
import "@mantine/core/styles/Text.css"
import "@mantine/core/styles/Title.css"
import "@mantine/core/styles/Tooltip.css"
import "@mantine/core/styles/Affix.css"
import "@mantine/core/styles/Center.css"
import "@mantine/core/styles/Container.css"
import "@mantine/core/styles/Flex.css"
import "@mantine/core/styles/SimpleGrid.css"
import "@mantine/charts/styles.css"
import "@mantine/notifications/styles.css"
import "./global.css"
import { theme } from "./theme"
import { App } from "./App"

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <MantineProvider theme={theme} forceColorScheme="dark">
      <Notifications position="bottom-right" limit={3} />
      <App />
    </MantineProvider>
  </React.StrictMode>
)

// First paint, for the CI startup report: two animation frames after render, the page has drawn once.
// Only the desktop app reports, and the backend ignores it unless CI asked for it.
if ("__TAURI_INTERNALS__" in window) {
  requestAnimationFrame(() => requestAnimationFrame(() => {
    const ms = performance.now()
    void import("@tauri-apps/api/core").then(({ invoke }) => invoke("startup_mark", { ms })).catch(() => {})
  }))
}
