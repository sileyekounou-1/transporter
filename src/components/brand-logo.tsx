import { useEffect, useState } from "react"
import { useTheme } from "@/components/theme-provider"
import { cn } from "@/lib/utils"

type Props = {
  className?: string
  alt?: string
}

function getSystemDark() {
  if (typeof window === "undefined") return false
  return window.matchMedia("(prefers-color-scheme: dark)").matches
}

export function BrandLogo({ className, alt = "Le Transporteur VIP" }: Props) {
  const { theme } = useTheme()
  const [isDark, setIsDark] = useState<boolean>(() => {
    if (typeof document === "undefined") return true
    return document.documentElement.classList.contains("dark")
  })

  useEffect(() => {
    const resolve = () => {
      if (theme === "system") {
        setIsDark(getSystemDark())
      } else {
        setIsDark(theme === "dark")
      }
    }
    resolve()
    if (theme === "system") {
      const mq = window.matchMedia("(prefers-color-scheme: dark)")
      const h = () => resolve()
      mq.addEventListener("change", h)
      return () => mq.removeEventListener("change", h)
    }
  }, [theme])

  const src = isDark ? "/LOGO_TRVIP_BLANC.png" : "/LOGO_TRVIP_NOIR.png"
  return <img src={src} alt={alt} className={cn("h-10 w-auto", className)} />
}
