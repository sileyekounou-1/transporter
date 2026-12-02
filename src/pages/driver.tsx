import { useEffect, useState } from "react"
import { useParams, useNavigate, Link } from "react-router-dom"
import { toast } from "sonner"
import { format, startOfWeek, endOfWeek, addWeeks, isWithinInterval, parseISO } from "date-fns"
import { fr as frLocale, enUS, type Locale } from "date-fns/locale"
import {
  Loader as Loader2,
  Star,
  Users,
  MapPin,
  ShieldAlert,
  Package,
  Phone,
  LogOut,
  Play,
  Square,
  CircleCheck as CheckCircle,
  TriangleAlert,
  ChevronLeft,
  ChevronRight,
  Calendar as CalendarIcon,
} from "lucide-react"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Badge } from "@/components/ui/badge"
import { Separator } from "@/components/ui/separator"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import { Textarea } from "@/components/ui/textarea"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Switch } from "@/components/ui/switch"
import { LangToggle } from "@/components/lang-toggle"
import { ModeToggle } from "@/components/mode-toggle"
import { supabase, DIRECTION_LABEL } from "@/lib/supabase"
import { useI18n } from "@/lib/i18n"
import {
  QrScanDialog,
  GpsBroadcast,
  EarningsPanel,
  ManifestPdfButton,
  SignatureDialog,
  VehicleConfirmDialog,
  NotificationsBell,
} from "@/components/driver-features"

type Driver = {
  driver_id: string
  first_name: string
  last_name: string
  whatsapp: string
  rating_avg: number
  rating_count: number
  available: boolean
}

type Trip = {
  trip_id: string
  trip_date: string
  direction: keyof typeof DIRECTION_LABEL
  departure_time: string
  status: string
  capacity: number
  service_type: string
  passenger_count: number
  confirmed_count: number
  vehicle_plate: string
  vehicle_planned_id: string | null
  vehicle_planned_label: string | null
  vehicle_actual_id: string | null
  vehicle_actual_label: string | null
  preferred_vehicle_id: string | null
  preferred_vehicle_label: string | null
  is_locked: boolean
}

type ManifestRow = {
  booking_reference: string
  first_name: string
  last_name: string
  whatsapp: string
  formula: string
  passenger_count: number
  location_name: string
  baggage_count: number
  urgent: boolean
  notes: string
  status: string
  is_paid: boolean
}

function TokenEntryScreen() {
  const { t } = useI18n()
  const navigate = useNavigate()
  const [input, setInput] = useState("")
  const [checking, setChecking] = useState(false)

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault()
    const cleaned = input.trim()
    if (!cleaned) return
    setChecking(true)
    const { data } = await supabase.rpc("get_driver_by_token", { p_token: cleaned })
    if (!data || (data as unknown[]).length === 0) {
      toast.error(t("driver.portal.tokenInvalid"))
      setChecking(false)
      return
    }
    navigate(`/chauffeur/${cleaned}`, { replace: true })
  }

  return (
    <div className="flex min-h-svh flex-col items-center justify-center bg-background px-6">
      <div className="w-full max-w-sm space-y-6">
        <div className="text-center space-y-2">
          <div className="mx-auto flex size-14 items-center justify-center rounded-2xl bg-primary/10">
            <ShieldAlert className="size-7 text-primary" />
          </div>
          <h1 className="text-2xl font-bold tracking-tight">{t("driver.portal.title")}</h1>
          <p className="text-sm text-muted-foreground">{t("driver.portal.tokenPrompt")}</p>
        </div>
        <form onSubmit={handleSubmit} className="space-y-4">
          <input
            type="text"
            value={input}
            onChange={(e) => setInput(e.target.value)}
            placeholder={t("driver.portal.tokenPlaceholder")}
            className="flex h-10 w-full rounded-md border border-input bg-background px-3 py-2 text-sm ring-offset-background placeholder:text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
            autoFocus
            required
          />
          <Button className="w-full" type="submit" disabled={checking || !input.trim()}>
            {checking ? <Loader2 className="mr-2 size-4 animate-spin" /> : null}
            {t("driver.portal.tokenSubmit")}
          </Button>
        </form>
        <div className="text-center">
          <Link to="/" className="text-sm text-muted-foreground hover:underline">
            {t("common.backHome")}
          </Link>
        </div>
      </div>
    </div>
  )
}

