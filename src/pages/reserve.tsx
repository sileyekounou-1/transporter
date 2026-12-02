import { useEffect, useMemo, useState } from "react"
import { useNavigate } from "react-router-dom"
import { toast } from "sonner"
import { format, addDays } from "date-fns"
import { fr, enGB } from "date-fns/locale"
import { ArrowLeft, ArrowRight, Calendar as CalendarIcon, Clock, Coffee, Loader as Loader2, Luggage, MapPin, ShieldCheck, Users, UtensilsCrossed } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { FormField, FormHint } from "@/components/ui/form-field"
import { Textarea } from "@/components/ui/textarea"
import { Switch } from "@/components/ui/switch"
import { Checkbox } from "@/components/ui/checkbox"
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group"
import { Progress } from "@/components/ui/progress"
import { Badge } from "@/components/ui/badge"
import { Alert, AlertDescription } from "@/components/ui/alert"
import { Calendar } from "@/components/ui/calendar"
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover"
import { Separator } from "@/components/ui/separator"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { RouteMapPoint } from "@/components/route-map"
import { cn } from "@/lib/utils"
import { useI18n } from "@/lib/i18n"
import { bookingErrorReason } from "@/lib/booking-errors"
import {
  COVOITURAGE_PRICE,
  DAILY_CAPACITY,
  supabase,
  type Direction,
} from "@/lib/supabase"
import {
  isPastDateTimeForDirection,
  tzLabel,
  zonedWallTimeToISO,
} from "@/lib/timezone"

type Location = {
  id: string
  name: string
  city: string
  direction: Direction
  maps_url: string
  display_order: number
}

type TravelZone = {
  id: string
  name: string
  origin_city: string
  destination_city: string
}

type DepartureTimeRow = {
  id: string
  zone_id: string
  departure_time: string
  label: string
  day_type: "weekday" | "sunday"
}

type FormState = {
  formula: "covoiturage"
  direction: Direction
  date: Date | undefined
  locationId: string
  passengerCount: number
  urgent: boolean
  firstName: string
  lastName: string
  nationality: string
  whatsapp: string
  email: string
  needsVisa: boolean
  hasYellowCard: boolean
  emergencyContact: string
  notes: string
  baggageCount: number
  baggageDetails: string
  parcelOnly: boolean
  parcelCategory: string
  parcelFragile: boolean
  crepeType: "" | "sucree" | "salee"
  drinkType: "" | "cafe" | "the"
  acquisitionChannel: string
  termsAccepted: boolean
  couponCode: string
  couponDiscount: number
  couponId: string
  idDocument: File | null
  yellowCardFile: File | null
  roundTrip: boolean
  returnDate: Date | undefined
  luggageWeightKg: number
  groupPassengers: { first_name: string; last_name: string; whatsapp: string }[]
  departureTime: string
  returnDepartureTime: string
}

type TFn = (key: string, vars?: Record<string, string | number>) => string
type Lang = "fr" | "en"

function getMinReturnDate(outboundDate: Date, outboundTime: string, reverseTime: string): Date {
  const outboundHour = parseInt(outboundTime.split(":")[0], 10)
  const returnHour = parseInt(reverseTime.split(":")[0], 10)
  if (outboundHour >= returnHour) {
    return addDays(outboundDate, 1)
  }
  return outboundDate
}

