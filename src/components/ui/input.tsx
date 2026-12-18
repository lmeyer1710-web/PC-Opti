import * as React from "react"
import { cn } from "@/lib/utils"

// shadcn/ui input, restyled: transparent fill, 1px seam, square.
function Input({ className, type, ...props }: React.ComponentProps<"input">) {
  return (
    <input
      type={type}
      data-slot="input"
      className={cn(
        "h-8 w-full min-w-0 border border-seam-strong bg-transparent px-2 text-body text-fg placeholder:text-fg-dim disabled:text-fg-dim",
        className
      )}
      {...props}
    />
  )
}

export { Input }
