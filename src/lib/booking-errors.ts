export type BookingErrorReason = "trip_full" | "vehicle_taken" | "too_many_pending"

const REASONS: BookingErrorReason[] = ["trip_full", "vehicle_taken", "too_many_pending"]

const ADMIN_MESSAGES: Record<BookingErrorReason, string> = {
  trip_full: "Départ complet : plus assez de places ou de véhicules pour cette date.",
  vehicle_taken: "Ce véhicule est déjà réservé sur ce créneau.",
  too_many_pending: "Ce client a trop de réservations en attente de paiement.",
}

type ErrorLike = unknown

// Capacity guard raises these codes as the exception message, possibly with surrounding context.
export function bookingErrorReason(error: ErrorLike): BookingErrorReason | null {
  const message =
    error && typeof error === "object" && "message" in error && typeof error.message === "string" ? error.message : ""
  return REASONS.find((r) => message.includes(r)) ?? null
}

export function adminBookingErrorMessage(error: ErrorLike, fallback: string): string {
  const reason = bookingErrorReason(error)
  return reason ? ADMIN_MESSAGES[reason] : fallback
}
