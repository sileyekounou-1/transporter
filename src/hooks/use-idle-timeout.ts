import { useEffect, useRef, useState } from "react"

const IDLE_MS = 15 * 60 * 1000
const WARNING_MS = 2 * 60 * 1000

export function useIdleTimeout(onTimeout: () => void, enabled: boolean) {
  const [showWarning, setShowWarning] = useState(false)
  const idleTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const warnTimer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => {
    if (!enabled) return
    const reset = () => {
      setShowWarning(false)
      if (idleTimer.current) clearTimeout(idleTimer.current)
      if (warnTimer.current) clearTimeout(warnTimer.current)
      warnTimer.current = setTimeout(() => setShowWarning(true), IDLE_MS - WARNING_MS)
      idleTimer.current = setTimeout(() => onTimeout(), IDLE_MS)
    }
    const events = ["mousemove", "keydown", "click", "touchstart", "scroll"]
    events.forEach((e) => window.addEventListener(e, reset, { passive: true }))
    reset()
    return () => {
      events.forEach((e) => window.removeEventListener(e, reset))
      if (idleTimer.current) clearTimeout(idleTimer.current)
      if (warnTimer.current) clearTimeout(warnTimer.current)
    }
  }, [enabled, onTimeout])

  return { showWarning }
}
