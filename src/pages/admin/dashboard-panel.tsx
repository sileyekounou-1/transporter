import { useEffect, useState, useCallback } from "react"
import { supabase, DIRECTION_LABEL, type Direction } from "@/lib/supabase"
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Badge } from "@/components/ui/badge"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { Check, X, Loader, Users, Car, CalendarDays, Receipt, Clock, FileText } from "lucide-react"
import { toast } from "sonner"
import { adminBookingErrorMessage } from "@/lib/booking-errors"
import { format, startOfDay, endOfDay } from "date-fns"
import { fr } from "date-fns/locale"

interface Stats { total: number; pending: number; confirmed: number; completed: number; noShow: number; revenue: number }

interface PendingBooking {
  id: string; reference: string; client_name: string; formula: string
  direction: Direction; trip_date: string; amount: number; status: string
}

interface TodayTrip {
  trip_date: string; direction: Direction; departure_time: string
  driver_name: string | null; vehicle: string | null; passenger_count: number
}

interface TripReport {
  id: string; trip_date: string; direction: string; departure_time: string | null
  service_type: string | null; duration_minutes: number | null
  total_bookings: number; completed_count: number; no_show_count: number
  total_revenue: number; incidents_count: number; created_at: string
}

export function DashboardPanel() {
  const [stats, setStats] = useState<Stats>({ total: 0, pending: 0, confirmed: 0, completed: 0, noShow: 0, revenue: 0 })
  const [pendingBookings, setPendingBookings] = useState<PendingBooking[]>([])
  const [todayTrips, setTodayTrips] = useState<TodayTrip[]>([])
  const [tripReports, setTripReports] = useState<TripReport[]>([])
  const [loading, setLoading] = useState(true)
  const [actionLoading, setActionLoading] = useState<string | null>(null)

  const fetchData = useCallback(async () => {
    setLoading(true)
    try {
      const thirtyDaysAgo = new Date()
      thirtyDaysAgo.setDate(thirtyDaysAgo.getDate() - 30)

      // Fetch stats
      const { data: allBookings } = await supabase
        .from("bookings")
        .select("id, status, amount")
        .gte("created_at", thirtyDaysAgo.toISOString())

      const bookings = allBookings || []
      const total = bookings.length
      const pending = bookings.filter(
        (b) => b.status === "pending_payment" || b.status === "payment_initiated"
      ).length
      const confirmed = bookings.filter((b) => b.status === "confirmed").length
      const completed = bookings.filter((b) => b.status === "completed").length
      const noShow = bookings.filter((b) => b.status === "no_show").length
      const revenue = bookings
        .filter((b) => b.status === "confirmed" || b.status === "completed")
        .reduce((sum, b) => sum + (b.amount || 0), 0)

      setStats({ total, pending, confirmed, completed, noShow, revenue })

      // Fetch pending approvals
      const { data: pendingData } = await supabase
        .from("bookings")
        .select("id, reference, client_name, formula, direction, trip_date, amount, status")
        .in("status", ["pending_payment", "payment_initiated"])
        .order("created_at", { ascending: false })
        .limit(20)

      setPendingBookings((pendingData as PendingBooking[]) || [])

      // Fetch today's trips
      const today = new Date()
      const { data: tripsData } = await supabase.rpc("admin_list_trips_for_dispatch", {
        date_start: startOfDay(today).toISOString(),
        date_end: endOfDay(today).toISOString(),
      })

      setTodayTrips((tripsData as TodayTrip[]) || [])

      // Fetch recent trip reports
      const { data: reports } = await supabase
        .from("trip_reports")
        .select("id, trip_date, direction, departure_time, service_type, duration_minutes, total_bookings, completed_count, no_show_count, total_revenue, incidents_count, created_at")
        .order("created_at", { ascending: false })
        .limit(10)

      setTripReports((reports as TripReport[]) || [])
    } catch (err) {
      toast.error("Erreur lors du chargement des données")
      console.error(err)
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => {
    fetchData()
  }, [fetchData])

  async function handleAction(bookingId: string, action: "confirmed" | "rejected") {
    setActionLoading(bookingId)
    try {
      const { error } = await supabase
        .from("bookings")
        .update({ status: action })
        .eq("id", bookingId)

      if (error) throw error
      toast.success(action === "confirmed" ? "Réservation confirmée" : "Réservation rejetée")
      await fetchData()
    } catch (err) {
      toast.error(adminBookingErrorMessage(err, "Erreur lors de la mise à jour"))
    } finally {
      setActionLoading(null)
    }
  }

  if (loading) {
    return (
      <div className="flex items-center justify-center py-20">
        <Loader className="h-6 w-6 animate-spin text-muted-foreground" />
        <span className="ml-2 text-muted-foreground">Chargement…</span>
      </div>
    )
  }

  return (
    <div className="space-y-8">
      {/* Stat Cards */}
      <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-6">
        <StatCard
          icon={<CalendarDays className="h-5 w-5 text-primary" />}
          title="Réservations (30j)"
          value={stats.total}
        />
        <StatCard
          icon={<Clock className="h-5 w-5 text-orange-500" />}
          title="En attente"
          value={stats.pending}
          variant="warning"
        />
        <StatCard
          icon={<Check className="h-5 w-5 text-green-600" />}
          title="Confirmées"
          value={stats.confirmed}
          variant="success"
        />
        <StatCard
          icon={<Users className="h-5 w-5 text-blue-600" />}
          title="Terminées"
          value={stats.completed}
        />
        <StatCard
          icon={<X className="h-5 w-5 text-red-500" />}
          title="Absents"
          value={stats.noShow}
        />
        <StatCard
          icon={<Receipt className="h-5 w-5 text-primary" />}
          title="Revenus (FCFA)"
          value={stats.revenue.toLocaleString("fr-FR")}
        />
      </div>

      {/* Pending Approvals */}
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <Users className="h-5 w-5" />
            Approbations en attente
          </CardTitle>
          <CardDescription>
            Réservations nécessitant une validation manuelle
          </CardDescription>
        </CardHeader>
        <CardContent>
          {pendingBookings.length === 0 ? (
            <p className="text-sm text-muted-foreground py-4 text-center">
              Aucune réservation en attente
            </p>
          ) : (
            <div className="overflow-x-auto">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Réf.</TableHead>
                    <TableHead>Client</TableHead>
                    <TableHead>Formule</TableHead>
                    <TableHead>Direction</TableHead>
                    <TableHead>Date</TableHead>
                    <TableHead className="text-right">Montant</TableHead>
                    <TableHead>Statut</TableHead>
                    <TableHead className="text-right">Actions</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {pendingBookings.map((booking) => (
                    <TableRow key={booking.id}>
                      <TableCell className="font-mono text-xs">
                        {booking.reference}
                      </TableCell>
                      <TableCell>{booking.client_name}</TableCell>
                      <TableCell>
                        <Badge variant="outline" className="capitalize">
                          {booking.formula}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-sm">
                        {DIRECTION_LABEL[booking.direction] || booking.direction}
                      </TableCell>
                      <TableCell className="text-sm">
                        {format(new Date(booking.trip_date), "dd MMM yyyy", { locale: fr })}
                      </TableCell>
                      <TableCell className="text-right font-medium">
                        {(booking.amount || 0).toLocaleString("fr-FR")} F
                      </TableCell>
                      <TableCell>
                        <Badge
                          variant={
                            booking.status === "payment_initiated" ? "default" : "secondary"
                          }
                        >
                          {booking.status === "payment_initiated"
                            ? "Paiement initié"
                            : "En attente"}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-right">
                        <div className="flex items-center justify-end gap-1">
                          <Button
                            size="sm"
                            variant="ghost"
                            className="h-7 w-7 p-0 text-green-600 hover:bg-green-50"
                            onClick={() => handleAction(booking.id, "confirmed")}
                            disabled={actionLoading === booking.id}
                            title="Confirmer"
                          >
                            {actionLoading === booking.id ? (
                              <Loader className="h-4 w-4 animate-spin" />
                            ) : (
                              <Check className="h-4 w-4" />
                            )}
                          </Button>
                          <Button
                            size="sm"
                            variant="ghost"
                            className="h-7 w-7 p-0 text-red-600 hover:bg-red-50"
                            onClick={() => handleAction(booking.id, "rejected")}
                            disabled={actionLoading === booking.id}
                            title="Rejeter"
                          >
                            <X className="h-4 w-4" />
                          </Button>
                        </div>
                      </TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </div>
          )}
        </CardContent>
      </Card>

      {/* Today's Trips */}
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <Car className="h-5 w-5" />
            Trajets du jour
          </CardTitle>
          <CardDescription>
            {format(new Date(), "EEEE dd MMMM yyyy", { locale: fr })}
          </CardDescription>
        </CardHeader>
        <CardContent>
          {todayTrips.length === 0 ? (
            <p className="text-sm text-muted-foreground py-4 text-center">
              Aucun trajet prévu aujourd'hui
            </p>
          ) : (
            <div className="overflow-x-auto">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Direction</TableHead>
                    <TableHead>Départ</TableHead>
                    <TableHead>Chauffeur</TableHead>
                    <TableHead>Véhicule</TableHead>
                    <TableHead className="text-center">Passagers</TableHead>
                    <TableHead className="text-right">Statut</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {todayTrips.map((trip, idx) => {
                    const assigned = !!trip.driver_name && !!trip.vehicle
                    return (
                      <TableRow key={idx}>
                        <TableCell className="text-sm">
                          {DIRECTION_LABEL[trip.direction] || trip.direction}
                        </TableCell>
                        <TableCell className="font-mono text-sm">
                          {trip.departure_time || "—"}
                        </TableCell>
                        <TableCell>{trip.driver_name || "—"}</TableCell>
                        <TableCell>{trip.vehicle || "—"}</TableCell>
                        <TableCell className="text-center">
                          <Badge variant="outline">{trip.passenger_count}</Badge>
                        </TableCell>
                        <TableCell className="text-right">
                          {assigned ? (
                            <Badge className="bg-green-100 text-green-800 hover:bg-green-100">
                              Assigné
                            </Badge>
                          ) : (
                            <Badge variant="destructive">Non assigné</Badge>
                          )}
                        </TableCell>
                      </TableRow>
                    )
                  })}
                </TableBody>
              </Table>
            </div>
          )}
        </CardContent>
      </Card>

      {/* Trip Reports */}
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <FileText className="h-5 w-5" />
            Rapports de trajets récents
          </CardTitle>
          <CardDescription>
            Résumé automatique généré à la fin de chaque trajet
          </CardDescription>
        </CardHeader>
        <CardContent>
          {tripReports.length === 0 ? (
            <p className="text-sm text-muted-foreground py-4 text-center">
              Aucun rapport disponible
            </p>
          ) : (
            <div className="overflow-x-auto">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Date</TableHead>
                    <TableHead>Direction</TableHead>
                    <TableHead>Formule</TableHead>
                    <TableHead className="text-center">Embarqués</TableHead>
                    <TableHead className="text-center">Absents</TableHead>
                    <TableHead className="text-center">Durée</TableHead>
                    <TableHead className="text-right">Revenu</TableHead>
                    <TableHead className="text-center">Incidents</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {tripReports.map((r) => (
                    <TableRow key={r.id}>
                      <TableCell className="text-sm">
                        {format(new Date(r.trip_date), "dd MMM yyyy", { locale: fr })}
                        {r.departure_time ? ` ${r.departure_time.slice(0, 5)}` : ""}
                      </TableCell>
                      <TableCell className="text-sm">
                        {DIRECTION_LABEL[r.direction as Direction] || r.direction}
                      </TableCell>
                      <TableCell>
                        <Badge variant="outline" className="capitalize text-xs">
                          {r.service_type || "—"}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-center">
                        <Badge className="bg-green-100 text-green-800 hover:bg-green-100">
                          {r.completed_count}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-center">
                        {r.no_show_count > 0 ? (
                          <Badge variant="destructive">{r.no_show_count}</Badge>
                        ) : (
                          <span className="text-muted-foreground">0</span>
                        )}
                      </TableCell>
                      <TableCell className="text-center text-sm">
                        {r.duration_minutes ? `${r.duration_minutes} min` : "—"}
                      </TableCell>
                      <TableCell className="text-right font-medium">
                        {r.total_revenue.toLocaleString("fr-FR")} F
                      </TableCell>
                      <TableCell className="text-center">
                        {r.incidents_count > 0 ? (
                          <Badge variant="destructive">{r.incidents_count}</Badge>
                        ) : (
                          <span className="text-muted-foreground">0</span>
                        )}
                      </TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  )
}

function StatCard({
  icon,
  title,
  value,
  variant,
}: {
  icon: React.ReactNode
  title: string
  value: string | number
  variant?: "warning" | "success"
}) {
  return (
    <Card>
      <CardContent className="flex items-center gap-4 p-5">
        <div className="rounded-lg bg-muted p-2.5">{icon}</div>
        <div>
          <p className="text-sm text-muted-foreground">{title}</p>
          <p
            className={`text-2xl font-bold ${
              variant === "warning"
                ? "text-orange-600"
                : variant === "success"
                  ? "text-green-600"
                  : "text-foreground"
            }`}
          >
            {value}
          </p>
        </div>
      </CardContent>
    </Card>
  )
}
