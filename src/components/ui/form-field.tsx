import * as React from "react"
import { cn } from "@/lib/utils"

function FormField({
  className,
  loose = false,
  ...props
}: React.ComponentProps<"div"> & { loose?: boolean }) {
  return (
    <div
      data-slot="form-field"
      className={cn(loose ? "space-y-3" : "space-y-2", className)}
      {...props}
    />
  )
}

function FormHint({ className, ...props }: React.ComponentProps<"p">) {
  return (
    <p
      data-slot="form-hint"
      className={cn("mt-1.5 text-xs text-muted-foreground", className)}
      {...props}
    />
  )
}

export { FormField, FormHint }