export default function DriverPortalPage() {
  const { token } = useParams()
  const { lang, t } = useI18n()
  const [driver, setDriver] = useState<Driver | null>(null)
  const [trips, setTrips] = useState<Trip[]>([])
  const [manifestByTrip, setManifestByTrip] = useState<Record<string, ManifestRow[]>>({})
  const [loading, setLoading] = useState(true)
  const [invalid, setInvalid] = useState(false)
  const locale = lang === "en" ? enUS : frLocale

  useEffect(() => {
    async function load() {
      if (!token) return
      const { data: drv } = await supabase.rpc("get_driver_by_token", { p_token: token })
      if (!drv || drv.length === 0) {
        setInvalid(true)
        setLoading(false)
        return
      }
      setDriver(drv[0] as Driver)
      const { data: tr } = await supabase.rpc("get_driver_trips", { p_token: token })
      setTrips((tr as Trip[]) || [])
      setLoading(false)
    }
    load()
  }, [token])

  async function loadManifest(tripId: string, force = false) {
    if (!force && manifestByTrip[tripId]) return
    const { data } = await supabase.rpc("get_driver_manifest", { p_token: token, p_trip_id: tripId })
    setManifestByTrip((prev) => ({ ...prev, [tripId]: (data as ManifestRow[]) || [] }))
  }

  async function refreshTrips() {
    if (!token) return
    const { data: tr } = await supabase.rpc("get_driver_trips", { p_token: token })
    setTrips((tr as Trip[]) || [])
  }

  async function handleTripAction(tripId: string, action: "start" | "end") {
    const { data, error } = await supabase.rpc("driver_trip_transition", {
      p_token: token,
      p_trip_id: tripId,
      p_action: action,
    })
    const res = data as { ok: boolean; completed?: number; no_show?: number; revenue?: number; duration_minutes?: number } | null
    if (error || !res?.ok) {
      toast.error(t("driver.portal.actionErr"))
      return
    }
    if (action === "end" && res.completed !== undefined) {
      toast.success(
        `${t("driver.portal.tripEnded")} — ${res.completed} ${t("driver.portal.boarded")}, ${res.no_show} ${t("driver.portal.absent")}`,
        { duration: 6000 }
      )
    } else {
      toast.success(t("driver.portal.actionOk"))
    }
    await refreshTrips()
  }

  async function handleCheckIn(tripId: string, ref: string) {
    const { data, error } = await supabase.rpc("driver_check_in", {
      p_token: token,
      p_booking_ref: ref,
    })
    const res = data as { ok: boolean } | null
    if (error || !res?.ok) {
      toast.error(t("driver.portal.actionErr"))
      return
    }
    toast.success(t("driver.portal.actionOk"))
    await loadManifest(tripId, true)
  }

  async function handleIncident(
    tripId: string,
    kind: string,
    severity: string,
    description: string,
    attachment: File | null
  ) {
    let attachmentPath = ""
    if (attachment) {
      if (attachment.size > 10 * 1024 * 1024) {
        toast.error(t("driver.portal.incidentFileTooBig"))
        return false
      }
      const ext = attachment.name.split(".").pop() || "bin"
      const safeExt = ext.replace(/[^a-z0-9]/gi, "").toLowerCase() || "bin"
      const path = `${token}/${crypto.randomUUID()}.${safeExt}`
      const { error: upErr } = await supabase.storage
        .from("incident-attachments")
        .upload(path, attachment, { upsert: false, contentType: attachment.type })
      if (upErr) {
        toast.error(t("driver.portal.incidentErr"))
        return false
      }
      attachmentPath = path
    }
    const { data, error } = await supabase.rpc("driver_report_incident", {
      p_token: token,
      p_trip_id: tripId,
      p_kind: kind,
      p_severity: severity,
      p_description: description,
      p_attachment_url: attachmentPath,
    })
    const res = data as { ok: boolean } | null
    if (error || !res?.ok) {
      toast.error(t("driver.portal.incidentErr"))
      return false
    }
    toast.success(t("driver.portal.incidentOk"))
    return true
  }

  if (!token) return <TokenEntryScreen />

  if (loading) {
    return (
      <div className="flex min-h-svh items-center justify-center bg-background">
        <Loader2 className="size-6 animate-spin text-primary" />
      </div>
    )
  }

  if (invalid || !driver) {
    return (
      <div className="flex min-h-svh flex-col items-center justify-center bg-background px-6 text-center">
        <ShieldAlert className="size-12 text-destructive" />
        <h1 className="mt-4 text-2xl font-bold">{t("driver.portal.invalid")}</h1>
        <Link to="/" className="mt-6">
          <Button variant="outline">{t("common.back")}</Button>
        </Link>
      </div>
    )
  }

  const todayIso = new Date().toISOString().slice(0, 10)
  const todayTrips = trips.filter((x) => x.trip_date === todayIso)
  const upcomingAll = trips.filter((x) => x.trip_date > todayIso)

  return (
    <div className="min-h-svh bg-background">
      <header className="sticky top-0 z-40 border-b border-border/60 bg-background/80 backdrop-blur">
        <div className="mx-auto flex h-16 max-w-5xl items-center justify-between px-4 sm:px-6">
          <div className="flex items-center gap-3">
            <div className="flex size-10 items-center justify-center rounded-full bg-primary/10 text-primary">
              <Star className="size-5 fill-current" />
            </div>
            <div>
              <div className="text-sm font-semibold leading-tight">
                {driver.first_name} {driver.last_name}
              </div>
              <div className="text-xs text-muted-foreground">{t("driver.portal.title")}</div>
            </div>
          </div>
          <div className="flex items-center gap-2">
            <NotificationsBell token={token!} t={t} />
            <LangToggle />
            <ModeToggle />
            <Link to="/">
              <Button size="icon" variant="outline" aria-label="Exit">
                <LogOut className="size-4" />
              </Button>
            </Link>
          </div>
        </div>
      </header>

      <main className="mx-auto w-full max-w-5xl px-4 py-6 sm:px-6 sm:py-10">
        <Card className="mb-6">
          <CardContent className="flex flex-col gap-4 p-4 sm:flex-row sm:items-center sm:justify-between sm:p-6">
            <div>
              <p className="text-sm text-muted-foreground">{t("driver.portal.rating")}</p>
              <div className="mt-1 flex items-center gap-2">
                <Star className="size-6 fill-[color:var(--gold,theme(colors.amber.400))] text-[color:var(--gold,theme(colors.amber.400))]" />
                <span className="font-display text-3xl font-bold">
                  {Number(driver.rating_avg || 0).toFixed(1)}
                </span>
                <span className="text-sm text-muted-foreground">
                  / 5 — {driver.rating_count} {t("driver.portal.ratingCount")}
                </span>
              </div>
            </div>
            <div className="flex items-center gap-3">
              <div className="flex items-center gap-2">
                <Switch
                  checked={driver.available}
                  onCheckedChange={async (v) => {
                    const prev = driver.available
                    setDriver({ ...driver, available: v })
                    const { data, error } = await supabase.rpc("driver_set_available", {
                      p_token: token,
                      p_available: v,
                    })
                    const res = data as { ok: boolean } | null
                    if (error || !res?.ok) {
                      setDriver({ ...driver, available: prev })
                      toast.error(t("driver.portal.actionErr"))
                    } else {
                      toast.success(t("driver.portal.actionOk"))
                    }
                  }}
                  aria-label={t("driver.portal.available")}
                />
                <span className="text-xs text-muted-foreground">
                  {driver.available ? t("driver.portal.available") : t("driver.portal.unavailable")}
                </span>
              </div>
              {driver.whatsapp && (
                <a href={`https://wa.me/${driver.whatsapp.replace(/\D/g, "")}`} target="_blank" rel="noreferrer noopener">
                  <Button variant="outline" size="sm">
                    <Phone className="mr-2 size-4" /> WhatsApp
                  </Button>
                </a>
              )}
            </div>
          </CardContent>
        </Card>

        <div className="mb-6 grid gap-4 md:grid-cols-2">
          <GpsBroadcast token={token!} activeTripId={todayTrips.find((t) => t.status === "in_progress")?.trip_id ?? null} t={t} />
          <EarningsPanel token={token!} t={t} />
        </div>

        <Tabs defaultValue="today" className="w-full">
          <TabsList className="grid w-full grid-cols-2">
            <TabsTrigger value="today">
              {t("driver.portal.today")} ({todayTrips.length})
            </TabsTrigger>
            <TabsTrigger value="upcoming">
              {t("driver.portal.upcoming")} ({upcomingAll.length})
            </TabsTrigger>
          </TabsList>
          <TabsContent value="today" className="mt-4 space-y-4">
            {todayTrips.length === 0 && (
              <Card>
                <CardContent className="py-10 text-center text-sm text-muted-foreground">
                  {t("driver.portal.noTripsToday")}
                </CardContent>
              </Card>
            )}
            {todayTrips.map((tr) => (
              <TripCard
                key={tr.trip_id}
                trip={tr}
                manifest={manifestByTrip[tr.trip_id]}
                onOpen={() => loadManifest(tr.trip_id)}
                onTripAction={handleTripAction}
                onCheckIn={handleCheckIn}
                onIncident={handleIncident}
                locale={locale}
                t={t}
                token={token!}
                reloadManifest={() => loadManifest(tr.trip_id, true)}
              />
            ))}
          </TabsContent>
          <TabsContent value="upcoming" className="mt-4">
            <UpcomingTrips
              trips={upcomingAll}
              manifestByTrip={manifestByTrip}
              loadManifest={loadManifest}
              handleTripAction={handleTripAction}
              handleCheckIn={handleCheckIn}
              handleIncident={handleIncident}
              locale={locale}
              t={t}
              token={token!}
            />
          </TabsContent>
        </Tabs>
      </main>
    </div>
  )
}

