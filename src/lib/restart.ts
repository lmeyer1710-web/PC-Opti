/** What Windows says about a pending restart (`get_pending_restart`). `pending` is null when it could not be read. */
export interface PendingRestart {
  pending: boolean | null
  /** One plain sentence per source that says a restart is waiting. */
  reasons: string[]
  /** Text to show: when a restart is waiting, or when it could not be read. Null when none is waiting. */
  notice: string | null
}
