import { useEffect, useMemo, useState } from "react"
import { toast } from "sonner"
import { format } from "date-fns"
import { fr } from "date-fns/locale"
import {
  Loader as Loader2,
  Check,
  Car,
  History,
  Save,
  Users,
  Eye,
  TriangleAlert as AlertTriangle,
  Lock,
} from "lucide-react"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import { Badge } from "@/components/ui/badge"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table"
import { supabase } from "@/lib/supabase"
import { useI18n } from "@/lib/i18n"

type DispatchTrip = {
  trip_id: string
  trip_date: string
  direction: string
  departure_time: string
  status: string
  capacity: number
  service_type: string
  origin_booking_id: string | null
  is_locked: boolean
  preferred_vehicle_id: string | null
  preferred_vehicle_label: string | null
  passenger_count: number
  confirmed_count: number
  pending_count: number
  revenue_xof: number
  driver_id: string | null
  driver_name: string | null
  driver_status: string | null
  driver_rating: number | null
  vehicle_planned_id: string | null
  vehicle_planned_label: string | null
  vehicle_actual_id: string | null
  vehicle_actual_label: string | null
}

type TripBooking = {
  booking_id: string
  reference: string
  first_name: string
  last_name: string
  whatsapp: string
  passenger_count: number
  formula: string
  status: string
  amount: number
  urgent: boolean
  location_name: string
  baggage_count: number
  notes: string
  created_at: string
}

type DriverOption = { id: string; full_name: string; rating_avg: number; rating_count: number }
type VehicleOption = { id: string; label: string; status: string }
type AssignmentHistoryRow = {
  id: string
  action: string
  actor_kind: string
  reason: string | null
  created_at: string
}

const MAX_RANGE_DAYS = 7

function clampRange(from: string, to: string): { from: string; to: string } {
  const today = new Date()
  today.setHours(0, 0, 0, 0)
  const todayIso = today.toISOString().slice(0, 10)
  const maxTo = new Date(today.getTime() + (MAX_RANGE_DAYS - 1) * 86400000)
    .toISOString()
    .slice(0, 10)
  const f = from < todayIso ? todayIso : from > maxTo ? maxTo : from
  let tt = to < f ? f : to
  const maxToFromFrom = new Date(new Date(f).getTime() + (MAX_RANGE_DAYS - 1) * 86400000)
    .toISOString()
    .slice(0, 10)
  if (tt > maxToFromFrom) tt = maxToFromFrom
  if (tt > maxTo) tt = maxTo
  return { from: f, to: tt }
}

const ERROR_LABELS: Record<string, string> = {
  driver_locked_by_privatisation: "Ce chauffeur est verrouillé sur une Privatisation VIP ce jour-là.",
  vehicle_locked_by_privatisation: "Ce véhicule est verrouillé sur une Privatisation VIP ce jour-là.",
  vehicle_locked_by_client: "Véhicule imposé par le client, non modifiable.",
  driver_not_active: "Chauffeur inactif.",
  vehicle_not_usable: "Véhicule non utilisable.",
}

