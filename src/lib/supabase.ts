import { createClient } from "@supabase/supabase-js"

const url = import.meta.env.VITE_SUPABASE_URL as string
const anon = import.meta.env.VITE_SUPABASE_ANON_KEY as string

export const supabase = createClient(url, anon, {
  auth: { persistSession: true, autoRefreshToken: true },
})

export type Direction = "cotonou_to_lome" | "lome_to_cotonou"
export type Formula = "covoiturage" | "privatisation"

export const BRAND_NAME = "Le Transporteur VIP"
export const BRAND_TAGLINE_FR = "Chaque trajet mérite un confort VIP."
export const BRAND_TAGLINE_EN = "Every trip deserves VIP comfort."

export const DIRECTION_LABEL: Record<Direction, string> = {
  cotonou_to_lome: "Cotonou → Lomé",
  lome_to_cotonou: "Lomé → Cotonou",
}

export const DIRECTION_TIMES: Record<Direction, { weekday: string[]; sunday: string[] }> = {
  cotonou_to_lome: { weekday: ["07:00", "15:00"], sunday: ["10:00", "14:00"] },
  lome_to_cotonou: { weekday: ["07:00", "15:00"], sunday: ["10:00", "14:00"] },
}

export function getDefaultTime(direction: Direction, date?: Date): string {
  const d = date ?? new Date()
  const isSunday = d.getDay() === 0
  const times = DIRECTION_TIMES[direction]
  return isSunday ? times.sunday[0] : times.weekday[0]
}

export const KKIAPAY_URL =
  "https://direct.kkiapay.me/42362/ticket-le-transporteur-vip-C4qrszIzt"

export const COVOITURAGE_PRICE = 10000
export const PRIVATISATION_MIN_PRICE = 35000
export const DAILY_CAPACITY = 3

export const WHATSAPP_NUMBER_DISPLAY = "+229 (01) 66 25 61 18"
export const WHATSAPP_NUMBER_INTL = "22966256118"
export const WHATSAPP_LINK = `https://wa.me/${WHATSAPP_NUMBER_INTL}`
export const PHONE_NUMBER = "+2290166256118"

export async function logAudit(entry: {
  action: string
  resource: string
  resource_id?: string
  metadata?: Record<string, unknown>
  success?: boolean
}) {
  // The audit trail is writable by staff only, so this is a no-op for visitors.
  // It is kept best-effort on purpose: a rejected write must never break a flow.
  try {
    await supabase.from("audit_logs").insert({
      action: entry.action,
      resource: entry.resource,
      resource_id: entry.resource_id || "",
      metadata: entry.metadata || {},
      success: entry.success !== false,
      user_agent: typeof navigator !== "undefined" ? navigator.userAgent : "",
    })
  } catch {
    // best-effort, never block the flow
  }
}
