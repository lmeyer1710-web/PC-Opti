// The single source of visual tokens. Every component is stock Mantine; this file is
// the only place the look is changed. See style.md for the rules behind each value.
import { createTheme, type MantineColorsTuple } from "@mantine/core"

// Surfaces and text, lightest (text) to darkest (page). Mantine reads dark[7] as the
// page, dark[6] as inputs and default buttons, dark[5] as hover, dark[4] as borders,
// dark[2] as dimmed text and dark[0] as body text.
const dark: MantineColorsTuple = ["#E6E9ED", "#C4CAD2", "#8E97A3", "#5F6873", "#2B323B", "#1E242B", "#161A20", "#0E1115", "#0A0C0F", "#060709"]

// Lathe yellow: the one accent, used for data and the single primary action on each screen.
// It is never a warning colour: warnings are orange.
const lathe: MantineColorsTuple = ["#FEFCE8", "#FEF9C3", "#FEF08A", "#FDE68A", "#FDE047", "#FACC15", "#EAB308", "#CA8A04", "#A16207", "#713F12"]

export const theme = createTheme({
  primaryColor: "lathe",
  primaryShade: { light: 6, dark: 5 },
  autoContrast: true,
  respectReducedMotion: true,
  colors: { dark, lathe },

  fontFamily: "'IBM Plex Sans', system-ui, sans-serif",
  fontFamilyMonospace: "'JetBrains Mono', ui-monospace, monospace",
  headings: {
    fontFamily: "'IBM Plex Sans', system-ui, sans-serif",
    fontWeight: "600",
    sizes: {
      h1: { fontSize: "22px", lineHeight: "1.3" },
      h2: { fontSize: "17px", lineHeight: "1.35" },
      h3: { fontSize: "15px", lineHeight: "1.4" },
    },
  },
  fontSizes: { xs: "12px", sm: "13px", md: "14px", lg: "16px", xl: "20px" },
  lineHeights: { xs: "1.45", sm: "1.5", md: "1.55", lg: "1.55", xl: "1.5" },

  defaultRadius: "sm",
  radius: { xs: "2px", sm: "4px", md: "6px", lg: "8px", xl: "12px" },
  spacing: { xs: "8px", sm: "12px", md: "16px", lg: "24px", xl: "40px" },

  focusRing: "auto",
  cursorType: "pointer",

  components: {
    Button: { defaultProps: { size: "sm" } },
    Badge: { defaultProps: { variant: "light", size: "md" }, styles: { root: { textTransform: "none", fontWeight: 500, letterSpacing: 0 } } },
    Table: { defaultProps: { verticalSpacing: "sm", horizontalSpacing: "md", highlightOnHover: true } },
    Tooltip: { defaultProps: { openDelay: 300, maw: 320, multiline: true } },
    Modal: { defaultProps: { centered: true, size: "lg", overlayProps: { backgroundOpacity: 0.6 }, closeButtonProps: { "aria-label": "Close" } } },
    Switch: { defaultProps: { size: "sm" } },
    Checkbox: { defaultProps: { size: "sm" } },
    Stat: { defaultProps: { size: "lg" }, styles: { value: { fontFamily: "var(--mantine-font-family-monospace)", fontWeight: 700 } } },
  },
})
