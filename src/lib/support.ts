/** Whether Microsoft still supports this PC's version of Windows (`scan_windows_support`). Dates are data in the app. */
export interface SupportCard {
  /** "ended", "supported" or "unknown" (not covered by Lathe's list, or the list is out of date). */
  state: "ended" | "supported" | "unknown"
  product: string | null
  ends: string | null
  text: string
  sourceTitle: string | null
  sourceUrl: string | null
  checkedOn: string | null
  expires: string | null
}
