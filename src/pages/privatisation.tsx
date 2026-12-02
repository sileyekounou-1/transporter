import { useEffect, useMemo, useState } from "react"
import { useNavigate } from "react-router-dom"
import { toast } from "sonner"
import { format, addDays } from "date-fns"
import { fr, enGB } from "date-fns/locale"
import {
  ArrowLeft,
  ArrowRight,
  Calendar as CalendarIcon,
  Car,
  CircleCheckBig,
  Clock,
  Crown,
  Loader as Loader2,
  MapPin,
  Navigation,
  ShieldCheck,
  TriangleAlert,
  Users,
} from "lucide-react"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Textarea } from "@/components/ui/textarea"
import { Label } from "@/components/ui/label"
import { FormField, FormHint } from "@/components/ui/form-field"
import { Switch } from "@/components/ui/switch"
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group"
import { Progress } from "@/components/ui/progress"
import { Badge } from "@/components/ui/badge"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Calendar } from "@/components/ui/calendar"
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { cn } from "@/lib/utils"
import { useI18n } from "@/lib/i18n"
import { bookingErrorReason } from "@/lib/booking-errors"
import {
  DIRECTION_LABEL,
  getDefaultTime,
  logAudit,
  supabase,
  type Direction,
} from "@/lib/supabase"

type PickupCity = "cotonou" | "lome"
type PickupMode = "gps" | "manual"

type VehicleOption = { id: string; label: string; price: number }

type FormState = {
  direction: Direction
  date: Date | undefined
  roundTrip: boolean
  returnDate: Date | undefined
  vehicleId: string
  pickupCity: PickupCity | ""
  pickupMode: PickupMode
  pickupAddress: string
  pickupLat: number | null
  pickupLng: number | null
  passengerCount: number
  firstName: string
  lastName: string
  whatsapp: string
  email: string
  notes: string
}

const STEP_KEYS = ["priv.step.trip", "priv.step.vehicle", "priv.step.pickup", "priv.step.traveler", "priv.step.recap"]

// Rough coastal Benin/Togo discriminator: Lomé sits near lng 1.22, Cotonou near lng 2.42.
function detectCity(lat: number, lng: number): PickupCity | null {
  if (lat < 4 || lat > 9 || lng < -1 || lng > 4) return null
  return lng >= 1.7 ? "cotonou" : "lome"
}

