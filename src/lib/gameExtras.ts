// Save backup and tool shortcuts for the Games hub. Shapes match the desktop commands.

export interface SaveFolder { path: string; files: number; bytes: number }
export interface SaveBackup { dirName: string; takenAt: string; kind: "manual" | "before-restore"; files: number; bytes: number }
export interface GameSaves { listDownloaded: boolean; known: boolean; folders: SaveFolder[]; backups: SaveBackup[]; running: boolean }
export interface SaveListStatus { downloaded: boolean; games: number; updatedAt: number | null; credit: string }

export interface GameTool { id: string; gameId: string; name: string; path: string; args: string; /** The program file is not where the path says. The desktop app sets this; starting it is refused. */ missing?: boolean }

export const sampleSaveStatus: SaveListStatus = { downloaded: true, games: 20000, updatedAt: 1766300000, credit: "Save locations come from the Ludusavi manifest, compiled from PCGamingWiki." }

/** Sample for the browser only. The desktop app never shows this. */
export const sampleGameSaves: GameSaves = {
  listDownloaded: true,
  known: true,
  folders: [{ path: "C:\\Users\\you\\Saved Games\\CD Projekt Red\\Cyberpunk 2077", files: 14, bytes: 52_428_800 }],
  backups: [{ dirName: "2026-12-20_21-40", takenAt: "2026-12-20 21:40", kind: "manual", files: 14, bytes: 52_428_800 }],
  running: false,
}

export const sampleTools: GameTool[] = [
  { id: "t1", gameId: "cp2077", name: "Mod manager", path: "C:\\Tools\\Vortex\\Vortex.exe", args: "" },
  { id: "t2", gameId: "cp2077", name: "Old trainer", path: "D:\\Old\\trainer.exe", args: "", missing: true },
]

export const sizeText = (bytes: number) => (bytes >= 1_048_576 ? `${(bytes / 1_048_576).toFixed(1)} MB` : `${Math.max(1, Math.round(bytes / 1024))} KB`)

export interface GameSize { id: string; name: string; store: string; path: string; bytes: number | null; source: "store" | "folder" | null; missing: boolean; drive: string }
export interface DriveTotal { drive: string; bytes: number; games: number; kind: "hdd" | "sata-ssd" | "nvme" | "ssd" | null; note: string | null }
export interface DiskReport { games: GameSize[]; drives: DriveTotal[]; totalBytes: number; unknown: number }

export const sampleDiskReport: DiskReport = {
  games: [{ id: "cp2077", name: "Cyberpunk 2077", store: "steam", path: "D:\\Games\\Cyberpunk 2077", bytes: 70_866_960_384, source: "store", missing: false, drive: "D:" }],
  drives: [{ drive: "D:", bytes: 70_866_960_384, games: 1, kind: "hdd", note: "This game is on a hard drive. In published tests games load several times slower from a hard drive than from an SSD. If an SSD has room, moving the game there is your choice; Lathe does not move files." }],
  totalBytes: 70_866_960_384,
  unknown: 0,
}

export const driveKindText = (k: DriveTotal["kind"]) => (k ? { hdd: "Hard drive", "sata-ssd": "SATA SSD", nvme: "NVMe SSD", ssd: "Solid-state drive" }[k] : "Windows did not say")
export const bigSizeText = (bytes: number) => (bytes >= 1_073_741_824 ? `${(bytes / 1_073_741_824).toFixed(1)} GB` : sizeText(bytes))
