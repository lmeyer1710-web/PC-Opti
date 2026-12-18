import * as React from "react"
import { Slot } from "radix-ui"
import { cn } from "@/lib/utils"

// shadcn/ui sidebar, reduced to the parts a fixed desktop rail needs (no sheet, cookie
// state or collapse). Same part names, restyled: 224px rail, 1px seam, 36px items,
// active item marked by a 2px cyan bar.
function Sidebar({ className, ...props }: React.ComponentProps<"aside">) {
  return <aside data-slot="sidebar" className={cn("flex h-full w-56 shrink-0 flex-col border-r border-seam bg-bg", className)} {...props} />
}

function SidebarHeader({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="sidebar-header" className={cn("flex h-12 shrink-0 items-center border-b border-seam px-4", className)} {...props} />
}

function SidebarContent({ className, ...props }: React.ComponentProps<"nav">) {
  return <nav data-slot="sidebar-content" className={cn("flex flex-1 flex-col py-2", className)} {...props} />
}

function SidebarMenu({ className, ...props }: React.ComponentProps<"ul">) {
  return <ul data-slot="sidebar-menu" className={cn("flex flex-col", className)} {...props} />
}

function SidebarMenuItem({ className, ...props }: React.ComponentProps<"li">) {
  return <li data-slot="sidebar-menu-item" className={cn(className)} {...props} />
}

function SidebarMenuButton({
  className,
  isActive = false,
  asChild = false,
  ...props
}: React.ComponentProps<"button"> & { isActive?: boolean; asChild?: boolean }) {
  const Comp = asChild ? Slot.Root : "button"
  return (
    <Comp
      data-slot="sidebar-menu-button"
      data-active={isActive}
      aria-current={isActive ? "page" : undefined}
      className={cn(
        "relative flex h-9 w-full items-center gap-3 px-4 text-left text-body text-fg-muted transition-colors hover:text-fg [&_svg]:size-4 [&_svg]:shrink-0",
        "data-[active=true]:text-fg data-[active=true]:[&>span:first-child]:text-cyan data-[active=true]:before:absolute data-[active=true]:before:inset-y-0 data-[active=true]:before:left-0 data-[active=true]:before:w-0.5 data-[active=true]:before:bg-cyan",
        className
      )}
      {...props}
    />
  )
}

function SidebarFooter({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="sidebar-footer" className={cn("border-t border-seam px-4 py-3", className)} {...props} />
}

export { Sidebar, SidebarHeader, SidebarContent, SidebarMenu, SidebarMenuItem, SidebarMenuButton, SidebarFooter }