export function DispatchPanel({ canWrite }: { canWrite: boolean }) {
  const { t } = useI18n()
  const today = new Date().toISOString().slice(0, 10)
  const in6 = new Date(Date.now() + 6 * 86400000).toISOString().slice(0, 10)
  const [fromDate, setFromDate] = useState(today)
  const [toDate, setToDate] = useState(in6)
  const [drivers, setDrivers] = useState<DriverOption[]>([])
  const [vehicles, setVehicles] = useState<VehicleOption[]>([])
  const [trips, setTrips] = useState<DispatchTrip[]>([])
  const [loadingMeta, setLoadingMeta] = useState(true)
  const [loadingTrips, setLoadingTrips] = useState(false)

  async function loadMeta() {
    setLoadingMeta(true)
    const [dRes, vRes] = await Promise.all([
      supabase.rpc("admin_list_active_drivers"),
      supabase.rpc("admin_list_active_vehicles"),
    ])
    setDrivers((dRes.data as DriverOption[]) || [])
    setVehicles((vRes.data as VehicleOption[]) || [])
    setLoadingMeta(false)
  }

  async function loadTrips() {
    setLoadingTrips(true)
    const { data, error } = await supabase.rpc("admin_list_trips_for_dispatch", {
      p_from_date: fromDate || null,
      p_to_date: toDate || null,
    })
    setLoadingTrips(false)
    if (error) toast.error(error.message)
    setTrips((data as DispatchTrip[]) || [])
  }

  useEffect(() => {
    loadMeta()
  }, [])

  useEffect(() => {
    loadTrips()
  }, [fromDate, toDate])

  return (
    <Card>
      <CardHeader>
        <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
          <div>
            <CardTitle className="flex items-center gap-2">
              <Car className="size-5 text-primary" /> {t("admin.dispatch.title")}
            </CardTitle>
            <CardDescription>Trajets réservés sur la période (7 jours max).</CardDescription>
          </div>
          <div className="flex flex-wrap gap-2">
            <FormField>
              <Label htmlFor="dp-from" className="text-xs">{t("admin.dispatch.range.from")}</Label>
              <Input
                id="dp-from"
                type="date"
                value={fromDate}
                onChange={(e) => {
                  const r = clampRange(e.target.value, toDate)
                  setFromDate(r.from)
                  setToDate(r.to)
                }}
                className="w-full sm:w-[150px]"
              />
            </FormField>
            <FormField>
              <Label htmlFor="dp-to" className="text-xs">{t("admin.dispatch.range.to")}</Label>
              <Input
                id="dp-to"
                type="date"
                value={toDate}
                onChange={(e) => {
                  const r = clampRange(fromDate, e.target.value)
                  setFromDate(r.from)
                  setToDate(r.to)
                }}
                className="w-full sm:w-[150px]"
              />
            </FormField>
          </div>
        </div>
      </CardHeader>
      <CardContent>
        {loadingMeta || loadingTrips ? (
          <Loader2 className="mx-auto size-6 animate-spin text-primary" />
        ) : (
          <PlanningTab
            canWrite={canWrite}
            trips={trips}
            drivers={drivers}
            vehicles={vehicles}
            onReload={loadTrips}
          />
        )}
      </CardContent>
    </Card>
  )
}

