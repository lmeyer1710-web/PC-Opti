import * as React from "react"
import { cn } from "@/lib/utils"

// shadcn/ui card, reduced to a framed panel. No radius, no shadow, no padding of its own:
// content is laid out in seamed cells. `marks` adds the registration marks from style.md.
function Card({ className, marks = true, children, ...props }: React.ComponentProps<"div"> & { marks?: boolean }) {
  return (
    <div data-slot="card" className={cn("relative border border-seam bg-panel", className)} {...props}>
      {marks && <RegistrationMarks />}
      {children}
    </div>
  )
}

function CardHeader({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-header" className={cn("flex h-9 items-center justify-between border-b border-seam px-4", className)} {...props} />
}

function CardTitle({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-title" className={cn("caption", className)} {...props} />
}

function CardContent({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-content" className={cn(className)} {...props} />
}

function CardFooter({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-footer" className={cn("flex items-center justify-end gap-2 border-t border-seam px-4 py-3", className)} {...props} />
}

// 8px L-ticks, 4px outside each corner.
function RegistrationMarks() {
  const tick = "pointer-events-none absolute size-2 border-seam-strong"
  return (
    <>
      <span aria-hidden className={cn(tick, "-left-[5px] -top-[5px] border-l border-t")} />
      <span aria-hidden className={cn(tick, "-right-[5px] -top-[5px] border-r border-t")} />
      <span aria-hidden className={cn(tick, "-bottom-[5px] -left-[5px] border-b border-l")} />
      <span aria-hidden className={cn(tick, "-bottom-[5px] -right-[5px] border-b border-r")} />
    </>
  )
}

export { Card, CardHeader, CardTitle, CardContent, CardFooter, RegistrationMarks }
