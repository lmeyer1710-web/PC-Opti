import * as React from "react"
import { Switch as SwitchPrimitive } from "radix-ui"
import { cn } from "@/lib/utils"

// shadcn/ui switch, restyled: square 28x16 track, 1px outline, round thumb (a true circle).
function Switch({ className, ...props }: React.ComponentProps<typeof SwitchPrimitive.Root>) {
  return (
    <SwitchPrimitive.Root
      data-slot="switch"
      className={cn(
        "group inline-flex h-4 w-7 shrink-0 items-center border border-seam-strong bg-transparent px-[2px] transition-colors disabled:cursor-not-allowed disabled:opacity-40 data-[state=checked]:border-cyan",
        className
      )}
      {...props}
    >
      <SwitchPrimitive.Thumb
        data-slot="switch-thumb"
        className="pointer-events-none block size-2.5 circle bg-fg-muted transition-transform data-[state=checked]:translate-x-3 data-[state=checked]:bg-cyan"
      />
    </SwitchPrimitive.Root>
  )
}

export { Switch }