function PlanningTab({
  canWrite,
  trips,
  drivers,
  vehicles,
  onReload,
}: {
  canWrite: boolean
  trips: DispatchTrip[]
  drivers: DriverOption[]
  vehicles: VehicleOption[]
  onReload: () => void
}) {
  const { t } = useI18n()
  const [draft, setDraft] = useState<Record<string, { driver_id: string; vehicle_planned_id: string; vehicle_actual_id: string }>>({})
  const [savingId, setSavingId] = useState<string | null>(null)
  const [historyFor, setHistoryFor] = useState<DispatchTrip | null>(null)
  const [history, setHistory] = useState<AssignmentHistoryRow[]>([])
  const [historyLoading, setHistoryLoading] = useState(false)
  const [bookingsFor, setBookingsFor] = useState<DispatchTrip | null>(null)
  const [bookings, setBookings] = useState<TripBooking[]>([])
  const [bookingsLoading, setBookingsLoading] = useState(false)

  const isLockedStatus = (s: string) => ["done", "in_progress", "cancelled"].includes(s)

  useEffect(() => {
    const initial: typeof draft = {}
    for (const trip of trips) {
      initial[trip.trip_id] = {
        driver_id: trip.driver_id || "",
        vehicle_planned_id: trip.vehicle_planned_id || "",
        vehicle_actual_id: trip.vehicle_actual_id || "",
      }
    }
    setDraft(initial)
  }, [trips])

  function updateDraft(tripId: string, patch: Partial<{ driver_id: string; vehicle_planned_id: string; vehicle_actual_id: string }>) {
    setDraft((prev) => ({ ...prev, [tripId]: { ...prev[tripId], ...patch } }))
  }

  async function saveAssignment(trip: DispatchTrip) {
    const d = draft[trip.trip_id]
    if (!d) return
    setSavingId(trip.trip_id)
    const { data, error } = await supabase.rpc("admin_assign_trip_v2", {
      p_trip_id: trip.trip_id,
      p_driver_id: d.driver_id || null,
      p_vehicle_planned_id: d.vehicle_planned_id || null,
      p_reason: "",
    })
    setSavingId(null)
    const r = data as { ok: boolean; error?: string; warning?: string | null } | null
    if (error || !r?.ok) {
      const code = r?.error || error?.message || "error"
      toast.error(ERROR_LABELS[code] || code)
      return
    }
    if (r.warning === "vehicle_mismatch_preference") {
      toast.warning("Véhicule différent de celui souhaité par le client")
    } else {
      toast.success("Affectation enregistrée")
    }
    onReload()
  }

  async function saveActual(trip: DispatchTrip) {
    const d = draft[trip.trip_id]
    if (!d?.vehicle_actual_id) return
    setSavingId(trip.trip_id + ":actual")
    const { data, error } = await supabase.rpc("admin_confirm_vehicle_actual", {
      p_trip_id: trip.trip_id,
      p_vehicle_actual_id: d.vehicle_actual_id,
      p_reason: "",
    })
    setSavingId(null)
    const r = data as { ok: boolean; error?: string } | null
    if (error || !r?.ok) {
      toast.error(r?.error || error?.message || "error")
      return
    }
    toast.success("ok")
    onReload()
  }

  async function openBookings(trip: DispatchTrip) {
    setBookingsFor(trip)
    setBookingsLoading(true)
    const { data, error } = await supabase.rpc("admin_list_trip_bookings", { p_trip_id: trip.trip_id })
    if (error) toast.error(error.message)
    setBookings((data as TripBooking[]) || [])
    setBookingsLoading(false)
  }

  async function openHistory(trip: DispatchTrip) {
    setHistoryFor(trip)
    setHistoryLoading(true)
    const { data, error } = await supabase
      .from("trip_assignment_history")
      .select("id, action, actor_kind, reason, created_at")
      .eq("trip_id", trip.trip_id)
      .order("created_at", { ascending: false })
      .limit(100)
    if (error) toast.error(error.message)
    setHistory((data as AssignmentHistoryRow[]) || [])
    setHistoryLoading(false)
  }

  const byDate = useMemo(() => {
    const m = new Map<string, DispatchTrip[]>()
    for (const t of trips) {
      const arr = m.get(t.trip_date) || []
      arr.push(t)
      m.set(t.trip_date, arr)
    }
    return m
  }, [trips])

  if (trips.length === 0) {
    return (
      <div className="rounded-lg border bg-muted/40 py-12 text-center">
        <Car className="mx-auto size-8 text-muted-foreground/60" />
        <div className="mt-3 text-sm font-medium">Aucune réservation sur la période</div>
        <div className="text-xs text-muted-foreground">
          Les trajets apparaissent ici dès qu'un client finalise une réservation.
        </div>
      </div>
    )
  }

  return (
    <>
      <div className="grid gap-4">
        {Array.from(byDate.entries()).map(([day, dayTrips]) => (
          <div key={day} className="rounded-lg border">
            <div className="flex items-center justify-between border-b bg-muted/40 px-3 py-2">
              <div className="text-sm font-medium">
                {format(new Date(day), "EEEE d MMMM yyyy", { locale: fr })}
              </div>
              <Badge variant="outline" className="text-[10px]">
                {dayTrips.length} trajet{dayTrips.length > 1 ? "s" : ""}
              </Badge>
            </div>
            <ul className="divide-y">
              {dayTrips.map((tr) => {
                const d = draft[tr.trip_id] || { driver_id: "", vehicle_planned_id: "", vehicle_actual_id: "" }
                const changed =
                  d.driver_id !== (tr.driver_id || "") ||
                  d.vehicle_planned_id !== (tr.vehicle_planned_id || "")
                const actualChanged = d.vehicle_actual_id !== (tr.vehicle_actual_id || "")
                const locked = isLockedStatus(tr.status)
                const cap = tr.capacity || 3
                const ratio = cap > 0 ? tr.passenger_count / cap : 0
                const paxVariant: "default" | "outline" | "destructive" | "secondary" =
                  tr.passenger_count >= cap ? "destructive" : ratio >= 0.66 ? "default" : "outline"
                const isPriv = tr.service_type === "privatisation"
                const vehicleLocked = isPriv && tr.is_locked
                return (
                  <li key={tr.trip_id} className={`px-3 py-3 ${locked ? "opacity-70" : ""}`}>
                    <div className="flex flex-wrap items-center gap-2 text-sm">
                      <Badge variant={isPriv ? "default" : "secondary"} className="text-[10px]">
                        {isPriv ? "Privatisation VIP" : "Covoiturage VIP"}
                      </Badge>
                      {vehicleLocked && (
                        <Badge variant="destructive" className="text-[10px]">
                          <Lock className="mr-1 size-3" /> Verrouillé
                        </Badge>
                      )}
                      <span className="font-mono tabular-nums">{tr.departure_time?.slice(0, 5)}</span>
                      <span className="text-muted-foreground">
                        {tr.direction === "cotonou_to_lome"
                          ? t("admin.dispatch.dir.cotoLome")
                          : t("admin.dispatch.dir.lomeCoto")}
                      </span>
                      <Badge variant={paxVariant} className="ml-auto">
                        <Users className="mr-1 size-3" />
                        {tr.passenger_count}/{cap}
                      </Badge>
                      {tr.pending_count > 0 && (
                        <Badge variant="secondary" className="text-[10px]" title="En attente de paiement">
                          +{tr.pending_count}
                        </Badge>
                      )}
                      <Badge variant={tr.status === "done" ? "default" : "outline"} className="text-[10px]">
                        {tr.status}
                      </Badge>
                      {tr.revenue_xof > 0 && (
                        <span className="text-xs tabular-nums text-muted-foreground">
                          {tr.revenue_xof.toLocaleString("fr-FR")} F
                        </span>
                      )}
                    </div>
                    {isPriv && tr.preferred_vehicle_label && (
                      <div className="mt-1 text-xs text-muted-foreground">
                        Véhicule imposé par le client : <span className="font-medium">{tr.preferred_vehicle_label}</span>
                      </div>
                    )}
                    <div className="mt-2 grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
                      <Select
                        value={d.driver_id || "none"}
                        onValueChange={(v) => updateDraft(tr.trip_id, { driver_id: v === "none" ? "" : v })}
                        disabled={!canWrite || locked}
                      >
                        <SelectTrigger className="w-full">
                          <SelectValue placeholder="Chauffeur" />
                        </SelectTrigger>
                        <SelectContent>
                          <SelectItem value="none">— Chauffeur —</SelectItem>
                          {drivers.map((dr) => (
                            <SelectItem key={dr.id} value={dr.id}>
                              {dr.full_name} ({Number(dr.rating_avg || 0).toFixed(1)}★)
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                      <Select
                        value={d.vehicle_planned_id || "none"}
                        onValueChange={(v) => updateDraft(tr.trip_id, { vehicle_planned_id: v === "none" ? "" : v })}
                        disabled={!canWrite || locked || vehicleLocked}
                      >
                        <SelectTrigger className="w-full">
                          <SelectValue placeholder="Véhicule prévu" />
                        </SelectTrigger>
                        <SelectContent>
                          <SelectItem value="none">— Véhicule prévu —</SelectItem>
                          {vehicles
                            .filter((v) => v.status === "active")
                            .map((v) => {
                              const pref = isPriv && tr.preferred_vehicle_id === v.id
                              return (
                                <SelectItem key={v.id} value={v.id}>
                                  {pref ? "★ " : ""}
                                  {v.label}
                                </SelectItem>
                              )
                            })}
                        </SelectContent>
                      </Select>
                      <Select
                        value={d.vehicle_actual_id || "none"}
                        onValueChange={(v) => updateDraft(tr.trip_id, { vehicle_actual_id: v === "none" ? "" : v })}
                        disabled={!canWrite || locked}
                      >
                        <SelectTrigger className="w-full">
                          <SelectValue placeholder="Véhicule réel" />
                        </SelectTrigger>
                        <SelectContent>
                          <SelectItem value="none">— Véhicule réel —</SelectItem>
                          {vehicles.map((v) => (
                            <SelectItem key={v.id} value={v.id}>
                              {v.label}
                              {v.status === "maintenance" ? " · maint." : ""}
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                    </div>
                    <div className="mt-2 flex flex-wrap gap-1">
                      {canWrite && changed && (
                        <Button size="sm" onClick={() => saveAssignment(tr)} disabled={savingId === tr.trip_id}>
                          {savingId === tr.trip_id ? <Loader2 className="size-3 animate-spin" /> : <Save className="size-3" />}
                          <span className="ml-1">Enregistrer</span>
                        </Button>
                      )}
                      {canWrite && actualChanged && (
                        <Button size="sm" variant="outline" onClick={() => saveActual(tr)} disabled={savingId === tr.trip_id + ":actual"}>
                          {savingId === tr.trip_id + ":actual" ? <Loader2 className="size-3 animate-spin" /> : <Check className="size-3" />}
                          <span className="ml-1">Confirmer véh. réel</span>
                        </Button>
                      )}
                      <Button size="sm" variant="outline" onClick={() => openBookings(tr)}>
                        <Eye className="size-3" />
                        <span className="ml-1">Réservations</span>
                      </Button>
                      <Button size="sm" variant="outline" onClick={() => openHistory(tr)}>
                        <History className="size-3" />
                        <span className="ml-1">Historique</span>
                      </Button>
                    </div>
                  </li>
                )
              })}
            </ul>
          </div>
        ))}
      </div>

      <Dialog open={!!historyFor} onOpenChange={(o) => !o && setHistoryFor(null)}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>Historique d'affectation</DialogTitle>
            <DialogDescription>
              {historyFor ? (
                <>
                  Trajet du {format(new Date(historyFor.trip_date), "dd MMM yyyy", { locale: fr })} ·{" "}
                  {historyFor.direction === "cotonou_to_lome"
                    ? t("admin.dispatch.dir.cotoLome")
                    : t("admin.dispatch.dir.lomeCoto")}
                </>
              ) : null}
            </DialogDescription>
          </DialogHeader>
          {historyLoading ? (
            <Loader2 className="mx-auto size-6 animate-spin text-primary" />
          ) : history.length === 0 ? (
            <div className="py-6 text-center text-sm text-muted-foreground">Aucun événement.</div>
          ) : (
            <div className="max-h-[60vh] overflow-auto">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Date</TableHead>
                    <TableHead>Acteur</TableHead>
                    <TableHead>Action</TableHead>
                    <TableHead>Détails</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {history.map((h) => (
                    <TableRow key={h.id}>
                      <TableCell className="whitespace-nowrap text-xs">
                        {format(new Date(h.created_at), "dd MMM HH:mm", { locale: fr })}
                      </TableCell>
                      <TableCell className="text-xs">
                        <Badge variant="outline">{h.actor_kind}</Badge>
                      </TableCell>
                      <TableCell className="text-xs">{h.action}</TableCell>
                      <TableCell className="text-xs text-muted-foreground">
                        {h.reason ? h.reason : "—"}
                      </TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </div>
          )}
          <DialogFooter>
            <Button variant="outline" onClick={() => setHistoryFor(null)}>Fermer</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <Dialog open={!!bookingsFor} onOpenChange={(o) => !o && setBookingsFor(null)}>
        <DialogContent className="max-w-3xl">
          <DialogHeader>
            <DialogTitle>Réservations du trajet</DialogTitle>
            <DialogDescription>
              {bookingsFor ? (
                <>
                  {format(new Date(bookingsFor.trip_date), "EEEE d MMMM yyyy", { locale: fr })} ·{" "}
                  {bookingsFor.direction === "cotonou_to_lome"
                    ? t("admin.dispatch.dir.cotoLome")
                    : t("admin.dispatch.dir.lomeCoto")}{" "}
                  · {bookingsFor.passenger_count}/{bookingsFor.capacity} passagers
                </>
              ) : null}
            </DialogDescription>
          </DialogHeader>
          {bookingsLoading ? (
            <Loader2 className="mx-auto size-6 animate-spin text-primary" />
          ) : bookings.length === 0 ? (
            <div className="py-6 text-center text-sm text-muted-foreground">Aucune réservation active.</div>
          ) : (
            <div className="max-h-[60vh] overflow-auto">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Réf.</TableHead>
                    <TableHead>Client</TableHead>
                    <TableHead>Pax</TableHead>
                    <TableHead>Formule</TableHead>
                    <TableHead>Lieu</TableHead>
                    <TableHead>Statut</TableHead>
                    <TableHead>Montant</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {bookings.map((b) => (
                    <TableRow key={b.booking_id}>
                      <TableCell className="font-mono text-xs">{b.reference}</TableCell>
                      <TableCell className="text-xs">
                        <div className="flex items-center gap-1">
                          <span>
                            {b.first_name} {b.last_name}
                          </span>
                          {b.urgent && (
                            <Badge variant="destructive" className="text-[10px]">
                              <AlertTriangle className="mr-0.5 size-2.5" /> urgent
                            </Badge>
                          )}
                        </div>
                        <div className="text-muted-foreground">{b.whatsapp}</div>
                      </TableCell>
                      <TableCell>
                        <Badge variant="outline">{b.passenger_count}</Badge>
                      </TableCell>
                      <TableCell className="text-xs">{b.formula}</TableCell>
                      <TableCell className="text-xs">{b.location_name || "—"}</TableCell>
                      <TableCell>
                        <Badge
                          variant={
                            b.status === "confirmed"
                              ? "default"
                              : b.status === "payment_initiated"
                              ? "secondary"
                              : "outline"
                          }
                          className="text-[10px]"
                        >
                          {b.status}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-xs tabular-nums">
                        {b.amount.toLocaleString("fr-FR")} F
                      </TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </div>
          )}
          <DialogFooter>
            <Button variant="outline" onClick={() => setBookingsFor(null)}>Fermer</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  )
}
