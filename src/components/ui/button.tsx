import * as React from "react"
import { cva, type VariantProps } from "class-variance-authority"
import { Slot } from "radix-ui"
import { cn } from "@/lib/utils"

// shadcn/ui button, restyled to style.md: square, flat, no ring utilities.
const buttonVariants = cva(
  "inline-flex shrink-0 items-center justify-center gap-2 whitespace-nowrap border text-body font-medium transition-colors disabled:pointer-events-none disabled:text-fg-dim [&_svg]:pointer-events-none [&_svg]:size-4 [&_svg]:shrink-0",
  {
    variants: {
      variant: {
        primary: "border-primary-bg bg-primary-bg text-primary-fg hover:border-fg-muted hover:bg-fg-muted disabled:border-seam disabled:bg-seam",
        secondary: "border-seam-strong bg-transparent text-fg hover:bg-panel-raised",
        ghost: "border-transparent bg-transparent text-fg-muted hover:text-fg",
        destructive: "border-seam-strong bg-transparent text-risk-high hover:bg-panel-raised",
      },
      size: {
        default: "h-8 px-3",
        sm: "h-7 px-2",
        icon: "size-8",
        band: "h-full px-6",
      },
    },
    defaultVariants: { variant: "secondary", size: "default" },
  }
)

function Button({
  className,
  variant = "secondary",
  size = "default",
  asChild = false,
  ...props
}: React.ComponentProps<"button"> & VariantProps<typeof buttonVariants> & { asChild?: boolean }) {
  const Comp = asChild ? Slot.Root : "button"
  return <Comp data-slot="button" data-variant={variant} className={cn(buttonVariants({ variant, size, className }))} {...props} />
}

export { Button, buttonVariants }
