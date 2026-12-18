/** Continues a table's row rules into the empty space below it, like ruled paper. */
export function RuledFill({ row = 44 }: { row?: number }) {
  return (
    <div
      aria-hidden
      className="min-h-0 flex-1"
      style={{ backgroundImage: `repeating-linear-gradient(to bottom, transparent 0, transparent ${row - 1}px, var(--color-seam) ${row - 1}px, var(--color-seam) ${row}px)` }}
    />
  )
}