export default function ReservePage() {
  const navigate = useNavigate()
  const { t, lang } = useI18n()
  const [step, setStep] = useState(0)
  const [submitting, setSubmitting] = useState(false)
  const [locations, setLocations] = useState<Location[]>([])
  const [zones, setZones] = useState<TravelZone[]>([])
  const [departureTimes, setDepartureTimes] = useState<DepartureTimeRow[]>([])
  const [availability, setAvailability] = useState<{
    ok: boolean
    remaining: number
    capacity: number
    vehiclesFree?: number
    reason?: string
    checking: boolean
  }>({ ok: true, remaining: DAILY_CAPACITY, capacity: DAILY_CAPACITY, checking: false })
  const [disabledDays, setDisabledDays] = useState<{ day: string; direction: string | null; formula: string | null; reason: string }[]>([])
  const [luggageConfig, setLuggageConfig] = useState({ included_kg: 20, excess_fee_per_kg: 300 })
  const [returnAvailability, setReturnAvailability] = useState<{
    ok: boolean
    remaining: number
    capacity: number
    vehiclesFree?: number
    reason?: string
    checking: boolean
  }>({ ok: true, remaining: DAILY_CAPACITY, capacity: DAILY_CAPACITY, checking: false })

  const [parcelConfig, setParcelConfig] = useState<{
    enabled: boolean
    categories: { key: string; label_fr: string; label_en: string; price: number; description_fr: string; description_en: string }[]
    fragile_surcharge: number
    restricted_items_fr: string
    restricted_items_en: string
    note_fr: string
    note_en: string
  } | null>(null)

  const STEPS = [
    t("reserve.stepTrip"),
    t("reserve.stepTraveler"),
    t("reserve.stepOptions"),
    t("reserve.stepCollation"),
    t("reserve.stepRecap"),
  ]

  const [f, setF] = useState<FormState>({
    formula: "covoiturage",
    direction: "cotonou_to_lome",
    date: addDays(new Date(), 1),
    locationId: "",
    passengerCount: 1,
    urgent: false,
    firstName: "",
    lastName: "",
    nationality: "",
    whatsapp: "",
    email: "",
    needsVisa: false,
    hasYellowCard: false,
    emergencyContact: "",
    notes: "",
    baggageCount: 0,
    baggageDetails: "",
    parcelOnly: false,
    parcelCategory: "",
    parcelFragile: false,
    crepeType: "",
    drinkType: "",
    acquisitionChannel: "",
    termsAccepted: false,
    couponCode: "",
    couponDiscount: 0,
    couponId: "",
    idDocument: null,
    yellowCardFile: null,
    roundTrip: false,
    returnDate: undefined,
    luggageWeightKg: 0,
    groupPassengers: [],
    departureTime: "",
    returnDepartureTime: "",
  })

  useEffect(() => {
    supabase
      .from("embarkation_locations")
      .select("id, name, city, direction, maps_url, display_order")
      .eq("is_active", true)
      .order("display_order")
      .then(({ data }) => setLocations((data as Location[]) || []))
    supabase
      .from("travel_zones")
      .select("id, name, origin_city, destination_city")
      .eq("is_active", true)
      .order("sort_order")
      .then(({ data }) => setZones((data as TravelZone[]) || []))
    supabase
      .from("departure_times")
      .select("id, zone_id, departure_time, label, day_type")
      .eq("is_active", true)
      .order("departure_time")
      .then(({ data }) => setDepartureTimes((data as DepartureTimeRow[]) || []))
    const today = new Date()
    const to = new Date(today.getTime() + 180 * 86400000)
    supabase
      .rpc("list_disabled_days_public", {
        p_from: format(today, "yyyy-MM-dd"),
        p_to: format(to, "yyyy-MM-dd"),
      })
      .then(({ data }) => {
        setDisabledDays(
          ((data as { day: string; direction: string | null; formula: string | null; reason: string }[]) || []).map((r) => ({
            day: r.day,
            direction: r.direction ?? null,
            formula: r.formula ?? null,
            reason: r.reason || "",
          }))
        )
      })
    supabase
      .from("app_settings")
      .select("value")
      .eq("key", "luggage")
      .maybeSingle()
      .then(({ data }) => {
        const v = data?.value as { included_kg?: number; excess_fee_per_kg?: number } | null
        if (v && typeof v.included_kg === "number" && typeof v.excess_fee_per_kg === "number") {
          setLuggageConfig({ included_kg: v.included_kg, excess_fee_per_kg: v.excess_fee_per_kg })
        }
      })
    supabase
      .from("app_settings")
      .select("value")
      .eq("key", "parcel_pricing")
      .maybeSingle()
      .then(({ data }) => {
        if (data?.value) setParcelConfig(data.value as typeof parcelConfig)
      })
  }, [])

  function isDayDisabled(d: Date, direction?: Direction, formula?: string): boolean {
    const key = format(d, "yyyy-MM-dd")
    return disabledDays.some((c) => {
      if (c.day !== key) return false
      if (c.direction && c.direction !== (direction ?? f.direction)) return false
      if (c.formula && c.formula !== (formula ?? "covoiturage")) return false
      return true
    })
  }

  // Derive zone for direction and available times
  function getZoneForDirection(dir: Direction): TravelZone | undefined {
    const [origin, , dest] = dir.split("_") as [string, string, string]
    return zones.find((z) => z.origin_city === origin && z.destination_city === dest)
  }
  const currentZone = getZoneForDirection(f.direction)
  const reverseDir: Direction =
    f.direction === "cotonou_to_lome" ? "lome_to_cotonou" : "cotonou_to_lome"
  const reverseZone = getZoneForDirection(reverseDir)
  const selectedDayType = f.date && f.date.getDay() === 0 ? "sunday" : "weekday"
  const currentTimes = currentZone
    ? departureTimes.filter((dt) => dt.zone_id === currentZone.id && dt.day_type === selectedDayType)
    : []
  const returnDayType = f.returnDate && f.returnDate.getDay() === 0 ? "sunday" : "weekday"
  const reverseTimes = reverseZone
    ? departureTimes.filter((dt) => dt.zone_id === reverseZone.id && dt.day_type === returnDayType)
    : []
  const currentDepartureTime = f.departureTime || currentTimes[0]?.departure_time || "07:00"
  const reverseDepartureTime = f.returnDepartureTime || reverseTimes[0]?.departure_time || "16:00"

  // Auto-select first departure time when direction changes or times load
  useEffect(() => {
    if (currentTimes.length > 0 && !currentTimes.some((t) => t.departure_time === f.departureTime)) {
      setF((p) => ({ ...p, departureTime: currentTimes[0].departure_time }))
    }
  }, [f.direction, selectedDayType, currentTimes.length])

  useEffect(() => {
    if (reverseTimes.length > 0 && !reverseTimes.some((t) => t.departure_time === f.returnDepartureTime)) {
      setF((p) => ({ ...p, returnDepartureTime: reverseTimes[0].departure_time }))
    }
  }, [f.direction, f.returnDate, reverseTimes.length])

  useEffect(() => {
    if (!f.date || !currentDepartureTime) return
    let cancelled = false
    setAvailability((p) => ({ ...p, checking: true }))
    supabase
      .rpc("check_trip_availability", {
        p_direction: f.direction,
        p_trip_date: format(f.date, "yyyy-MM-dd"),
        p_passenger_count: f.passengerCount,
        p_formula: "covoiturage",
        p_departure_time: currentDepartureTime,
      })
      .then(({ data, error }) => {
        if (cancelled) return
        if (error) {
          toast.error(t("reserve.avail.unknown"))
          setAvailability({ ok: false, remaining: 0, capacity: DAILY_CAPACITY, reason: "unknown", checking: false })
          return
        }
        const res = data as { ok: boolean; remaining?: number; capacity?: number; vehicles_free?: number; reason?: string } | null
        setAvailability({
          ok: !!res?.ok,
          remaining: res?.remaining ?? 0,
          capacity: res?.capacity ?? DAILY_CAPACITY,
          vehiclesFree: res?.vehicles_free,
          reason: res?.reason,
          checking: false,
        })
      })
    return () => {
      cancelled = true
    }
  }, [f.date, f.direction, f.passengerCount, currentDepartureTime])

  useEffect(() => {
    if (!f.roundTrip || !f.returnDate) {
      setReturnAvailability({ ok: true, remaining: DAILY_CAPACITY, capacity: DAILY_CAPACITY, checking: false })
      return
    }
    const reverseDir: Direction =
      f.direction === "cotonou_to_lome" ? "lome_to_cotonou" : "cotonou_to_lome"
    let cancelled = false
    setReturnAvailability((p) => ({ ...p, checking: true }))
    supabase
      .rpc("check_trip_availability", {
        p_direction: reverseDir,
        p_trip_date: format(f.returnDate, "yyyy-MM-dd"),
        p_passenger_count: f.passengerCount,
        p_formula: "covoiturage",
        p_departure_time: reverseDepartureTime,
      })
      .then(({ data, error }) => {
        if (cancelled) return
        if (error) {
          toast.error(t("reserve.avail.unknown"))
          setReturnAvailability({ ok: false, remaining: 0, capacity: DAILY_CAPACITY, reason: "unknown", checking: false })
          return
        }
        const res = data as { ok: boolean; remaining?: number; capacity?: number; vehicles_free?: number; reason?: string } | null
        setReturnAvailability({
          ok: !!res?.ok,
          remaining: res?.remaining ?? 0,
          capacity: res?.capacity ?? DAILY_CAPACITY,
          vehiclesFree: res?.vehicles_free,
          reason: res?.reason,
          checking: false,
        })
      })
    return () => {
      cancelled = true
    }
  }, [f.roundTrip, f.returnDate, f.direction, f.passengerCount, reverseDepartureTime])

  // Auto-clear returnDate if it becomes invalid (J+1 rule or date change)
  useEffect(() => {
    if (!f.roundTrip || !f.returnDate || !f.date) return
    const minReturn = getMinReturnDate(f.date, currentDepartureTime, reverseDepartureTime)
    if (f.returnDate < minReturn) {
      setF((p) => ({ ...p, returnDate: undefined }))
    }
  }, [f.date, f.direction, f.roundTrip, f.returnDate])

  // Reset locationId and departure time when direction changes
  useEffect(() => {
    setF((p) => ({ ...p, locationId: "" }))
  }, [f.direction])

  // Clear coupon when pricing inputs change (amount becomes stale)
  useEffect(() => {
    setF((p) => {
      if (!p.couponId) return p
      return { ...p, couponCode: "", couponDiscount: 0, couponId: "" }
    })
  }, [f.passengerCount, f.roundTrip, f.urgent])


  const remaining = availability.remaining
  const currentLocations = locations.filter((l) => l.direction === f.direction)

  const legAmount = useMemo(() => {
    let base = COVOITURAGE_PRICE * f.passengerCount
    if (f.urgent) base += 5000 * f.passengerCount
    return base
  }, [f.passengerCount, f.urgent])

  const totalBeforeDiscount = f.roundTrip ? legAmount * 2 : legAmount
  const amount = Math.max(0, totalBeforeDiscount - (f.couponDiscount || 0))

  const canNext = useMemo(() => {
    switch (step) {
      case 0: {
        if (!f.date || !f.direction || !f.locationId) return false
        if (!availability.ok) return false
        if (f.roundTrip) {
          if (!f.returnDate) return false
          const minReturn = getMinReturnDate(f.date, currentDepartureTime, reverseDepartureTime)
          if (f.returnDate < minReturn) return false
          if (!returnAvailability.ok) return false
        }
        return true
      }
      case 1:
        return f.firstName.trim() && f.lastName.trim() && f.whatsapp.trim().length >= 6
      case 2:
        return true
      case 3:
        return true
      case 4:
        return f.termsAccepted
      default:
        return true
    }
  }, [step, f, availability.ok, returnAvailability.ok])

  function update<K extends keyof FormState>(k: K, v: FormState[K]) {
    setF((p) => ({ ...p, [k]: v }))
  }

  async function uploadOptional(bucket: string, file: File | null, prefix: string) {
    if (!file) return ""
    const ext = file.name.split(".").pop() || "bin"
    const path = `${prefix}/${Date.now()}.${ext}`
    const { error } = await supabase.storage
      .from(bucket)
      .upload(path, file, { contentType: file.type })
    if (error) return ""
    return path
  }

  async function handleSubmit() {
    if (!f.date) return
    setSubmitting(true)
    try {
      const outDepTime = currentDepartureTime
      const { data: availData, error: availErr } = await supabase.rpc("check_trip_availability", {
        p_direction: f.direction,
        p_trip_date: format(f.date, "yyyy-MM-dd"),
        p_passenger_count: f.passengerCount,
        p_formula: "covoiturage",
        p_departure_time: outDepTime,
      })
      if (availErr) throw availErr
      const availRes = availData as { ok: boolean; reason?: string } | null
      if (!availRes?.ok) {
        toast.error(t(`reserve.avail.${availRes?.reason || "unknown"}`))
        setSubmitting(false)
        return
      }

      const reverseDir: Direction =
        f.direction === "cotonou_to_lome" ? "lome_to_cotonou" : "cotonou_to_lome"

      if (f.roundTrip && f.returnDate) {
        const { data: ret, error: retErr } = await supabase.rpc("check_trip_availability", {
          p_direction: reverseDir,
          p_trip_date: format(f.returnDate, "yyyy-MM-dd"),
          p_passenger_count: f.passengerCount,
          p_formula: "covoiturage",
          p_departure_time: reverseDepartureTime,
        })
        if (retErr) throw retErr
        const retRes = ret as { ok: boolean; reason?: string } | null
        if (!retRes?.ok) {
          toast.error(t(`reserve.avail.${retRes?.reason || "unknown"}`))
          setSubmitting(false)
          return
        }
      }

      const refPrefix = (f.whatsapp || "anon").replace(/[^a-zA-Z0-9]/g, "")
      const idUrl = await uploadOptional("id-documents", f.idDocument, refPrefix)
      const ycUrl = await uploadOptional("yellow-cards", f.yellowCardFile, refPrefix)

      const outboundAmount = f.roundTrip
        ? Math.max(0, legAmount - Math.min(f.couponDiscount || 0, legAmount))
        : amount
      const returnAmount = f.roundTrip
        ? Math.max(0, legAmount - Math.max(0, (f.couponDiscount || 0) - legAmount))
        : 0

      // Booking rows are not publicly readable, so the client generates its own
      // id and reference instead of reading the created row back.
      const newId = crypto.randomUUID()
      const newRef = `TVIP-${crypto.randomUUID().replace(/-/g, "").slice(0, 8).toUpperCase()}`

      const payload = {
        id: newId,
        reference: newRef,
        formula: "covoiturage" as const,
        direction: f.direction,
        trip_date: format(f.date, "yyyy-MM-dd"),
        departure_time: outDepTime + ":00",
        departure_time_override: null,
        luggage_weight_kg: f.luggageWeightKg,
        group_size: f.passengerCount > 1 ? f.passengerCount : null,
        ticket_valid_from: zonedWallTimeToISO(f.date, "00:00:00", f.direction),
        ticket_valid_until: zonedWallTimeToISO(f.date, "23:59:59", f.direction),
        location_id: f.locationId || null,
        passenger_count: f.passengerCount,
        first_name: f.firstName.trim(),
        last_name: f.lastName.trim(),
        nationality: f.nationality.trim(),
        whatsapp: f.whatsapp.trim(),
        email: f.email.trim(),
        needs_visa: f.needsVisa,
        has_yellow_card: f.hasYellowCard,
        emergency_contact: f.emergencyContact.trim(),
        notes: f.notes.trim(),
        urgent: f.urgent,
        baggage_count: f.baggageCount,
        baggage_details: f.baggageDetails.trim(),
        parcel_only: false,
        crepe_type: f.crepeType,
        drink_type: f.drinkType,
        vehicle_preference_id: null,
        acquisition_channel: f.acquisitionChannel,
        terms_accepted: f.termsAccepted,
        coupon_code: f.couponCode,
        discount_amount: f.couponDiscount,
        id_document_url: idUrl,
        yellow_card_url: ycUrl,
        amount: outboundAmount,
        status: "pending_payment" as const,
      }

      const returnPayload = f.roundTrip && f.returnDate
        ? {
            ...payload,
            id: crypto.randomUUID(),
            reference: `TVIP-${crypto.randomUUID().replace(/-/g, "").slice(0, 8).toUpperCase()}`,
            direction: reverseDir,
            trip_date: format(f.returnDate, "yyyy-MM-dd"),
            departure_time: reverseDepartureTime + ":00",
            ticket_valid_from: zonedWallTimeToISO(f.returnDate, "00:00:00", reverseDir),
            ticket_valid_until: zonedWallTimeToISO(f.returnDate, "23:59:59", reverseDir),
            location_id: null,
            coupon_code: "",
            discount_amount: 0,
            id_document_url: "",
            yellow_card_url: "",
            amount: returnAmount,
            linked_booking_id: newId,
          }
        : null

      // Both legs go in one statement so a full return leg rolls back the outbound seat too.
      const rows = returnPayload
        ? [{ ...payload, linked_booking_id: null }, returnPayload]
        : [payload]
      const { error } = await supabase.from("bookings").insert(rows)

      if (error) {
        const reason = bookingErrorReason(error)
        if (reason) {
          toast.error(t(reason === "trip_full" && returnPayload ? "booking.err.returnFull" : `booking.err.${reason}`))
          return
        }
        throw error
      }
      const data = { id: newId, reference: newRef }

      if (f.groupPassengers.length > 0 && f.passengerCount > 1) {
        const extra = f.groupPassengers
          .slice(0, f.passengerCount - 1)
          .filter((p) => p.first_name.trim() || p.last_name.trim())
          .map((p) => ({
            booking_id: data.id,
            first_name: p.first_name.trim(),
            last_name: p.last_name.trim(),
            whatsapp: p.whatsapp.trim(),
          }))
        if (extra.length > 0) {
          const { error: gpErr } = await supabase.from("booking_passengers").insert(extra)
          if (gpErr) console.error("group passengers insert failed", gpErr)
        }
      }

      toast.success(t("reserve.toastSuccess"))
      navigate(`/confirmation/${data.reference}`)
    } catch (e) {
      const msg = e instanceof Error ? e.message : t("reserve.toastUnknownError")
      toast.error(`${t("reserve.toastErrorPrefix")}: ${msg}`)
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <div className="mx-auto w-full max-w-4xl px-4 py-8 sm:px-6 sm:py-12">
      <div className="mb-8">
        <div className="mb-2 flex items-center justify-between text-sm">
          <span className="font-medium text-muted-foreground">
            {t("reserve.step")} {step + 1} / {STEPS.length}
          </span>
          <span className="font-semibold">{STEPS[step]}</span>
        </div>
        <Progress value={((step + 1) / STEPS.length) * 100} />
      </div>

      {step === 0 && (
        <StepTrip
          f={f}
          update={update}
          locations={currentLocations}
          remaining={remaining}
          availability={availability}
          returnAvailability={returnAvailability}
          isDayDisabled={isDayDisabled}
          currentDepartureTime={currentDepartureTime}
          reverseDepartureTime={reverseDepartureTime}
          currentTimes={currentTimes}
          reverseTimes={reverseTimes}
          t={t}
          lang={lang}
        />
      )}
      {step === 1 && <StepTraveler f={f} update={update} t={t} />}
      {step === 2 && <StepOptions f={f} update={update} t={t} luggageConfig={luggageConfig} />}
      {step === 3 && <StepCollation f={f} update={update} t={t} />}
      {step === 4 && <StepRecap f={f} update={update} amount={amount} currentDepartureTime={currentDepartureTime} reverseDepartureTime={reverseDepartureTime} t={t} lang={lang} />}

      {step === STEPS.length - 1 && (
        <Alert className="mt-6">
          <Clock className="size-4" />
          <AlertDescription>{t("reserve.holdNotice")}</AlertDescription>
        </Alert>
      )}

      <div className="mt-8 flex flex-col-reverse gap-3 sm:flex-row sm:justify-between">
        <Button
          variant="outline"
          onClick={() => setStep((s) => Math.max(0, s - 1))}
          disabled={step === 0}
        >
          <ArrowLeft className="mr-2 size-4" /> {t("reserve.back")}
        </Button>
        {step < STEPS.length - 1 ? (
          <Button onClick={() => setStep((s) => s + 1)} disabled={!canNext}>
            {t("reserve.continue")} <ArrowRight className="ml-2 size-4" />
          </Button>
        ) : (
          <Button onClick={handleSubmit} disabled={!canNext || submitting} size="lg">
            {submitting ? (
              <Loader2 className="mr-2 size-4 animate-spin" />
            ) : (
              <ShieldCheck className="mr-2 size-4" />
            )}
            {t("reserve.payAndConfirm")}
          </Button>
        )}
      </div>
    </div>
  )
}

function StepTrip({
  f,
  update,
  locations,
  remaining,
  availability,
  returnAvailability,
  isDayDisabled,
  currentDepartureTime,
  reverseDepartureTime,
  currentTimes,
  reverseTimes,
  t,
  lang,
}: {
  f: FormState
  update: <K extends keyof FormState>(k: K, v: FormState[K]) => void
  locations: Location[]
  remaining: number
  availability: { ok: boolean; remaining: number; capacity: number; vehiclesFree?: number; reason?: string; checking: boolean }
  returnAvailability: { ok: boolean; remaining: number; capacity: number; vehiclesFree?: number; reason?: string; checking: boolean }
  isDayDisabled: (d: Date, direction?: Direction, formula?: string) => boolean
  currentDepartureTime: string
  reverseDepartureTime: string
  currentTimes: DepartureTimeRow[]
  reverseTimes: DepartureTimeRow[]
  t: TFn
  lang: Lang
}) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>{t("reserve.tripTitle")}</CardTitle>
        <CardDescription>{t("reserve.tripDesc")}</CardDescription>
      </CardHeader>
      <CardContent className="grid gap-6">
        <FormField loose>
          <Label>{t("reserve.tripDirection")}</Label>
          <RadioGroup
            value={f.direction}
            onValueChange={(v) => update("direction", v as Direction)}
            className="grid gap-3 sm:grid-cols-2"
          >
            {(["cotonou_to_lome", "lome_to_cotonou"] as Direction[]).map((d) => (
              <Label
                key={d}
                className={cn(
                  "flex cursor-pointer items-center gap-3 rounded-lg border p-4",
                  f.direction === d ? "border-primary bg-primary/5" : "border-border"
                )}
              >
                <RadioGroupItem value={d} />
                <div>
                  <div className="font-semibold">
                    {t(d === "cotonou_to_lome" ? "dir.cotoLome" : "dir.lomeCoto")}
                  </div>
                  <div className="text-xs text-muted-foreground">
                    {t("reserve.tripDeparture")}
                  </div>
                </div>
              </Label>
            ))}
          </RadioGroup>
        </FormField>

        <div className="grid gap-4 sm:grid-cols-2">
          <FormField>
            <Label htmlFor="trip-date">{t("reserve.tripDate")}</Label>
            <Popover>
              <PopoverTrigger asChild>
                <Button id="trip-date" variant="outline" className="w-full justify-start">
                  <CalendarIcon className="mr-2 size-4" />
                  {f.date
                    ? format(f.date, "EEEE d MMMM yyyy", { locale: lang === "en" ? enGB : fr })
                    : t("reserve.pickDateBtn")}
                </Button>
              </PopoverTrigger>
              <PopoverContent className="w-auto p-0" align="start">
                <Calendar
                  mode="single"
                  selected={f.date}
                  onSelect={(d) => update("date", d)}
                  disabled={(d) => isPastDateTimeForDirection(d, currentDepartureTime, f.direction) || isDayDisabled(d, f.direction, "covoiturage")}
                  initialFocus
                />
              </PopoverContent>
            </Popover>
          </FormField>
          <FormField>
            <Label htmlFor="trip-passengers">{t("reserve.tripPassengers")}</Label>
            <Select
              value={String(f.passengerCount)}
              onValueChange={(v) => update("passengerCount", Number(v))}
            >
              <SelectTrigger id="trip-passengers">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {[1, 2, 3].map((n) => (
                  <SelectItem key={n} value={String(n)}>
                    {n} {n > 1 ? t("reserve.personPlural") : t("reserve.personSingular")}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </FormField>
        </div>

        <div className="flex flex-col gap-2 rounded-lg border bg-muted/40 p-3 text-sm">
          <div className="flex items-center justify-between">
            <span className="flex items-center gap-2">
              <Users className="size-4 text-primary" />
              {t("reserve.remainingSeats")}
            </span>
            {availability.checking ? (
              <Loader2 className="size-4 animate-spin text-muted-foreground" />
            ) : (
              <Badge
                variant={
                  !availability.ok ? "destructive" : remaining <= 1 ? "secondary" : "default"
                }
              >
                {Math.max(0, remaining)} / {availability.capacity}
              </Badge>
            )}
          </div>
          {!availability.checking && availability.vehiclesFree !== undefined && (
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>{t("reserve.avail.vehiclesFree")}</span>
              <span className="font-medium text-foreground">{availability.vehiclesFree}</span>
            </div>
          )}
          <div className="text-xs text-muted-foreground">
            {t("reserve.timezoneLabel")}: {tzLabel(f.direction)}
          </div>
          {!availability.ok && availability.reason && (
            <div className="text-xs text-destructive">
              {t(`reserve.avail.${availability.reason}`)}
            </div>
          )}
        </div>

        <FormField loose>
          <Label>{t("reserve.embarkationPoint")}</Label>
          <div className="grid gap-3">
            {locations.map((l) => (
              <RouteMapPoint
                key={l.id}
                name={l.name}
                city={l.city}
                mapsUrl={l.maps_url}
                active={f.locationId === l.id}
                onClick={() => update("locationId", l.id)}
              />
            ))}
          </div>
        </FormField>

        <div className="flex items-center justify-between rounded-lg border p-4">
          <div>
            <div className="font-semibold">{t("reserve.urgentTitle")}</div>
            <div className="text-xs text-muted-foreground">
              {t("reserve.urgentDesc")}
            </div>
          </div>
          <Switch checked={f.urgent} onCheckedChange={(v) => update("urgent", v)} />
        </div>

        {currentTimes.length > 1 ? (
          <FormField>
            <Label>{t("reserve.fixedDeparture")}</Label>
            <Select
              value={f.departureTime}
              onValueChange={(v) => update("departureTime", v)}
            >
              <SelectTrigger>
                <SelectValue placeholder={t("reserve.fixedDeparture")} />
              </SelectTrigger>
              <SelectContent>
                {currentTimes.map((dt) => (
                  <SelectItem key={dt.id} value={dt.departure_time}>
                    {dt.departure_time.slice(0, 5)} {dt.label ? `- ${dt.label}` : ""}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </FormField>
        ) : (
          <div className="flex items-center justify-between rounded-lg border bg-muted/40 p-4 text-sm">
            <div>
              <div className="font-semibold">{t("reserve.fixedDeparture")}</div>
              <div className="text-xs text-muted-foreground">
                {t("reserve.fixedDepartureHint")}
              </div>
            </div>
            <Badge variant="secondary" className="font-mono">
              {currentDepartureTime}
            </Badge>
          </div>
        )}

        <div className="flex items-center justify-between rounded-lg border p-4">
          <div>
            <div className="font-semibold">{t("reserve.roundTripTitle")}</div>
            <div className="text-xs text-muted-foreground">
              {t("reserve.roundTripDesc")}
            </div>
          </div>
          <Switch checked={f.roundTrip} onCheckedChange={(v) => update("roundTrip", v)} />
        </div>

        {f.roundTrip && (<>
          <FormField>
            <Label htmlFor="return-date">{t("reserve.returnDate")}</Label>
            {f.date && getMinReturnDate(f.date, currentDepartureTime, reverseDepartureTime) > f.date && (
              <FormHint>{t("reserve.returnMinDateHint")}</FormHint>
            )}
            <Popover>
              <PopoverTrigger asChild>
                <Button id="return-date" variant="outline" className="w-full justify-start">
                  <CalendarIcon className="mr-2 size-4" />
                  {f.returnDate
                    ? format(f.returnDate, "EEEE d MMMM yyyy", {
                        locale: lang === "en" ? enGB : fr,
                      })
                    : t("reserve.pickDateBtn")}
                </Button>
              </PopoverTrigger>
              <PopoverContent className="w-auto p-0" align="start">
                <Calendar
                  mode="single"
                  selected={f.returnDate}
                  onSelect={(d) => update("returnDate", d)}
                  disabled={(d) => {
                    if (!f.date) return true
                    const minReturn = getMinReturnDate(f.date, currentDepartureTime, reverseDepartureTime)
                    if (d < minReturn) return true
                    if (isDayDisabled(d, f.direction === "cotonou_to_lome" ? "lome_to_cotonou" : "cotonou_to_lome", "covoiturage")) return true
                    return false
                  }}
                  initialFocus
                />
              </PopoverContent>
            </Popover>
            {f.returnDate && !returnAvailability.ok && returnAvailability.reason && (
              <FormHint>
                <span className="text-destructive">
                  {t(`reserve.avail.${returnAvailability.reason}`)}
                </span>
              </FormHint>
            )}
            {returnAvailability.checking && (
              <FormHint>
                <Loader2 className="mr-1 inline size-3 animate-spin" />
                {t("reserve.checkingAvailability")}
              </FormHint>
            )}
          </FormField>
          {f.returnDate && !returnAvailability.checking && (
            <div className="flex items-center justify-between rounded-lg border bg-muted/40 p-3 text-sm">
              <span className="flex items-center gap-2">
                <Users className="size-4 text-primary" />
                {t("conf.returnAvailSeats")}
              </span>
              <Badge
                variant={
                  !returnAvailability.ok ? "destructive" : returnAvailability.remaining <= 1 ? "secondary" : "default"
                }
              >
                {Math.max(0, returnAvailability.remaining)} / {returnAvailability.capacity}
              </Badge>
            </div>
          )}
          {reverseTimes.length > 1 ? (
            <FormField>
              <Label>{t("reserve.returnDepartureTime")}</Label>
              <Select
                value={f.returnDepartureTime}
                onValueChange={(v) => update("returnDepartureTime", v)}
              >
                <SelectTrigger>
                  <SelectValue placeholder={t("reserve.returnDepartureTime")} />
                </SelectTrigger>
                <SelectContent>
                  {reverseTimes.map((dt) => (
                    <SelectItem key={dt.id} value={dt.departure_time}>
                      {dt.departure_time.slice(0, 5)} {dt.label ? `- ${dt.label}` : ""}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
              <FormHint>{t("reserve.returnDepartureTimeHint")}</FormHint>
            </FormField>
          ) : reverseTimes.length === 1 ? (
            <div className="flex items-center justify-between rounded-lg border bg-muted/40 p-4 text-sm">
              <div>
                <div className="font-semibold">{t("reserve.returnDepartureTime")}</div>
              </div>
              <Badge variant="secondary" className="font-mono">
                {reverseTimes[0].departure_time.slice(0, 5)}
              </Badge>
            </div>
          ) : null}
        </>)}
      </CardContent>
    </Card>
  )
}

function StepTraveler({
  f,
  update,
  t,
}: {
  f: FormState
  update: <K extends keyof FormState>(k: K, v: FormState[K]) => void
  t: TFn
}) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>{t("reserve.travelerTitle")}</CardTitle>
        <CardDescription>
          {t("reserve.travelerDesc")}
        </CardDescription>
      </CardHeader>
      <CardContent className="grid gap-5">
        <div className="grid gap-5 sm:grid-cols-2">
          <FormField>
            <Label htmlFor="trav-firstname">{t("reserve.firstNameLabel")}</Label>
            <Input
              id="trav-firstname"
              value={f.firstName}
              onChange={(e) => update("firstName", e.target.value)}
            />
          </FormField>
          <FormField>
            <Label htmlFor="trav-lastname">{t("reserve.lastNameLabel")}</Label>
            <Input
              id="trav-lastname"
              value={f.lastName}
              onChange={(e) => update("lastName", e.target.value)}
            />
          </FormField>
        </div>
        <div className="grid gap-5 sm:grid-cols-2">
          <FormField>
            <Label htmlFor="trav-nationality">{t("reserve.nationality")}</Label>
            <Input
              id="trav-nationality"
              value={f.nationality}
              onChange={(e) => update("nationality", e.target.value)}
            />
          </FormField>
          <FormField>
            <Label htmlFor="trav-whatsapp">{t("reserve.whatsappLabel")}</Label>
            <Input
              id="trav-whatsapp"
              placeholder={t("reserve.whatsappPlaceholder")}
              value={f.whatsapp}
              onChange={(e) => update("whatsapp", e.target.value)}
            />
          </FormField>
        </div>
        <FormField>
          <Label htmlFor="trav-email">{t("reserve.emailLabel")}</Label>
          <Input
            id="trav-email"
            type="email"
            value={f.email}
            onChange={(e) => update("email", e.target.value)}
          />
        </FormField>
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="flex items-center justify-between rounded-lg border p-3">
            <div>
              <div className="font-medium">{t("reserve.needsVisa")}</div>
              <div className="text-xs text-muted-foreground">{t("reserve.needsVisaDesc")}</div>
            </div>
            <Switch checked={f.needsVisa} onCheckedChange={(v) => update("needsVisa", v)} />
          </div>
          <div className="flex items-center justify-between rounded-lg border p-3">
            <div>
              <div className="font-medium">{t("reserve.yellowCard")}</div>
              <div className="text-xs text-muted-foreground">{t("reserve.yellowCardRequired")}</div>
            </div>
            <Switch
              checked={f.hasYellowCard}
              onCheckedChange={(v) => update("hasYellowCard", v)}
            />
          </div>
        </div>
        <FormField>
          <Label htmlFor="trav-emergency">{t("reserve.emergencyContact")}</Label>
          <Input
            id="trav-emergency"
            value={f.emergencyContact}
            onChange={(e) => update("emergencyContact", e.target.value)}
          />
        </FormField>
        <FormField>
          <Label htmlFor="trav-notes">{t("reserve.notesLabel")}</Label>
          <Textarea
            id="trav-notes"
            value={f.notes}
            onChange={(e) => update("notes", e.target.value)}
          />
        </FormField>
        <div className="grid gap-5 sm:grid-cols-2">
          <FormField>
            <Label htmlFor="trav-id">{t("reserve.idDocumentLabel")}</Label>
            <Input
              id="trav-id"
              type="file"
              accept="image/*,application/pdf"
              onChange={(e) => update("idDocument", e.target.files?.[0] ?? null)}
            />
            <FormHint>{t("reserve.idDocumentNote")}</FormHint>
          </FormField>
          {f.hasYellowCard && (
            <FormField>
              <Label htmlFor="trav-yc">{t("reserve.yellowCardLabel")}</Label>
              <Input
                id="trav-yc"
                type="file"
                accept="image/*,application/pdf"
                onChange={(e) => update("yellowCardFile", e.target.files?.[0] ?? null)}
              />
            </FormField>
          )}
        </div>
      </CardContent>
    </Card>
  )
}

function CouponInput({
  f,
  update,
  baseAmount,
  t,
  lang,
}: {
  f: FormState
  update: <K extends keyof FormState>(k: K, v: FormState[K]) => void
  baseAmount: number
  t: TFn
  lang: Lang
}) {
  const [code, setCode] = useState(f.couponCode)
  const [checking, setChecking] = useState(false)

  async function apply() {
    if (!code.trim()) return
    setChecking(true)
    const { data } = await supabase
      .from("coupons")
      .select("id, code, type, value, status, expires_at, max_uses, uses, min_amount, client_whatsapp")
      .eq("code", code.trim().toUpperCase())
      .maybeSingle()
    setChecking(false)
    if (!data) {
      toast.error(t("reserve.couponInvalid"))
      return
    }
    if (data.status !== "active") {
      toast.error(t("reserve.couponInactive"))
      return
    }
    if (data.expires_at && new Date(data.expires_at as string) < new Date()) {
      toast.error(t("reserve.couponExpired"))
      return
    }
    if ((data.max_uses ?? 1) <= (data.uses ?? 0)) {
      toast.error(t("reserve.couponUsed"))
      return
    }
    if (data.client_whatsapp && data.client_whatsapp !== f.whatsapp.trim()) {
      toast.error(t("reserve.couponOtherUser"))
      return
    }
    if ((data.min_amount ?? 0) > baseAmount) {
      toast.error(t("reserve.couponMinAmount"))
      return
    }
    let discount = 0
    if (data.type === "percentage") discount = Math.round(baseAmount * (data.value as number) / 100)
    else if (data.type === "fixed") discount = data.value as number
    else if (data.type === "free_trip") discount = baseAmount
    update("couponCode", data.code as string)
    update("couponDiscount", discount)
    update("couponId", data.id as string)
    toast.success(t("reserve.couponApplied"))
  }

  function clear() {
    update("couponCode", "")
    update("couponDiscount", 0)
    update("couponId", "")
    setCode("")
  }

  return (
    <FormField>
      <Label htmlFor="coupon-code">{t("reserve.couponPromoLabel")}</Label>
      <div className="flex gap-2">
        <Input
          id="coupon-code"
          placeholder={t("reserve.couponPlaceholder")}
          value={code}
          onChange={(e) => setCode(e.target.value.toUpperCase())}
          disabled={!!f.couponId}
        />
        {f.couponId ? (
          <Button type="button" variant="outline" onClick={clear}>
            {t("reserve.couponRemove")}
          </Button>
        ) : (
          <Button type="button" variant="outline" onClick={apply} disabled={checking}>
            {checking && <Loader2 className="mr-2 size-4 animate-spin" />}
            {t("reserve.couponApply")}
          </Button>
        )}
      </div>
      {f.couponDiscount > 0 && (
        <p className="text-xs text-primary">
          {t("reserve.couponDiscountLabel", {
            amount: f.couponDiscount.toLocaleString(lang === "en" ? "en-GB" : "fr-FR"),
          })}
        </p>
      )}
    </FormField>
  )
}

function StepOptions({
  f,
  update,
  t,
  luggageConfig,
}: {
  f: FormState
  update: <K extends keyof FormState>(k: K, v: FormState[K]) => void
  t: TFn
  luggageConfig: { included_kg: number; excess_fee_per_kg: number }
}) {
  return (
    <div className="grid gap-6">
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <Luggage className="size-5 text-primary" /> {t("reserve.luggageTitle")}
          </CardTitle>
        </CardHeader>
        <CardContent className="grid gap-5">
          <div className="grid gap-5 sm:grid-cols-2">
            <FormField>
              <Label htmlFor="bag-count">{t("reserve.luggageCount")}</Label>
              <Input
                id="bag-count"
                type="number"
                min={0}
                value={f.baggageCount}
                onChange={(e) => update("baggageCount", Number(e.target.value) || 0)}
              />
            </FormField>
            <FormField>
              <Label htmlFor="bag-weight">{t("reserve.luggageWeight")}</Label>
              <Input
                id="bag-weight"
                type="number"
                min={0}
                max={50}
                value={f.luggageWeightKg}
                onChange={(e) => update("luggageWeightKg", Math.min(50, Number(e.target.value) || 0))}
              />
              <FormHint>{t("reserve.luggageWeightHint")}</FormHint>
              {f.luggageWeightKg > luggageConfig.included_kg && (
                <p className="mt-1 text-xs font-medium text-amber-600 dark:text-amber-400">
                  {t("reserve.luggageExcess", {
                    excess: f.luggageWeightKg - luggageConfig.included_kg,
                    fee: luggageConfig.excess_fee_per_kg,
                  })}
                  {" "}
                  {t("reserve.luggageExcessTotal", {
                    total: (f.luggageWeightKg - luggageConfig.included_kg) * luggageConfig.excess_fee_per_kg,
                  })}
                </p>
              )}
            </FormField>
          </div>

          <FormField>
            <Label htmlFor="bag-details">{t("reserve.luggageDetails")}</Label>
            <Textarea
              id="bag-details"
              value={f.baggageDetails}
              onChange={(e) => update("baggageDetails", e.target.value)}
            />
          </FormField>
        </CardContent>
      </Card>

      {f.passengerCount > 1 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Users className="size-5 text-primary" /> {t("reserve.groupTitle")}
            </CardTitle>
            <CardDescription>{t("reserve.groupDesc")}</CardDescription>
          </CardHeader>
          <CardContent className="grid gap-4">
            {Array.from({ length: Math.max(0, f.passengerCount - 1) }).map((_, i) => {
              const p = f.groupPassengers[i] ?? { first_name: "", last_name: "", whatsapp: "" }
              const updateP = (field: keyof typeof p, value: string) => {
                const next = [...f.groupPassengers]
                next[i] = { ...p, [field]: value }
                update("groupPassengers", next)
              }
              return (
                <div key={i} className="grid gap-3 rounded-lg border p-4 sm:grid-cols-3">
                  <FormField>
                    <Label>{t("reserve.firstNameLabel")}</Label>
                    <Input
                      value={p.first_name}
                      onChange={(e) => updateP("first_name", e.target.value)}
                    />
                  </FormField>
                  <FormField>
                    <Label>{t("reserve.lastNameLabel")}</Label>
                    <Input
                      value={p.last_name}
                      onChange={(e) => updateP("last_name", e.target.value)}
                    />
                  </FormField>
                  <FormField>
                    <Label>{t("reserve.whatsappLabel")}</Label>
                    <Input
                      value={p.whatsapp}
                      onChange={(e) => updateP("whatsapp", e.target.value)}
                    />
                  </FormField>
                </div>
              )
            })}
          </CardContent>
        </Card>
      )}

    </div>
  )
}

function StepCollation({
  f,
  update,
  t,
}: {
  f: FormState
  update: <K extends keyof FormState>(k: K, v: FormState[K]) => void
  t: TFn
}) {
  const isMorning = f.direction === "cotonou_to_lome"
  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2">
          <UtensilsCrossed className="size-5 text-primary" /> {t("reserve.snackTitle")}
        </CardTitle>
        <CardDescription>
          {isMorning
            ? t("reserve.snackMorningDesc")
            : t("reserve.snackAfternoonDesc")}
        </CardDescription>
      </CardHeader>
      <CardContent className="grid gap-6">
        {isMorning && (
          <FormField loose>
            <Label>{t("reserve.snackCrepe")}</Label>
            <RadioGroup
              value={f.crepeType}
              onValueChange={(v) => update("crepeType", v as FormState["crepeType"])}
              className="grid gap-3 sm:grid-cols-2"
            >
              {[
                { v: "sucree", label: t("reserve.snackSweet") },
                { v: "salee", label: t("reserve.snackSavoury") },
              ].map((o) => (
                <Label
                  key={o.v}
                  className={cn(
                    "flex cursor-pointer items-center gap-3 rounded-lg border p-4",
                    f.crepeType === o.v ? "border-primary bg-primary/5" : "border-border"
                  )}
                >
                  <RadioGroupItem value={o.v} /> {o.label}
                </Label>
              ))}
            </RadioGroup>
          </FormField>
        )}
        <FormField loose>
          <Label>{t("reserve.snackDrink")}</Label>
          <RadioGroup
            value={f.drinkType}
            onValueChange={(v) => update("drinkType", v as FormState["drinkType"])}
            className="grid gap-3 sm:grid-cols-2"
          >
            {[
              { v: "cafe", label: t("reserve.snackCoffee"), icon: <Coffee className="size-4" /> },
              { v: "the", label: t("reserve.snackTea"), icon: <Coffee className="size-4" /> },
            ].map((o) => (
              <Label
                key={o.v}
                className={cn(
                  "flex cursor-pointer items-center gap-3 rounded-lg border p-4",
                  f.drinkType === o.v ? "border-primary bg-primary/5" : "border-border"
                )}
              >
                <RadioGroupItem value={o.v} />
                {o.icon} {o.label}
              </Label>
            ))}
          </RadioGroup>
        </FormField>

        <FormField>
          <Label htmlFor="acquisition">{t("reserve.acquisitionLabel")}</Label>
          <Select
            value={f.acquisitionChannel}
            onValueChange={(v) => update("acquisitionChannel", v)}
          >
            <SelectTrigger id="acquisition">
              <SelectValue placeholder={t("reserve.acquisitionPick")} />
            </SelectTrigger>
            <SelectContent>
              {[
                { v: "WhatsApp", l: t("reserve.acquisitionWhatsApp") },
                { v: "TikTok", l: t("reserve.acquisitionTikTok") },
                { v: "Recommandation", l: t("reserve.acquisitionRecommendation") },
                { v: "Facebook", l: t("reserve.acquisitionFacebook") },
                { v: "Instagram", l: t("reserve.acquisitionInstagram") },
                { v: "Google", l: t("reserve.acquisitionGoogle") },
                { v: "Ancien client", l: t("reserve.acquisitionOldClient") },
                { v: "Autre", l: t("reserve.acquisitionOther") },
              ].map((o) => (
                <SelectItem key={o.v} value={o.v}>
                  {o.l}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </FormField>
      </CardContent>
    </Card>
  )
}

function StepRecap({
  f,
  update,
  amount,
  currentDepartureTime,
  reverseDepartureTime,
  t,
  lang,
}: {
  f: FormState
  update: <K extends keyof FormState>(k: K, v: FormState[K]) => void
  amount: number
  currentDepartureTime: string
  reverseDepartureTime: string
  t: TFn
  lang: Lang
}) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>{t("reserve.recapTitle")}</CardTitle>
        <CardDescription>{t("reserve.recapDesc")}</CardDescription>
      </CardHeader>
      <CardContent className="grid gap-4">
        <div className="grid gap-3 rounded-lg border p-4 text-sm">
          <Row
            label={t("common.formula")}
            value={t("conf.carpool")}
          />
          <Row
            label={t("common.trip")}
            value={t(f.direction === "cotonou_to_lome" ? "dir.cotoLome" : "dir.lomeCoto")}
          />
          <Row
            label={t("common.date")}
            value={f.date ? format(f.date, "EEEE d MMMM yyyy", { locale: lang === "en" ? enGB : fr }) : "-"}
          />
          <Row
            label={t("common.time")}
            value={currentDepartureTime.slice(0, 5)}
          />
          {f.roundTrip && f.returnDate && (
            <>
              <Separator />
              <Row
                label={t("reserve.returnTrip")}
                value={t(f.direction === "cotonou_to_lome" ? "dir.lomeCoto" : "dir.cotoLome")}
              />
              <Row
                label={t("reserve.returnDate")}
                value={format(f.returnDate, "EEEE d MMMM yyyy", { locale: lang === "en" ? enGB : fr })}
              />
              <Row
                label={t("common.time")}
                value={reverseDepartureTime.slice(0, 5)}
              />
            </>
          )}
          <Row label={t("reserve.recapTravelers")} value={`${f.passengerCount}`} />
          <Row label={t("common.traveller")} value={`${f.firstName} ${f.lastName}`} />
          <Row label={t("common.whatsapp")} value={f.whatsapp} />
        </div>

        {f.roundTrip && (
          <div className="grid gap-2 rounded-lg border bg-muted/40 p-4 text-sm">
            <Row label={t("reserve.outboundLeg")} value={`${(COVOITURAGE_PRICE * f.passengerCount + (f.urgent ? 5000 * f.passengerCount : 0)).toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} ${t("reserve.currency")}`} />
            <Row label={t("reserve.returnLeg")} value={`${(COVOITURAGE_PRICE * f.passengerCount + (f.urgent ? 5000 * f.passengerCount : 0)).toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} ${t("reserve.currency")}`} />
          </div>
        )}

        <CouponInput
          f={f}
          update={update}
          baseAmount={
            f.roundTrip
              ? (COVOITURAGE_PRICE * f.passengerCount + (f.urgent ? 5000 * f.passengerCount : 0)) * 2
              : COVOITURAGE_PRICE * f.passengerCount + (f.urgent ? 5000 * f.passengerCount : 0)
          }
          t={t}
          lang={lang}
        />

        <div className="flex items-center justify-between rounded-lg border-2 border-primary/40 bg-primary/5 p-4">
          <span className="text-sm font-medium">{t("reserve.totalToPay")}</span>
          <span className="font-display text-3xl font-bold text-primary">
            {amount.toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} {t("reserve.currency")}
          </span>
        </div>

        <label className="flex cursor-pointer items-start gap-3 rounded-lg border p-4">
          <Checkbox
            checked={f.termsAccepted}
            onCheckedChange={(v) => update("termsAccepted", !!v)}
          />
          <span className="text-sm text-muted-foreground">
            {t("reserve.termsAccept")}
          </span>
        </label>

        <div className="flex items-start gap-2 rounded-lg bg-muted/40 p-3 text-xs text-muted-foreground">
          <ShieldCheck className="mt-0.5 size-4 shrink-0 text-primary" />
          {t("reserve.kkiapayNote")}
        </div>

        <div className="rounded-lg border bg-card p-3 text-xs text-muted-foreground">
          <MapPin className="mr-1 inline size-3 text-primary" /> {t("reserve.mapsNote")}
        </div>
      </CardContent>
    </Card>
  )
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex items-center justify-between gap-4">
      <span className="text-muted-foreground">{label}</span>
      <span className="font-medium text-foreground">{value}</span>
    </div>
  )
}