export default function PrivatisationPage() {
  const { t, lang } = useI18n()
  const navigate = useNavigate()
  const locale = lang === "en" ? enGB : fr

  const [step, setStep] = useState(0)
  const [submitting, setSubmitting] = useState(false)
  const [vehicles, setVehicles] = useState<VehicleOption[]>([])
  const [vehiclesFree, setVehiclesFree] = useState(0)
  const [loadingVehicles, setLoadingVehicles] = useState(false)
  const [gpsLoading, setGpsLoading] = useState(false)
  const [disabledDays, setDisabledDays] = useState<{ day: string; direction: string | null; formula: string | null; reason: string }[]>([])
  const [zoneInactive, setZoneInactive] = useState(false)

  const [f, setF] = useState<FormState>({
    direction: "cotonou_to_lome",
    date: undefined,
    roundTrip: false,
    returnDate: undefined,
    vehicleId: "",
    pickupCity: "",
    pickupMode: "gps",
    pickupAddress: "",
    pickupLat: null,
    pickupLng: null,
    passengerCount: 1,
    firstName: "",
    lastName: "",
    whatsapp: "",
    email: "",
    notes: "",
  })

  function update<K extends keyof FormState>(key: K, value: FormState[K]) {
    setF((prev) => ({ ...prev, [key]: value }))
  }

  useEffect(() => {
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
  }, [])

  useEffect(() => {
    const originCity = f.direction === "cotonou_to_lome" ? "cotonou" : "lome"
    const destCity = f.direction === "cotonou_to_lome" ? "lome" : "cotonou"
    supabase
      .from("travel_zones")
      .select("is_active")
      .eq("origin_city", originCity)
      .eq("destination_city", destCity)
      .maybeSingle()
      .then(({ data }) => {
        setZoneInactive(data ? !data.is_active : false)
      })
  }, [f.direction])

  function isDayDisabled(d: Date, direction?: Direction): boolean {
    const key = format(d, "yyyy-MM-dd")
    return disabledDays.some((c) => {
      if (c.day !== key) return false
      if (c.direction && c.direction !== (direction ?? f.direction)) return false
      if (c.formula && c.formula !== "privatisation") return false
      return true
    })
  }

  // Load available vehicles whenever direction/date changes
  useEffect(() => {
    if (!f.date) {
      setVehicles([])
      setVehiclesFree(0)
      return
    }
    let cancelled = false
    setLoadingVehicles(true)
    supabase
      .rpc("privatisation_availability", {
        p_direction: f.direction,
        p_trip_date: format(f.date, "yyyy-MM-dd"),
      })
      .then(({ data, error }) => {
        if (cancelled) return
        setLoadingVehicles(false)
        if (error) {
          toast.error(t("priv.toastFail"))
          setVehicles([])
          setVehiclesFree(0)
          return
        }
        const res = data as
          | { ok: boolean; vehicles_free?: number; vehicles?: VehicleOption[]; reason?: string }
          | null
        if (!res?.ok) {
          setVehicles([])
          setVehiclesFree(0)
          return
        }
        const list = res.vehicles ?? []
        setVehicles(list)
        setVehiclesFree(res.vehicles_free ?? 0)
        // Drop selection if no longer offered
        if (f.vehicleId && !list.some((v) => v.id === f.vehicleId)) {
          update("vehicleId", "")
        }
      })
    return () => {
      cancelled = true
    }
  }, [f.direction, f.date])

  const selectedVehicle = useMemo(
    () => vehicles.find((v) => v.id === f.vehicleId) || null,
    [vehicles, f.vehicleId]
  )

  const legAmount = selectedVehicle?.price ?? 0
  const amount = f.roundTrip ? legAmount * 2 : legAmount

  const cityCheck = useMemo(() => {
    if (f.pickupMode !== "gps" || f.pickupLat === null || f.pickupLng === null || !f.pickupCity) {
      return null
    }
    const detected = detectCity(f.pickupLat, f.pickupLng)
    if (!detected) return null
    return { detected, match: detected === f.pickupCity }
  }, [f.pickupMode, f.pickupLat, f.pickupLng, f.pickupCity])

  const canNext = useMemo(() => {
    if (zoneInactive) return false
    if (step === 0) return !!f.date && (!f.roundTrip || !!f.returnDate)
    if (step === 1) return !!f.vehicleId && vehiclesFree > 0
    if (step === 2) {
      if (!f.pickupCity) return false
      if (f.pickupMode === "gps") {
        if (f.pickupLat === null || f.pickupLng === null) return false
        if (cityCheck && !cityCheck.match) return false
        return true
      }
      return f.pickupAddress.trim().length > 3
    }
    if (step === 3) {
      return (
        f.firstName.trim().length > 0 &&
        f.lastName.trim().length > 0 &&
        f.whatsapp.trim().length >= 6
      )
    }
    return true
  }, [step, f, vehiclesFree, cityCheck])

  function requestGps() {
    if (!("geolocation" in navigator)) {
      toast.error(t("priv.gpsError"))
      return
    }
    setGpsLoading(true)
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        setGpsLoading(false)
        setF((prev) => ({
          ...prev,
          pickupLat: pos.coords.latitude,
          pickupLng: pos.coords.longitude,
        }))
        toast.success(t("priv.gpsCaptured"))
      },
      () => {
        setGpsLoading(false)
        toast.error(t("priv.gpsError"))
      },
      { enableHighAccuracy: true, timeout: 10000 }
    )
  }

  async function handleSubmit() {
    if (!f.date || !selectedVehicle) return
    setSubmitting(true)
    try {
      const reverseDir: Direction =
        f.direction === "cotonou_to_lome" ? "lome_to_cotonou" : "cotonou_to_lome"

      // Re-check the slot server-side (strict capacity gate)
      const { data: slotData, error: slotErr } = await supabase.rpc("check_privatisation_slot", {
        p_direction: f.direction,
        p_trip_date: format(f.date, "yyyy-MM-dd"),
        p_vehicle_id: f.vehicleId,
      })
      if (slotErr) throw slotErr
      const slotRes = slotData as { ok: boolean; reason?: string } | null
      if (!slotRes?.ok) {
        toast.error(t(`reserve.avail.${slotRes?.reason || "unknown"}`))
        setSubmitting(false)
        return
      }

      if (f.roundTrip && f.returnDate) {
        const { data: retData, error: retErr } = await supabase.rpc("check_privatisation_slot", {
          p_direction: reverseDir,
          p_trip_date: format(f.returnDate, "yyyy-MM-dd"),
          p_vehicle_id: f.vehicleId,
        })
        if (retErr) throw retErr
        const retRes = retData as { ok: boolean; reason?: string } | null
        if (!retRes?.ok) {
          toast.error(t(`reserve.avail.${retRes?.reason || "unknown"}`))
          setSubmitting(false)
          return
        }
      }

      const mapsUrl =
        f.pickupLat !== null && f.pickupLng !== null
          ? `https://www.google.com/maps?q=${f.pickupLat},${f.pickupLng}`
          : ""

      // Booking rows are not publicly readable, so the client generates its own
      // id and reference instead of reading the created row back.
      const newId = crypto.randomUUID()
      const newRef = `TVIP-${crypto.randomUUID().replace(/-/g, "").slice(0, 8).toUpperCase()}`

      const payload = {
        id: newId,
        reference: newRef,
        formula: "privatisation" as const,
        direction: f.direction,
        trip_date: format(f.date, "yyyy-MM-dd"),
        departure_time: getDefaultTime(f.direction, f.date ? new Date(f.date) : undefined) + ":00",
        passenger_count: f.passengerCount,
        vehicle_preference_id: f.vehicleId,
        pickup_city: f.pickupCity || null,
        pickup_mode: f.pickupMode,
        pickup_address: f.pickupAddress.trim(),
        pickup_lat: f.pickupLat,
        pickup_lng: f.pickupLng,
        pickup_maps_url: mapsUrl,
        first_name: f.firstName.trim(),
        last_name: f.lastName.trim(),
        whatsapp: f.whatsapp.trim(),
        email: f.email.trim(),
        notes: f.notes.trim(),
        amount: legAmount,
        status: "pending_payment" as const,
      }

      const returnPayload = f.roundTrip && f.returnDate
        ? {
            ...payload,
            id: crypto.randomUUID(),
            reference: `TVIP-${crypto.randomUUID().replace(/-/g, "").slice(0, 8).toUpperCase()}`,
            direction: reverseDir,
            trip_date: format(f.returnDate, "yyyy-MM-dd"),
            departure_time: getDefaultTime(reverseDir, new Date(f.returnDate)) + ":00",
            linked_booking_id: newId,
          }
        : null

      // Both legs go in one statement so an unavailable return leg rolls back the outbound too.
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

      logAudit({
        action: "privatisation.created",
        resource: "booking",
        resource_id: data.id,
        metadata: { vehicle: f.vehicleId, amount },
      })

      toast.success(t("priv.toastSuccess"))
      navigate(`/confirmation/${data.reference}`)
    } catch (e) {
      const msg = e instanceof Error ? e.message : t("reserve.toastUnknownError")
      toast.error(`${t("reserve.toastErrorPrefix")}: ${msg}`)
    } finally {
      setSubmitting(false)
    }
  }

  const minDate = new Date()
  minDate.setHours(0, 0, 0, 0)

  return (
    <div className="mx-auto w-full max-w-4xl px-4 py-8 sm:px-6 sm:py-12">
      <div className="mb-6 flex items-center gap-3">
        <span className="flex size-11 items-center justify-center rounded-xl bg-primary/10 text-[color:var(--gold)]">
          <Crown className="size-6" />
        </span>
        <div>
          <h1 className="text-2xl font-bold tracking-tight">{t("priv.title")}</h1>
          <p className="text-sm text-muted-foreground">{t("priv.subtitle")}</p>
        </div>
      </div>

      {zoneInactive && (
        <Card className="border-destructive/30 bg-destructive/5 mb-6">
          <CardContent className="py-4">
            <p className="text-sm text-destructive font-medium">
              Cette liaison est actuellement fermée. Les réservations ne sont pas disponibles pour le moment.
            </p>
          </CardContent>
        </Card>
      )}

      <div className="mb-8">
        <div className="mb-2 flex items-center justify-between text-sm">
          <span className="font-medium text-muted-foreground">
            {t("reserve.step")} {step + 1} / {STEP_KEYS.length}
          </span>
          <span className="font-semibold">{t(STEP_KEYS[step])}</span>
        </div>
        <Progress value={((step + 1) / STEP_KEYS.length) * 100} />
      </div>

      {step === 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <MapPin className="size-5 text-primary" /> {t("priv.step.trip")}
            </CardTitle>
            <CardDescription>{t("priv.tripHint")}</CardDescription>
          </CardHeader>
          <CardContent className="grid gap-6">
            <FormField>
              <Label>{t("priv.direction")}</Label>
              <Select value={f.direction} onValueChange={(v) => update("direction", v as Direction)}>
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="cotonou_to_lome">{DIRECTION_LABEL.cotonou_to_lome}</SelectItem>
                  <SelectItem value="lome_to_cotonou">{DIRECTION_LABEL.lome_to_cotonou}</SelectItem>
                </SelectContent>
              </Select>
              <FormHint>
                {t("common.time")} {getDefaultTime(f.direction, f.date ? new Date(f.date) : undefined)}
              </FormHint>
            </FormField>

            <FormField>
              <Label>{t("priv.date")}</Label>
              <DatePicker
                value={f.date}
                onChange={(d) => update("date", d)}
                minDate={minDate}
                locale={locale}
                placeholder={t("priv.pickDate")}
                isDayDisabled={(d) => isDayDisabled(d, f.direction)}
              />
            </FormField>

            <div className="flex items-center justify-between rounded-lg border p-4">
              <div>
                <div className="font-medium">{t("priv.roundTrip")}</div>
                <p className="text-xs text-muted-foreground">{t("priv.roundTripHint")}</p>
              </div>
              <Switch checked={f.roundTrip} onCheckedChange={(v) => update("roundTrip", v)} />
            </div>

            {f.roundTrip && (
              <FormField>
                <Label>{t("priv.returnDate")}</Label>
                <DatePicker
                  value={f.returnDate}
                  onChange={(d) => update("returnDate", d)}
                  minDate={f.date ? addDays(f.date, 0) : minDate}
                  locale={locale}
                  placeholder={t("priv.pickDate")}
                  isDayDisabled={(d) => isDayDisabled(d, f.direction === "cotonou_to_lome" ? "lome_to_cotonou" : "cotonou_to_lome")}
                />
              </FormField>
            )}
          </CardContent>
        </Card>
      )}

      {step === 1 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Car className="size-5 text-primary" /> {t("priv.chooseVehicle")}
            </CardTitle>
            <CardDescription>{t("priv.vehicleHint")}</CardDescription>
          </CardHeader>
          <CardContent className="grid gap-4">
            {loadingVehicles ? (
              <div className="flex items-center justify-center py-10">
                <Loader2 className="size-6 animate-spin text-primary" />
              </div>
            ) : vehicles.length === 0 || vehiclesFree === 0 ? (
              <Alert>
                <TriangleAlert className="size-4" />
                <AlertTitle>{t("priv.noVehiclesTitle")}</AlertTitle>
                <AlertDescription>{t("priv.noVehicles")}</AlertDescription>
              </Alert>
            ) : (
              <>
                <Badge variant="secondary" className="w-fit">
                  {t("priv.vehiclesFree").replace("{n}", String(vehiclesFree))}
                </Badge>
                <div className="grid gap-3">
                  {vehicles.map((v) => {
                    const active = v.id === f.vehicleId
                    return (
                      <button
                        key={v.id}
                        type="button"
                        onClick={() => update("vehicleId", v.id)}
                        className={cn(
                          "flex items-center justify-between rounded-xl border p-4 text-left transition-colors",
                          active
                            ? "border-primary bg-primary/5 ring-1 ring-primary/30"
                            : "hover:border-primary/40"
                        )}
                      >
                        <span className="flex items-center gap-3">
                          <span className="flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary">
                            <Car className="size-5" />
                          </span>
                          <span>
                            <span className="block font-semibold">{v.label}</span>
                            <span className="block text-xs text-muted-foreground">
                              {t("priv.wholeVehicle")}
                            </span>
                          </span>
                        </span>
                        <span className="text-right">
                          <span className="block text-lg font-extrabold">
                            {v.price.toLocaleString(lang === "en" ? "en-GB" : "fr-FR")}
                          </span>
                          <span className="block text-xs text-muted-foreground">
                            {t("priv.currency")} {t("priv.perVehicle")}
                          </span>
                        </span>
                      </button>
                    )
                  })}
                </div>
              </>
            )}
          </CardContent>
        </Card>
      )}

      {step === 2 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <MapPin className="size-5 text-primary" /> {t("priv.step.pickup")}
            </CardTitle>
            <CardDescription>{t("priv.cityHint")}</CardDescription>
          </CardHeader>
          <CardContent className="grid gap-6">
            <FormField>
              <Label>{t("priv.city")}</Label>
              <RadioGroup
                value={f.pickupCity}
                onValueChange={(v) => update("pickupCity", v as PickupCity)}
                className="grid gap-3 sm:grid-cols-2"
              >
                <label
                  className={cn(
                    "flex cursor-pointer items-center gap-3 rounded-lg border p-4",
                    f.pickupCity === "cotonou" && "border-primary bg-primary/5"
                  )}
                >
                  <RadioGroupItem value="cotonou" id="city-cotonou" />
                  <span className="font-medium">{t("priv.city.cotonou")}</span>
                </label>
                <label
                  className={cn(
                    "flex cursor-pointer items-center gap-3 rounded-lg border p-4",
                    f.pickupCity === "lome" && "border-primary bg-primary/5"
                  )}
                >
                  <RadioGroupItem value="lome" id="city-lome" />
                  <span className="font-medium">{t("priv.city.lome")}</span>
                </label>
              </RadioGroup>
            </FormField>

            <FormField>
              <Label>{t("priv.pickupMode")}</Label>
              <div className="flex flex-wrap gap-2">
                <Button
                  type="button"
                  variant={f.pickupMode === "gps" ? "default" : "outline"}
                  onClick={() => update("pickupMode", "gps")}
                >
                  <Navigation className="mr-2 size-4" /> {t("priv.useGps")}
                </Button>
                <Button
                  type="button"
                  variant={f.pickupMode === "manual" ? "default" : "outline"}
                  onClick={() => update("pickupMode", "manual")}
                >
                  <MapPin className="mr-2 size-4" /> {t("priv.enterManually")}
                </Button>
              </div>
            </FormField>

            {f.pickupMode === "gps" && (
              <FormField>
                <Button type="button" variant="secondary" onClick={requestGps} disabled={gpsLoading}>
                  {gpsLoading ? (
                    <Loader2 className="mr-2 size-4 animate-spin" />
                  ) : (
                    <Navigation className="mr-2 size-4" />
                  )}
                  {gpsLoading
                    ? t("priv.gpsLoading")
                    : f.pickupLat !== null
                      ? t("priv.gpsRecapture")
                      : t("priv.gpsCapture")}
                </Button>
                {f.pickupLat !== null && f.pickupLng !== null && (
                  <FormHint>
                    {t("priv.gpsCaptured")} — {f.pickupLat.toFixed(5)}, {f.pickupLng.toFixed(5)}
                  </FormHint>
                )}
                <div className="mt-2">
                  <Label className="text-xs text-muted-foreground">{t("priv.addressComplement")}</Label>
                  <Textarea
                    value={f.pickupAddress}
                    onChange={(e) => update("pickupAddress", e.target.value)}
                    placeholder={t("priv.addressPlaceholder")}
                    rows={2}
                  />
                </div>
              </FormField>
            )}

            {f.pickupMode === "manual" && (
              <FormField>
                <Label>{t("priv.address")}</Label>
                <Textarea
                  value={f.pickupAddress}
                  onChange={(e) => update("pickupAddress", e.target.value)}
                  placeholder={t("priv.addressPlaceholder")}
                  rows={3}
                />
              </FormField>
            )}

            {cityCheck && !cityCheck.match && (
              <Alert variant="destructive">
                <TriangleAlert className="size-4" />
                <AlertTitle>{t("priv.cityMismatchTitle")}</AlertTitle>
                <AlertDescription>
                  {t("priv.cityMismatch")
                    .replace("{detected}", t(`priv.city.${cityCheck.detected}`))
                    .replace("{declared}", t(`priv.city.${f.pickupCity || "cotonou"}`))}
                </AlertDescription>
              </Alert>
            )}
            {cityCheck && cityCheck.match && (
              <Alert>
                <CircleCheckBig className="size-4" />
                <AlertDescription>
                  {t("priv.cityOk").replace("{city}", t(`priv.city.${f.pickupCity || "cotonou"}`))}
                </AlertDescription>
              </Alert>
            )}
          </CardContent>
        </Card>
      )}

      {step === 3 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Users className="size-5 text-primary" /> {t("priv.step.traveler")}
            </CardTitle>
          </CardHeader>
          <CardContent className="grid gap-5">
            <div className="grid gap-5 sm:grid-cols-2">
              <FormField>
                <Label htmlFor="p-first">{t("priv.firstName")}</Label>
                <Input
                  id="p-first"
                  value={f.firstName}
                  onChange={(e) => update("firstName", e.target.value)}
                />
              </FormField>
              <FormField>
                <Label htmlFor="p-last">{t("priv.lastName")}</Label>
                <Input
                  id="p-last"
                  value={f.lastName}
                  onChange={(e) => update("lastName", e.target.value)}
                />
              </FormField>
            </div>
            <div className="grid gap-5 sm:grid-cols-2">
              <FormField>
                <Label htmlFor="p-wa">{t("priv.whatsapp")}</Label>
                <Input
                  id="p-wa"
                  value={f.whatsapp}
                  onChange={(e) => update("whatsapp", e.target.value)}
                  placeholder="+229 …"
                />
              </FormField>
              <FormField>
                <Label htmlFor="p-email">{t("priv.email")}</Label>
                <Input
                  id="p-email"
                  type="email"
                  value={f.email}
                  onChange={(e) => update("email", e.target.value)}
                />
              </FormField>
            </div>
            <FormField>
              <Label htmlFor="p-pax">{t("priv.passengers")}</Label>
              <Select
                value={String(f.passengerCount)}
                onValueChange={(v) => update("passengerCount", Number(v))}
              >
                <SelectTrigger id="p-pax" className="w-32">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {[1, 2, 3].map((n) => (
                    <SelectItem key={n} value={String(n)}>
                      {n}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </FormField>
            <FormField>
              <Label htmlFor="p-notes">{t("priv.notes")}</Label>
              <Textarea
                id="p-notes"
                value={f.notes}
                onChange={(e) => update("notes", e.target.value)}
                rows={3}
              />
            </FormField>
          </CardContent>
        </Card>
      )}

      {step === 4 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <ShieldCheck className="size-5 text-primary" /> {t("priv.recapTitle")}
            </CardTitle>
          </CardHeader>
          <CardContent className="grid gap-3 text-sm">
            <Row label={t("priv.direction")} value={DIRECTION_LABEL[f.direction]} />
            <Row
              label={t("priv.date")}
              value={f.date ? format(f.date, "PPP", { locale }) : "—"}
            />
            {f.roundTrip && f.returnDate && (
              <Row label={t("priv.returnDate")} value={format(f.returnDate, "PPP", { locale })} />
            )}
            <Row label={t("priv.recapVehicle")} value={selectedVehicle?.label || "—"} />
            <Row
              label={t("priv.recapPickup")}
              value={`${f.pickupCity ? t(`priv.city.${f.pickupCity}`) : "—"}${
                f.pickupAddress ? " — " + f.pickupAddress : ""
              }`}
            />
            <Row label={t("priv.passengers")} value={String(f.passengerCount)} />
            <div className="mt-3 flex items-center justify-between border-t pt-4 text-base">
              <span className="font-semibold">{t("priv.recapTotal")}</span>
              <span className="text-xl font-extrabold">
                {amount.toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} {t("priv.currency")}
              </span>
            </div>
            {f.roundTrip && (
              <FormHint>
                {legAmount.toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} {t("priv.currency")} ×
                2 ({t("priv.roundTrip")})
              </FormHint>
            )}
          </CardContent>
        </Card>
      )}

      {step === STEP_KEYS.length - 1 && (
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
          <ArrowLeft className="mr-2 size-4" /> {t("priv.back")}
        </Button>
        {step < STEP_KEYS.length - 1 ? (
          <Button onClick={() => setStep((s) => s + 1)} disabled={!canNext}>
            {t("priv.continue")} <ArrowRight className="ml-2 size-4" />
          </Button>
        ) : (
          <Button onClick={handleSubmit} disabled={!canNext || submitting} size="lg">
            {submitting ? (
              <Loader2 className="mr-2 size-4 animate-spin" />
            ) : (
              <ShieldCheck className="mr-2 size-4" />
            )}
            {t("priv.confirm")}
          </Button>
        )}
      </div>
    </div>
  )
}

function DatePicker({
  value,
  onChange,
  minDate,
  locale,
  placeholder,
  isDayDisabled,
}: {
  value: Date | undefined
  onChange: (d: Date | undefined) => void
  minDate: Date
  locale: typeof fr
  placeholder: string
  isDayDisabled?: (d: Date) => boolean
}) {
  const [open, setOpen] = useState(false)
  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <Button variant="outline" className={cn("justify-start font-normal", !value && "text-muted-foreground")}>
          <CalendarIcon className="mr-2 size-4" />
          {value ? format(value, "PPP", { locale }) : placeholder}
        </Button>
      </PopoverTrigger>
      <PopoverContent className="w-auto p-0" align="start">
        <Calendar
          mode="single"
          selected={value}
          onSelect={(d) => {
            onChange(d)
            setOpen(false)
          }}
          disabled={(date) => date < minDate || (isDayDisabled ? isDayDisabled(date) : false)}
          locale={locale}
        />
      </PopoverContent>
    </Popover>
  )
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex items-center justify-between gap-4">
      <span className="text-muted-foreground">{label}</span>
      <span className="text-right font-medium">{value}</span>
    </div>
  )
}