function TripCard({
  trip,
  manifest,
  onOpen,
  onTripAction,
  onCheckIn,
  onIncident,
  locale,
  t,
  token,
  reloadManifest,
}: {
  trip: Trip
  manifest: ManifestRow[] | undefined
  onOpen: () => void
  onTripAction: (tripId: string, action: "start" | "end") => Promise<void>
  onCheckIn: (tripId: string, ref: string) => Promise<void>
  onIncident: (
    tripId: string,
    kind: string,
    severity: string,
    description: string,
    attachment: File | null
  ) => Promise<boolean>
  locale: Locale
  t: (k: string) => string
  token: string
  reloadManifest: () => Promise<void>
}) {
  const [open, setOpen] = useState(false)
  const [checked, setChecked] = useState<Record<string, boolean>>({})
  const canStart = trip.status === "scheduled" || trip.status === "planned"
  const canEnd = trip.status === "in_progress"

  const isPriv = trip.service_type === "privatisation"
  const dayLabel = format(parseISO(trip.trip_date), "EEEE d MMMM yyyy", { locale })
  const timeLabel = trip.departure_time?.slice(0, 5)

  return (
    <Card>
      <CardHeader>
        <div className="flex flex-wrap items-start justify-between gap-2">
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <Badge variant={isPriv ? "default" : "secondary"} className="text-[10px]">
                {isPriv ? "Privatisation VIP" : "Covoiturage VIP"}
              </Badge>
              {isPriv && trip.is_locked && (
                <Badge variant="destructive" className="text-[10px]">
                  Verrouillé
                </Badge>
              )}
              <Badge variant={trip.status === "done" ? "secondary" : "outline"} className="text-[10px]">
                {trip.status}
              </Badge>
            </div>
            <CardTitle className="mt-2 text-base capitalize leading-snug">
              {dayLabel}
            </CardTitle>
            <CardDescription className="mt-0.5 text-xs">
              <span className="font-mono tabular-nums">{timeLabel}</span>
              <span className="mx-1">·</span>
              {DIRECTION_LABEL[trip.direction]}
            </CardDescription>
          </div>
          <div className="text-right text-xs text-muted-foreground">
            <div className="flex items-center justify-end gap-1">
              <Users className="size-3.5" />
              <span className="font-semibold text-foreground">
                {trip.passenger_count}/{trip.capacity || 3}
              </span>
            </div>
            {trip.confirmed_count < trip.passenger_count && (
              <div>{trip.confirmed_count} payés</div>
            )}
          </div>
        </div>
      </CardHeader>
      <CardContent className="grid gap-3 text-sm">
        {isPriv && trip.preferred_vehicle_label && (
          <div className="flex items-center justify-between rounded-md border border-dashed px-3 py-2 text-xs">
            <span className="text-muted-foreground">Véhicule imposé par le client</span>
            <span className="font-medium">{trip.preferred_vehicle_label}</span>
          </div>
        )}
        {trip.vehicle_planned_label && (
          <div className="flex items-center justify-between">
            <span className="flex items-center gap-2 text-muted-foreground">
              <Package className="size-4" /> Véhicule prévu
            </span>
            <span className="font-mono text-xs">{trip.vehicle_planned_label}</span>
          </div>
        )}
        <div className="flex items-center justify-between">
          <span className="flex items-center gap-2 text-muted-foreground">
            <Package className="size-4" /> Véhicule réel
          </span>
          {trip.vehicle_actual_id ? (
            <span className="font-mono text-xs">{trip.vehicle_actual_label}</span>
          ) : (
            <Badge variant="outline" className="text-[10px]">
              Non confirmé
            </Badge>
          )}
        </div>
        <Separator />
        <div className="grid gap-2 sm:grid-cols-3">
          {canStart && (
            <Button size="sm" onClick={() => onTripAction(trip.trip_id, "start")}>
              <Play className="mr-1 size-4" /> {t("driver.portal.start")}
            </Button>
          )}
          {canEnd && (
            <Button size="sm" onClick={() => onTripAction(trip.trip_id, "end")}>
              <Square className="mr-1 size-4" /> {t("driver.portal.end")}
            </Button>
          )}
          <IncidentDialog
            tripId={trip.trip_id}
            onSubmit={onIncident}
            t={t}
          />
        </div>
        <div className="flex flex-wrap gap-2">
          <QrScanDialog
            token={token}
            t={t}
            onScan={async () => {
              await reloadManifest()
            }}
          />
          {manifest && manifest.length > 0 && (
            <ManifestPdfButton
              trip={{
                trip_date: trip.trip_date,
                departure_time: trip.departure_time,
                direction: DIRECTION_LABEL[trip.direction],
              }}
              manifest={manifest}
              t={t}
            />
          )}
          <SignatureDialog token={token} tripId={trip.trip_id} t={t} />
          <VehicleConfirmDialog token={token} tripId={trip.trip_id} t={t} />
        </div>
        <Button
          variant="outline"
          onClick={() => {
            onOpen()
            setOpen((v) => !v)
          }}
        >
          {open ? t("driver.portal.hideManifest") : t("driver.portal.manifest")}
        </Button>
        {open && manifest && (
          <div className="space-y-2">
            {manifest.length === 0 && (
              <p className="text-xs text-muted-foreground">{t("driver.portal.noPassengers")}</p>
            )}
            {manifest.map((m) => (
              <div
                key={m.booking_reference}
                className="rounded-lg border bg-card p-3 text-xs"
              >
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="font-semibold text-sm">
                    {m.first_name} {m.last_name}
                  </div>
                  <div className="flex flex-wrap items-center gap-2">
                    {!m.is_paid && (
                      <Badge variant="outline" className="text-[10px]">
                        À payer
                      </Badge>
                    )}
                    {m.urgent && <Badge variant="destructive">Urgent</Badge>}
                    <Button
                      size="sm"
                      variant={checked[m.booking_reference] ? "secondary" : "outline"}
                      onClick={async () => {
                        await onCheckIn(trip.trip_id, m.booking_reference)
                        setChecked((p) => ({ ...p, [m.booking_reference]: true }))
                      }}
                      disabled={checked[m.booking_reference]}
                    >
                      <CheckCircle className="mr-1 size-3" />
                      {checked[m.booking_reference] ? t("driver.portal.checkedIn") : t("driver.portal.checkIn")}
                    </Button>
                  </div>
                </div>
                <div className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-muted-foreground">
                  <span className="font-mono">{m.booking_reference}</span>
                  <span>·</span>
                  <a href={`https://wa.me/${m.whatsapp.replace(/\D/g, "")}`} className="hover:text-foreground" target="_blank" rel="noreferrer noopener">
                    {m.whatsapp}
                  </a>
                  {m.location_name && (
                    <>
                      <span>·</span>
                      <span className="flex items-center gap-1">
                        <MapPin className="size-3" /> {m.location_name}
                      </span>
                    </>
                  )}
                  {m.baggage_count > 0 && (
                    <>
                      <span>·</span>
                      <span>
                        {m.baggage_count} {t("driver.portal.bags")}
                      </span>
                    </>
                  )}
                </div>
                {m.notes && <p className="mt-2 text-muted-foreground">{m.notes}</p>}
              </div>
            ))}
          </div>
        )}
      </CardContent>
    </Card>
  )
}

