/** Game upgrades (DLSS, FSR, XeSS files in single-player games). Shapes mirror the camelCase commands. */
export type UpscalerKind = "dlss" | "dlss-fg" | "dlss-rr" | "fsr-dx12" | "fsr-vk" | "xess"

export interface UpgradeOffer {
  newVersion: string
  newSha256: string
  /** Plain words, for example "A newer copy from another game on this PC". */
  source: string
  backupDir: string
}

export interface UpscalerFile {
  kind: UpscalerKind
  file: string
  version: string
  sha256: string
  offer: UpgradeOffer | null
  /** Plain reason when there is no offer, for example "The file is read-only". */
  refusal: string | null
}

export interface GameUpgrade { gameId: string; name: string; online: boolean; running: boolean; files: UpscalerFile[] }

export type SwapState = "inPlace" | "backToOriginal" | "replacedByGame" | "unknown"

export interface UpgradeBackup {
  id: string
  gameId: string
  /** True when Steam's file check, a repair or a game update undid the swap. The screen then offers to apply it again. */
  reverted: boolean
  state: SwapState
  gameName: string
  file: string
  time: string
  backedUpVersion: string
  canRestore: boolean
  /** Why it cannot be restored, for example "The game updated this file since". */
  note: string | null
}

/** Why a swap is gone, in plain words. */
export const revertedText: Record<SwapState, string> = {
  inPlace: "",
  backToOriginal: "The original file is back, probably from a file check or repair.",
  replacedByGame: "The game replaced it with its own file, probably in an update.",
  unknown: "",
}

export const kindName: Record<UpscalerKind, string> = {
  dlss: "DLSS super resolution",
  "dlss-fg": "DLSS frame generation",
  "dlss-rr": "DLSS ray reconstruction",
  "fsr-dx12": "FSR (DirectX 12)",
  "fsr-vk": "FSR (Vulkan)",
  xess: "XeSS",
}
export const kindShort: Record<UpscalerKind, string> = { dlss: "DLSS", "dlss-fg": "DLSS FG", "dlss-rr": "DLSS RR", "fsr-dx12": "FSR", "fsr-vk": "FSR", xess: "XeSS" }

export const shortHash = (h: string) => h.slice(0, 12)

const h = (c: string) => c.repeat(64)
/** Sample for the browser only. The desktop app never shows this. */
export const sampleUpgrades: GameUpgrade[] = [
  {
    gameId: "cp2077", name: "Cyberpunk 2077", online: false, running: false, files: [
      { kind: "dlss", file: "nvngx_dlss.dll", version: "3.5.10", sha256: h("a"), refusal: null, offer: { newVersion: "3.7.10", newSha256: h("b"), source: "A newer copy from another game on this PC", backupDir: "%LOCALAPPDATA%\\Lathe\\dll-backups\\Cyberpunk 2077\\" } },
      { kind: "dlss-fg", file: "nvngx_dlssg.dll", version: "3.7.0", sha256: h("c"), refusal: "This is already the newest copy Lathe can verify.", offer: null },
    ],
  },
  { gameId: "bg3", name: "Baldur's Gate 3", online: false, running: false, files: [{ kind: "fsr-dx12", file: "amd_fidelityfx_dx12.dll", version: "2.0.1", sha256: h("d"), refusal: "The file is read-only. Change that yourself if you want it replaced.", offer: null }] },
  { gameId: "fortnite", name: "Fortnite", online: true, running: false, files: [{ kind: "dlss", file: "nvngx_dlss.dll", version: "3.1.13", sha256: h("e"), refusal: null, offer: null }] },
]
export const sampleBackups: UpgradeBackup[] = [
  { id: "b1", gameId: "hades2", reverted: false, state: "inPlace", gameName: "Hades II", file: "nvngx_dlss.dll", time: "2026-12-19T20:15:00Z", backedUpVersion: "3.5.0", canRestore: true, note: null },
  { id: "b2", gameId: "aw2", reverted: false, state: "unknown", gameName: "Alan Wake 2", file: "nvngx_dlss.dll", time: "2026-12-17T18:02:00Z", backedUpVersion: "3.1.13", canRestore: false, note: "The game updated this file since, so Lathe leaves it alone." },
  { id: "b3", gameId: "cp2077", reverted: true, state: "backToOriginal", gameName: "Cyberpunk 2077", file: "nvngx_dlss.dll", time: "2026-12-18T19:30:00Z", backedUpVersion: "3.5.10", canRestore: true, note: null },
]
