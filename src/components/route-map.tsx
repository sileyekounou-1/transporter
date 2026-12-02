import { ExternalLink, MapPin } from "lucide-react"
import { cn } from "@/lib/utils"

type Props = {
  name: string
  city?: string
  mapsUrl: string
  active?: boolean
  onClick?: () => void
  className?: string
}

export function RouteMapPoint({ name, city, mapsUrl, active, onClick, className }: Props) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={cn(
        "group relative flex w-full items-center gap-3 rounded-xl border bg-card p-4 text-left transition-all",
        active ? "border-primary ring-2 ring-primary/40" : "border-border hover:border-primary/40",
        className
      )}
    >
      <span
        className={cn(
          "flex size-10 shrink-0 items-center justify-center rounded-full",
          active ? "bg-primary text-primary-foreground" : "bg-accent text-accent-foreground"
        )}
      >
        <MapPin className="size-5" />
      </span>
      <span className="flex flex-1 flex-col">
        <span className="font-semibold text-card-foreground">{name}</span>
        {city && <span className="text-xs text-muted-foreground">{city}</span>}
      </span>
      <a
        href={mapsUrl}
        target="_blank"
        rel="noreferrer noopener"
        onClick={(e) => e.stopPropagation()}
        className="flex items-center gap-1 text-xs font-medium text-primary hover:underline"
      >
        Maps <ExternalLink className="size-3" />
      </a>
    </button>
  )
}