function UpcomingTrips({
  trips,
  manifestByTrip,
  loadManifest,
  handleTripAction,
  handleCheckIn,
  handleIncident,
  locale,
  t,
  token,
}: {
  trips: Trip[]
  manifestByTrip: Record<string, ManifestRow[]>
  loadManifest: (tripId: string, force?: boolean) => Promise<void>
  handleTripAction: (tripId: string, action: "start" | "end") => Promise<void>
  handleCheckIn: (tripId: string, ref: string) => Promise<void>
  handleIncident: (
    tripId: string,
    kind: string,
    severity: string,
    description: string,
    attachment: File | null
  ) => Promise<boolean>
  locale: Locale
  t: (k: string) => string
  token: string
}) {
  const PAGE_SIZE = 5
  const [weekOffset, setWeekOffset] = useState(0)
  const [page, setPage] = useState(1)

  const weekStart = startOfWeek(addWeeks(new Date(), weekOffset), { weekStartsOn: 1 })
  const weekEnd = endOfWeek(weekStart, { weekStartsOn: 1 })

  const filtered = trips.filter((tr) => {
    const d = parseISO(tr.trip_date)
    return isWithinInterval(d, { start: weekStart, end: weekEnd })
  })

  const totalPages = Math.max(1, Math.ceil(filtered.length / PAGE_SIZE))
  const safePage = Math.min(page, totalPages)
  const pageSlice = filtered.slice((safePage - 1) * PAGE_SIZE, safePage * PAGE_SIZE)

  function gotoWeek(delta: number) {
    setWeekOffset((w) => w + delta)
    setPage(1)
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg border bg-muted/40 px-3 py-2">
        <div className="flex items-center gap-2 text-sm">
          <CalendarIcon className="size-4 text-muted-foreground" />
          <span className="font-medium">
            {format(weekStart, "d MMM", { locale })} – {format(weekEnd, "d MMM yyyy", { locale })}
          </span>
        </div>
        <div className="flex items-center gap-1">
          <Button size="sm" variant="outline" onClick={() => gotoWeek(-1)}>
            <ChevronLeft className="size-4" />
          </Button>
          <Button size="sm" variant="outline" onClick={() => gotoWeek(0)} disabled={weekOffset === 0}>
            Cette semaine
          </Button>
          <Button size="sm" variant="outline" onClick={() => gotoWeek(1)}>
            <ChevronRight className="size-4" />
          </Button>
        </div>
      </div>

      {filtered.length === 0 ? (
        <Card>
          <CardContent className="py-10 text-center text-sm text-muted-foreground">
            {t("driver.portal.noTripsUpcoming")}
          </CardContent>
        </Card>
      ) : (
        <>
          {pageSlice.map((tr) => (
            <TripCard
              key={tr.trip_id}
              trip={tr}
              manifest={manifestByTrip[tr.trip_id]}
              onOpen={() => loadManifest(tr.trip_id)}
              onTripAction={handleTripAction}
              onCheckIn={handleCheckIn}
              onIncident={handleIncident}
              locale={locale}
              t={t}
              token={token}
              reloadManifest={() => loadManifest(tr.trip_id, true)}
            />
          ))}
          {totalPages > 1 && (
            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>
                Page {safePage}/{totalPages} · {filtered.length} trajet(s)
              </span>
              <div className="flex items-center gap-1">
                <Button size="sm" variant="outline" onClick={() => setPage((p) => Math.max(1, p - 1))} disabled={safePage === 1}>
                  <ChevronLeft className="size-4" />
                </Button>
                <Button size="sm" variant="outline" onClick={() => setPage((p) => Math.min(totalPages, p + 1))} disabled={safePage === totalPages}>
                  <ChevronRight className="size-4" />
                </Button>
              </div>
            </div>
          )}
        </>
      )}
    </div>
  )
}

