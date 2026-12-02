import { supabase } from "./supabase"

export type Role = "super_admin" | "admin" | "agent"

export type Permission =
  | "bookings.read"
  | "bookings.write"
  | "vehicles.read"
  | "vehicles.write"
  | "drivers.read"
  | "drivers.write"
  | "coupons.read"
  | "coupons.write"
  | "accommodation.read"
  | "accommodation.write"
  | "partners.read"
  | "partners.write"
  | "incidents.read"
  | "incidents.write"
  | "dashboard.read"
  | "settings.read"
  | "settings.write"

const MATRIX: Record<Role, Permission[]> = {
  super_admin: [
    "bookings.read", "bookings.write",
    "vehicles.read", "vehicles.write",
    "drivers.read", "drivers.write",
    "coupons.read", "coupons.write",
    "accommodation.read", "accommodation.write",
    "partners.read", "partners.write",
    "incidents.read", "incidents.write",
    "dashboard.read",
    "settings.read", "settings.write",
  ],
  admin: [
    "bookings.read", "bookings.write",
    "vehicles.read", "vehicles.write",
    "drivers.read", "drivers.write",
    "coupons.read", "coupons.write",
    "accommodation.read", "accommodation.write",
    "partners.read", "partners.write",
    "incidents.read", "incidents.write",
    "dashboard.read",
    "settings.read", "settings.write",
  ],
  agent: [
    "bookings.read", "bookings.write",
    "accommodation.read", "accommodation.write",
    "partners.read",
    "dashboard.read",
  ],
}

export function can(role: Role | null | undefined, perm: Permission): boolean {
  if (!role) return false
  return MATRIX[role]?.includes(perm) ?? false
}

export async function fetchAdminRole(userId: string): Promise<Role | null> {
  const { data } = await supabase
    .from("admin_users")
    .select("role")
    .eq("user_id", userId)
    .maybeSingle()
  const r = (data?.role || "").toString() as Role
  if (r === "super_admin" || r === "admin" || r === "agent") return r
  return null
}
