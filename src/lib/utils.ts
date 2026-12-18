import { clsx, type ClassValue } from "clsx"
import { extendTailwindMerge } from "tailwind-merge"

// Our type scale (style.md) uses named sizes; tell tailwind-merge they are font sizes,
// not colours, so `text-micro text-fg-muted` keeps both classes.
const twMerge = extendTailwindMerge({
  extend: { classGroups: { "font-size": [{ text: ["micro", "body", "title", "metric", "score"] }] } },
})

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs))
}
