import type { ReactElement } from "react"
import { render as rtl } from "@testing-library/react"
import { MantineProvider } from "@mantine/core"
import { theme } from "@/theme"

export const render = (ui: ReactElement) => rtl(<MantineProvider theme={theme} forceColorScheme="dark">{ui}</MantineProvider>)
