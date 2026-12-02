import type { Direction } from "@/lib/supabase"

// Benin = Africa/Porto-Novo (UTC+1), Togo = Africa/Lome (UTC+0)
const TZ: Record<Direction, string> = {
  cotonou_to_lome: "Africa/Porto-Novo",
  lome_to_cotonou: "Africa/Lome",
}

export function getTimeZone(direction: Direction): string {
  return TZ[direction]
}

function partsInZone(date: Date, timeZone: string) {
  const fmt = new Intl.DateTimeFormat("en-GB", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
  })
  const parts = fmt.formatToParts(date)
  const get = (t: string) => Number(parts.find((p) => p.type === t)?.value || 0)
  return {
    year: get("year"),
    month: get("month"),
    day: get("day"),
    hour: get("hour"),
    minute: get("minute"),
    second: get("second"),
  }
}

// Today (start of day) in the given direction's timezone, expressed as a local-midnight Date
// so it can be compared to react-day-picker's `Date` values (which are midnight local).
export function getTodayInDirection(direction: Direction): Date {
  const p = partsInZone(new Date(), TZ[direction])
  return new Date(p.year, p.month - 1, p.day)
}

// Is d (local-midnight Date) strictly before today in the given direction's timezone?
export function isPastDateForDirection(d: Date, direction: Direction): boolean {
  const today = getTodayInDirection(direction)
  const candidate = new Date(d.getFullYear(), d.getMonth(), d.getDate())
  return candidate.getTime() < today.getTime()
}

// Minutes since midnight in the given direction's timezone
export function nowMinutesInDirection(direction: Direction): number {
  const p = partsInZone(new Date(), TZ[direction])
  return p.hour * 60 + p.minute
}

// Is (date, "HH:MM") already past in the direction's timezone?
export function isPastDateTimeForDirection(
  date: Date,
  hhmm: string,
  direction: Direction
): boolean {
  const today = getTodayInDirection(direction)
  const candidate = new Date(date.getFullYear(), date.getMonth(), date.getDate())
  if (candidate.getTime() < today.getTime()) return true
  if (candidate.getTime() > today.getTime()) return false
  const [h, m] = hhmm.split(":").map((n) => Number(n) || 0)
  const slotMin = h * 60 + m
  return slotMin <= nowMinutesInDirection(direction)
}

// Build an ISO string representing (yyyy-mm-dd HH:MM:SS) in the given direction's timezone.
// Works by finding the UTC instant whose zone-local wall clock equals the target.
export function zonedWallTimeToISO(
  date: Date,
  hhmmss: string,
  direction: Direction
): string {
  const tz = TZ[direction]
  const [h, mi, s] = hhmmss.split(":").map((n) => Number(n) || 0)
  const targetY = date.getFullYear()
  const targetM = date.getMonth() + 1
  const targetD = date.getDate()
  // Start with a naive UTC guess
  let utcGuess = Date.UTC(targetY, targetM - 1, targetD, h, mi, s)
  // Iterate twice to converge on DST/offset
  for (let i = 0; i < 3; i++) {
    const parts = partsInZone(new Date(utcGuess), tz)
    const guessAsLocal = Date.UTC(
      parts.year,
      parts.month - 1,
      parts.day,
      parts.hour,
      parts.minute,
      parts.second
    )
    const target = Date.UTC(targetY, targetM - 1, targetD, h, mi, s)
    const diff = target - guessAsLocal
    if (diff === 0) break
    utcGuess += diff
  }
  return new Date(utcGuess).toISOString()
}

export function tzLabel(direction: Direction): string {
  return direction === "cotonou_to_lome" ? "Bénin (GMT+1)" : "Togo (GMT)"
}
