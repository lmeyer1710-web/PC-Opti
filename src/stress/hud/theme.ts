// The Block City window's look: the Lathe theme with a warm ember accent in place of Lathe yellow, small corners and
// near-black, slightly see-through panels so the game shows through. Only this window uses it; every component is
// still stock Mantine and the rest of the tokens (fonts, sizes, spacing) come from src/theme.ts.
import { createTheme, mergeThemeOverrides, rgba, type MantineColorsTuple } from "@mantine/core"
import { theme as lathe } from "@/theme"

// Ember: orange-red, warm in the light shades. Shade 5 is the accent on dark, 6 the pressed and light-scheme shade.
const ember: MantineColorsTuple = ["#FFF1EB", "#FFE0D4", "#FFC1A8", "#FB9E7B", "#F27A55", "#E8532F", "#D9481F", "#B53B18", "#8E2F14", "#64210E"]

const dark = lathe.colors!.dark!
/** Panels: dark.8 at 0.82 so the city or the yard stays visible behind them. */
const panel = rgba(dark[8], 0.82)

export const stressTheme = mergeThemeOverrides(lathe, createTheme({
  primaryColor: "ember",
  primaryShade: { light: 6, dark: 5 },
  colors: { ember },
  defaultRadius: "xs",
  components: {
    Paper: {
      defaultProps: { withBorder: true, radius: "xs", p: "xs" },
      styles: { root: { backgroundColor: panel, borderColor: dark[4] } },
    },
    Button: { defaultProps: { size: "xs", radius: "xs" } },
    Badge: { defaultProps: { radius: "xs" } },
    Kbd: { defaultProps: { size: "xs" } },
    Progress: { defaultProps: { size: "xs", radius: "xs" } },
    SegmentedControl: { defaultProps: { radius: "xs" } },
    Overlay: { defaultProps: { color: dark[7], backgroundOpacity: 1 } },
  },
}))
