import { defineConfig } from "vite"
import react from "@vitejs/plugin-react"
import path from "node:path"

// Tauri expects a fixed port and no clearing of its output.
export default defineConfig({
  plugins: [react()],
  resolve: { alias: { "@": path.resolve(__dirname, "./src") } },
  clearScreen: false,
  server: { port: 1420, strictPort: true },
  envPrefix: ["VITE_", "TAURI_ENV_*"],
  // Two pages: the app, and the stress test window that Lathe opens for fan and GPU tests.
  // The physics runs on its own threads as module workers (see src/stress/physics-host.ts).
  worker: { format: "es" },
  build: { target: "es2021", outDir: "dist", rollupOptions: { input: { main: path.resolve(__dirname, "index.html"), stress: path.resolve(__dirname, "stress.html") } } },
})
