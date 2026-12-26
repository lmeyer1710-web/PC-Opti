import type { Meta, StoryObj } from "@storybook/react-vite"
import { CrashNoteNotice } from "./CrashNoteNotice"

const meta: Meta<typeof CrashNoteNotice> = { component: CrashNoteNotice, title: "Lathe/CrashNoteNotice" }
export default meta
type Story = StoryObj<typeof CrashNoteNotice>
export const WithANote: Story = { args: { note: "Lathe crash note\nLathe 0.9.5 stopped by itself at 2026-12-23 13:20.\nWhere in Lathe: src-tauri/src/scan.rs\nWhat it said: index out of bounds" } }
export const NoNote: Story = { args: { note: null } }
