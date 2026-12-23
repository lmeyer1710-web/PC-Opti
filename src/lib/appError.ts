// The error shape every command hands to a screen: a code to branch on and one plain sentence that is safe
// to show as it is. Rust (`AppError` in pcopti-core) sends { code, message }; commands that have not been
// converted yet still reject with a plain string. toAppError takes either, or anything else a rejection can
// be, and always returns a valid { code, message }.

export type ErrorCode = "denied" | "not_found" | "damaged" | "busy" | "unsupported" | "offline" | "needs_admin" | "failed"

export interface AppError {
  code: ErrorCode
  message: string
}

const CODES: readonly ErrorCode[] = ["denied", "not_found", "damaged", "busy", "unsupported", "offline", "needs_admin", "failed"]
const FALLBACK = "Something went wrong."
const MAX = 300

function clean(s: string): string {
  // Control characters (including escape sequences) become spaces; the length is capped.
  // eslint-disable-next-line no-control-regex
  return s.replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").trim().slice(0, MAX)
}

export function toAppError(e: unknown): AppError {
  if (typeof e === "string") return { code: "failed", message: clean(e) || FALLBACK }
  if (e instanceof Error) return { code: "failed", message: clean(e.message) || FALLBACK }
  if (e && typeof e === "object") {
    const o = e as { code?: unknown; message?: unknown }
    const message = typeof o.message === "string" ? clean(o.message) : ""
    const code = typeof o.code === "string" && (CODES as readonly string[]).includes(o.code) ? (o.code as ErrorCode) : "failed"
    return { code, message: message || FALLBACK }
  }
  return { code: "failed", message: FALLBACK }
}
