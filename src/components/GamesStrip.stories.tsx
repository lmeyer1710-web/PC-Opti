import type { Meta, StoryObj } from "@storybook/react-vite"
import type { Game } from "@/lib/api"
import { GamesStrip } from "./GamesStrip"

const meta: Meta<typeof GamesStrip> = { component: GamesStrip, title: "Lathe/GamesStrip", args: { onOpen: () => {} } }
export default meta
type Story = StoryObj<typeof GamesStrip>

const g = (name: string, profileActive: boolean, lastPlayed: string) => ({ id: name, name, store: "Steam", exe: "", lastPlayed, profileActive, profile: {} }) as unknown as Game

export const Recent: Story = { args: { games: [g("Cyberpunk 2077", true, "2026-12-17 22:10"), g("Helldivers 2", false, "2026-12-10 00:05"), g("Baldur's Gate 3", false, "")] } }
export const NoGames: Story = { args: { games: [] } }
