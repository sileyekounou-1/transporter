import { Link, useLocation } from "react-router-dom"
import { Button } from "@/components/ui/button"
import { ModeToggle } from "@/components/mode-toggle"
import { LangToggle } from "@/components/lang-toggle"
import { BrandLogo } from "@/components/brand-logo"
import { useI18n } from "@/lib/i18n"
import { cn } from "@/lib/utils"

export function BrandHeader() {
  const loc = useLocation()
  const isAdmin = loc.pathname.startsWith("/admin")
  const isDriver = loc.pathname.startsWith("/chauffeur")
  const { t } = useI18n()
  if (isDriver) return null
  return (
    <header className="sticky top-0 z-40 w-full border-b border-border/60 bg-background/80 backdrop-blur supports-[backdrop-filter]:bg-background/60">
      <div className="mx-auto flex h-16 max-w-7xl items-center justify-between px-4 sm:px-6">
        <Link to="/" className="flex items-center gap-3">
          <BrandLogo />
          <span className="sr-only">Le Transporteur VIP</span>
        </Link>
        <nav className="flex items-center gap-2">
          <Link to="/reserver">
            <Button size="sm" className={cn("hidden sm:inline-flex")}>{t("nav.reserve")}</Button>
          </Link>
          <Link to="/statut">
            <Button size="sm" variant="ghost" className="hidden sm:inline-flex">{t("nav.status")}</Button>
          </Link>
          <Link to={isAdmin ? "/" : "/admin"}>
            <Button size="sm" variant="outline">{isAdmin ? t("nav.site") : t("nav.admin")}</Button>
          </Link>
          <LangToggle />
          <ModeToggle />
        </nav>
      </div>
    </header>
  )
}
