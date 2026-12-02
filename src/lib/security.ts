import * as zxcvbnModule from "zxcvbn"
const zxcvbn: typeof import("zxcvbn") =
  (zxcvbnModule as { default?: typeof import("zxcvbn") }).default ??
  (zxcvbnModule as unknown as typeof import("zxcvbn"))
import { supabase } from "./supabase"

export const MIN_PASSWORD_LENGTH = 12

export type PasswordCheck = {
  ok: boolean
  score: 0 | 1 | 2 | 3 | 4
  reasons: string[]
}

export function evaluatePassword(pw: string): PasswordCheck {
  const reasons: string[] = []
  if (pw.length < MIN_PASSWORD_LENGTH) reasons.push(`min ${MIN_PASSWORD_LENGTH} caractères`)
  if (!/[A-Z]/.test(pw)) reasons.push("au moins une majuscule")
  if (!/[a-z]/.test(pw)) reasons.push("au moins une minuscule")
  if (!/[0-9]/.test(pw)) reasons.push("au moins un chiffre")
  if (!/[^A-Za-z0-9]/.test(pw)) reasons.push("au moins un caractère spécial")
  const r = zxcvbn(pw)
  const score = r.score as 0 | 1 | 2 | 3 | 4
  if (score < 3) reasons.push("mot de passe trop commun")
  return { ok: reasons.length === 0 && score >= 3, score, reasons }
}

async function sha256Hex(s: string): Promise<string> {
  const buf = new TextEncoder().encode(s)
  const hash = await crypto.subtle.digest("SHA-256", buf)
  return Array.from(new Uint8Array(hash)).map((b) => b.toString(16).padStart(2, "0")).join("")
}

export async function isPasswordBreached(pw: string): Promise<boolean> {
  try {
    const hex = await sha256Hex(pw)
    const prefix = hex.substring(0, 5).toUpperCase()
    const suffix = hex.substring(5).toUpperCase()
    const res = await fetch(`https://api.pwnedpasswords.com/range/${prefix}`, {
      headers: { "Add-Padding": "true" },
    })
    if (!res.ok) return false
    const text = await res.text()
    return text.split("\n").some((line) => line.split(":")[0]?.trim() === suffix)
  } catch {
    return false
  }
}

export async function recordPasswordHash(pw: string): Promise<{ ok: boolean; reused?: boolean }> {
  const hex = await sha256Hex(pw)
  const { data } = await supabase.rpc("password_record", { p_hash_hex: hex })
  const r = data as { ok: boolean; error?: string } | null
  if (!r?.ok && r?.error === "reused") return { ok: false, reused: true }
  return { ok: !!r?.ok }
}

const FP_KEY = "tvip-fingerprint"

export function deviceFingerprint(): string {
  if (typeof window === "undefined") return ""
  let fp = localStorage.getItem(FP_KEY)
  if (fp) return fp
  const canvas = document.createElement("canvas")
  canvas.width = 200
  canvas.height = 50
  const ctx = canvas.getContext("2d")
  let canvasHash = ""
  if (ctx) {
    ctx.textBaseline = "top"
    ctx.font = "14px Arial"
    ctx.fillStyle = "#f60"
    ctx.fillRect(0, 0, 200, 50)
    ctx.fillStyle = "#069"
    ctx.fillText("TRVIP", 2, 15)
    canvasHash = canvas.toDataURL().substring(22, 80)
  }
  const parts = [
    navigator.userAgent,
    navigator.language,
    `${screen.width}x${screen.height}x${screen.colorDepth}`,
    new Date().getTimezoneOffset().toString(),
    navigator.hardwareConcurrency?.toString() || "",
    canvasHash,
  ]
  const raw = parts.join("|")
  let h = 0
  for (let i = 0; i < raw.length; i++) {
    h = (h << 5) - h + raw.charCodeAt(i)
    h |= 0
  }
  fp = `fp_${Math.abs(h).toString(36)}_${Date.now().toString(36)}`
  localStorage.setItem(FP_KEY, fp)
  return fp
}

export async function rateLimitHit(
  scope: string,
  key: string,
  max: number,
  windowSeconds: number
): Promise<{ allowed: boolean; remaining: number }> {
  const { data } = await supabase.rpc("rate_limit_hit", {
    p_scope: scope,
    p_key: key,
    p_max: max,
    p_window_seconds: windowSeconds,
  })
  const r = (data as { allowed: boolean; remaining: number } | null) ?? { allowed: true, remaining: max }
  return r
}

export async function recordLoginAttempt(identifier: string, success: boolean) {
  try {
    await supabase.rpc("record_login_attempt", {
      p_identifier: identifier,
      p_success: success,
      p_ip: "",
      p_user_agent: typeof navigator !== "undefined" ? navigator.userAgent : "",
    })
  } catch {
    // best-effort
  }
}

export async function registerAdminSession(): Promise<string | null> {
  const fp = deviceFingerprint()
  const { data } = await supabase.rpc("register_admin_session", {
    p_fingerprint: fp,
    p_user_agent: navigator.userAgent,
    p_ip: "",
  })
  const r = data as { ok: boolean; session_id?: string } | null
  return r?.session_id ?? null
}

export async function touchAdminSession(sessionId: string) {
  try {
    await supabase.rpc("touch_admin_session", { p_session_id: sessionId })
  } catch {
    // best-effort
  }
}

export async function revokeAdminSession(sessionId: string) {
  try {
    await supabase.rpc("revoke_admin_session", { p_session_id: sessionId })
  } catch {
    // best-effort
  }
}