function IncidentDialog({
  tripId,
  onSubmit,
  t,
}: {
  tripId: string
  onSubmit: (
    tripId: string,
    kind: string,
    severity: string,
    description: string,
    attachment: File | null
  ) => Promise<boolean>
  t: (k: string) => string
}) {
  const [open, setOpen] = useState(false)
  const [kind, setKind] = useState("other")
  const [severity, setSeverity] = useState("low")
  const [description, setDescription] = useState("")
  const [attachment, setAttachment] = useState<File | null>(null)
  const [sending, setSending] = useState(false)

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button size="sm" variant="outline">
          <TriangleAlert className="mr-1 size-4" /> {t("driver.portal.reportIncident")}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t("driver.portal.reportIncident")}</DialogTitle>
          <DialogDescription>{t("driver.portal.incidentDesc")}</DialogDescription>
        </DialogHeader>
        <div className="grid gap-4">
          <FormField>
            <Label htmlFor="incident-kind">{t("driver.portal.incidentKind")}</Label>
            <Select value={kind} onValueChange={setKind}>
              <SelectTrigger id="incident-kind"><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem value="breakdown">{t("driver.portal.kind.breakdown")}</SelectItem>
                <SelectItem value="accident">{t("driver.portal.kind.accident")}</SelectItem>
                <SelectItem value="delay">{t("driver.portal.kind.delay")}</SelectItem>
                <SelectItem value="passenger">{t("driver.portal.kind.passenger")}</SelectItem>
                <SelectItem value="other">{t("driver.portal.kind.other")}</SelectItem>
              </SelectContent>
            </Select>
          </FormField>
          <FormField>
            <Label htmlFor="incident-severity">{t("driver.portal.incidentSeverity")}</Label>
            <Select value={severity} onValueChange={setSeverity}>
              <SelectTrigger id="incident-severity"><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem value="low">{t("driver.portal.sev.low")}</SelectItem>
                <SelectItem value="medium">{t("driver.portal.sev.medium")}</SelectItem>
                <SelectItem value="high">{t("driver.portal.sev.high")}</SelectItem>
                <SelectItem value="critical">{t("driver.portal.sev.critical")}</SelectItem>
              </SelectContent>
            </Select>
          </FormField>
          <FormField>
            <Label htmlFor="incident-desc">{t("driver.portal.incidentDesc")}</Label>
            <Textarea
              id="incident-desc"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
            />
          </FormField>
          <FormField>
            <Label htmlFor="incident-file">{t("driver.portal.incidentAttachment")}</Label>
            <input
              id="incident-file"
              type="file"
              accept="image/*,audio/*"
              onChange={(e) => setAttachment(e.target.files?.[0] ?? null)}
              className="block w-full text-sm file:mr-3 file:rounded-md file:border file:border-border file:bg-muted file:px-3 file:py-1.5 file:text-xs file:font-medium hover:file:bg-muted/80"
            />
          </FormField>
        </div>
        <DialogFooter>
          <Button
            onClick={async () => {
              setSending(true)
              const ok = await onSubmit(tripId, kind, severity, description, attachment)
              setSending(false)
              if (ok) {
                setOpen(false)
                setDescription("")
                setAttachment(null)
              }
            }}
            disabled={sending}
          >
            {sending && <Loader2 className="mr-2 size-4 animate-spin" />}
            {t("driver.portal.incidentSend")}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}
