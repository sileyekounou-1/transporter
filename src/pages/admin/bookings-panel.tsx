import { useEffect, useState, useCallback } from "react"
import { supabase, DIRECTION_LABEL, type Direction, type Formula } from "@/lib/supabase"
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Badge } from "@/components/ui/badge"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription, DialogFooter } from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Checkbox } from "@/components/ui/checkbox"
import { Select, SelectTrigger, SelectValue, SelectContent, SelectItem } from "@/components/ui/select"
import { Loader, Check, X, MapPin } from "lucide-react"
import { toast } from "sonner"
import { adminBookingErrorMessage } from "@/lib/booking-errors"
import { format } from "date-fns"
import { fr } from "date-fns/locale"

interface Booking {
  id: string
  reference: string
  formula: Formula
  direction: Direction
  trip_date: string
  first_name: string
  last_name: string
  whatsapp: string
  amount: number
  status: string
  passenger_count: number
  pickup_city: string | null
  pickup_mode: string | null
  pickup_address: string | null
  pickup_lat: number | null
  pickup_lng: number | null
  pickup_maps_url: string | null
}

type StatusFilter = "all" | "pending_payment" | "payment_initiated" | "confirmed" | "rejected"
type FormulaFilter = "all" | "covoiturage" | "privatisation"

const STATUS_FILTERS: { label: string; value: StatusFilter }[] = [
  { label: "Toutes", value: "all" },
  { label: "En attente", value: "pending_payment" },
  { label: "Paiement initié", value: "payment_initiated" },
  { label: "Confirmées", value: "confirmed" },
  { label: "Rejetées", value: "rejected" },
]

const FORMULA_FILTERS: { label: string; value: FormulaFilter }[] = [
  { label: "Toutes formules", value: "all" },
  { label: "Covoiturage", value: "covoiturage" },
  { label: "Privatisation", value: "privatisation" },
]

function PaymentBadge({ status }: { status: string }) {
  if (status === "confirmed") return <Badge variant="default">Payé</Badge>
  if (status === "payment_initiated") return <Badge variant="secondary">En cours</Badge>
  return <Badge variant="outline">Non payé</Badge>
}

export function BookingsPanel({ canWrite }: { canWrite: boolean }) {
  const [bookings, setBookings] = useState<Booking[]>([])
  const [loading, setLoading] = useState(true)
  const [actionLoading, setActionLoading] = useState<string | null>(null)
  const [statusFilter, setStatusFilter] = useState<StatusFilter>("all")
  const [formulaFilter, setFormulaFilter] = useState<FormulaFilter>("all")
  const [selected, setSelected] = useState<Set<string>>(new Set())
  const [bulkStatus, setBulkStatus] = useState<string>("confirmed")
  const [bulkLoading, setBulkLoading] = useState(false)

  // Pickup edit dialog
  const [editPickup, setEditPickup] = useState<Booking | null>(null)
  const [pickupForm, setPickupForm] = useState({ city: "", address: "", lat: "", lng: "", maps_url: "" })

  const fetchBookings = useCallback(async () => {
    setLoading(true)
    const { data, error } = await supabase
      .from("bookings")
      .select("id, reference, formula, direction, trip_date, first_name, last_name, whatsapp, amount, status, passenger_count, pickup_city, pickup_mode, pickup_address, pickup_lat, pickup_lng, pickup_maps_url")
      .order("created_at", { ascending: false })
      .limit(200)
    if (error) toast.error("Erreur chargement réservations")
    else setBookings(data || [])
    setLoading(false)
  }, [])

  useEffect(() => { fetchBookings() }, [fetchBookings])

  const filtered = bookings.filter((b) => {
    if (statusFilter !== "all" && b.status !== statusFilter) return false
    if (formulaFilter !== "all" && b.formula !== formulaFilter) return false
    return true
  })

  const updateStatus = async (id: string, newStatus: string) => {
    setActionLoading(id)
    const { error } = await supabase.from("bookings").update({ status: newStatus }).eq("id", id)
    if (error) toast.error(adminBookingErrorMessage(error, "Erreur mise à jour"))
    else {
      toast.success(newStatus === "confirmed" ? "Réservation confirmée" : "Réservation rejetée")
      fetchBookings()
    }
    setActionLoading(null)
  }

  const handleBulkUpdate = async () => {
    if (selected.size === 0) { toast.error("Aucune réservation sélectionnée"); return }
    setBulkLoading(true)
    const { data, error } = await supabase.rpc("admin_bulk_update_bookings", {
      p_ids: Array.from(selected),
      p_status: bulkStatus,
    })
    const res = data as { ok: boolean; error?: string } | null
    if (error || !res?.ok) toast.error(res?.error === "invalid_status" ? "Statut non autorisé" : adminBookingErrorMessage(error, "Erreur mise à jour groupée"))
    else {
      toast.success(`${selected.size} réservation(s) mise(s) à jour`)
      setSelected(new Set())
      fetchBookings()
    }
    setBulkLoading(false)
  }

  const openPickupEdit = (b: Booking) => {
    setEditPickup(b)
    setPickupForm({
      city: b.pickup_city || "",
      address: b.pickup_address || "",
      lat: b.pickup_lat?.toString() || "",
      lng: b.pickup_lng?.toString() || "",
      maps_url: b.pickup_maps_url || "",
    })
  }

  const savePickup = async () => {
    if (!editPickup) return
    const { error } = await supabase.from("bookings").update({
      pickup_city: pickupForm.city || null,
      pickup_address: pickupForm.address || null,
      pickup_lat: pickupForm.lat ? parseFloat(pickupForm.lat) : null,
      pickup_lng: pickupForm.lng ? parseFloat(pickupForm.lng) : null,
      pickup_maps_url: pickupForm.maps_url || null,
    }).eq("id", editPickup.id)
    if (error) toast.error("Erreur sauvegarde pickup")
    else { toast.success("Lieu de prise en charge mis à jour"); fetchBookings() }
    setEditPickup(null)
  }

  const toggleSelect = (id: string) => {
    setSelected((prev) => {
      const next = new Set(prev)
      next.has(id) ? next.delete(id) : next.add(id)
      return next
    })
  }

  const toggleAll = () => {
    if (selected.size === filtered.length) setSelected(new Set())
    else setSelected(new Set(filtered.map((b) => b.id)))
  }

  if (loading) {
    return (
      <div className="flex items-center justify-center py-12">
        <Loader className="h-6 w-6 animate-spin text-muted-foreground" />
      </div>
    )
  }

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Réservations</CardTitle>
          <CardDescription>Gestion des réservations clients</CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          {/* Filters */}
          <div className="flex flex-wrap gap-2">
            {STATUS_FILTERS.map((f) => (
              <Button key={f.value} size="sm" variant={statusFilter === f.value ? "default" : "outline"}
                onClick={() => setStatusFilter(f.value)}>{f.label}</Button>
            ))}
          </div>
          <div className="flex flex-wrap gap-2">
            {FORMULA_FILTERS.map((f) => (
              <Button key={f.value} size="sm" variant={formulaFilter === f.value ? "default" : "outline"}
                onClick={() => setFormulaFilter(f.value)}>{f.label}</Button>
            ))}
          </div>

          {/* Table */}
          <div className="rounded-md border overflow-x-auto">
            <Table>
              <TableHeader>
                <TableRow>
                  {canWrite && <TableHead className="w-8"><Checkbox checked={selected.size === filtered.length && filtered.length > 0} onCheckedChange={toggleAll} /></TableHead>}
                  <TableHead>Réf</TableHead>
                  <TableHead>Client</TableHead>
                  <TableHead>Formule</TableHead>
                  <TableHead>Trajet</TableHead>
                  <TableHead>Date</TableHead>
                  <TableHead>Montant</TableHead>
                  <TableHead>Paiement</TableHead>
                  <TableHead>Statut</TableHead>
                  {canWrite && <TableHead>Actions</TableHead>}
                </TableRow>
              </TableHeader>
              <TableBody>
                {filtered.map((b) => (
                  <TableRow key={b.id}>
                    {canWrite && (
                      <TableCell><Checkbox checked={selected.has(b.id)} onCheckedChange={() => toggleSelect(b.id)} /></TableCell>
                    )}
                    <TableCell className="font-mono text-xs">{b.reference}</TableCell>
                    <TableCell>{b.first_name} {b.last_name}</TableCell>
                    <TableCell>
                      <Badge variant="outline">{b.formula === "privatisation" ? "Privatisation" : "Covoiturage"}</Badge>
                      {b.formula === "privatisation" && (
                        <button onClick={() => openPickupEdit(b)} className="ml-1 inline-flex items-center text-muted-foreground hover:text-foreground">
                          <MapPin className="h-3 w-3" />
                        </button>
                      )}
                    </TableCell>
                    <TableCell className="whitespace-nowrap">{DIRECTION_LABEL[b.direction]}</TableCell>
                    <TableCell className="whitespace-nowrap">{format(new Date(b.trip_date), "dd MMM yyyy", { locale: fr })}</TableCell>
                    <TableCell>{b.amount?.toLocaleString("fr-FR")} F</TableCell>
                    <TableCell><PaymentBadge status={b.status} /></TableCell>
                    <TableCell>
                      <Badge variant={b.status === "confirmed" ? "default" : b.status === "rejected" ? "destructive" : "secondary"}>
                        {b.status === "confirmed" ? "Confirmée" : b.status === "rejected" ? "Rejetée" : b.status === "payment_initiated" ? "Paiement initié" : "En attente"}
                      </Badge>
                    </TableCell>
                    {canWrite && (
                      <TableCell>
                        <div className="flex gap-1">
                          {b.status !== "confirmed" && (
                            <Button size="sm" variant="ghost" disabled={actionLoading === b.id} onClick={() => updateStatus(b.id, "confirmed")}>
                              {actionLoading === b.id ? <Loader className="h-3 w-3 animate-spin" /> : <Check className="h-3 w-3 text-green-600" />}
                            </Button>
                          )}
                          {b.status !== "rejected" && (
                            <Button size="sm" variant="ghost" disabled={actionLoading === b.id} onClick={() => updateStatus(b.id, "rejected")}>
                              {actionLoading === b.id ? <Loader className="h-3 w-3 animate-spin" /> : <X className="h-3 w-3 text-red-600" />}
                            </Button>
                          )}
                        </div>
                      </TableCell>
                    )}
                  </TableRow>
                ))}
                {filtered.length === 0 && (
                  <TableRow><TableCell colSpan={canWrite ? 10 : 8} className="text-center text-muted-foreground py-8">Aucune réservation</TableCell></TableRow>
                )}
              </TableBody>
            </Table>
          </div>

          {/* Bulk Operations */}
          {canWrite && selected.size > 0 && (
            <Card>
              <CardContent className="flex items-center gap-4 py-4">
                <span className="text-sm font-medium">{selected.size} sélectionnée(s)</span>
                <Select value={bulkStatus} onValueChange={setBulkStatus}>
                  <SelectTrigger className="w-48"><SelectValue /></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="confirmed">Confirmer</SelectItem>
                    <SelectItem value="cancelled">Annuler</SelectItem>
                    <SelectItem value="no_show">No-show</SelectItem>
                  </SelectContent>
                </Select>
                <Button size="sm" onClick={handleBulkUpdate} disabled={bulkLoading}>
                  {bulkLoading ? <Loader className="h-4 w-4 animate-spin mr-2" /> : null}
                  Appliquer
                </Button>
              </CardContent>
            </Card>
          )}
        </CardContent>
      </Card>

      {/* Pickup Edit Dialog */}
      <Dialog open={!!editPickup} onOpenChange={(open) => { if (!open) setEditPickup(null) }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Lieu de prise en charge</DialogTitle>
            <DialogDescription>Modifier les informations de pickup pour {editPickup?.reference}</DialogDescription>
          </DialogHeader>
          <div className="space-y-4">
            <div className="space-y-2">
              <Label>Ville</Label>
              <Input value={pickupForm.city} onChange={(e) => setPickupForm((p) => ({ ...p, city: e.target.value }))} placeholder="Ex: Cotonou" />
            </div>
            <div className="space-y-2">
              <Label>Adresse</Label>
              <Input value={pickupForm.address} onChange={(e) => setPickupForm((p) => ({ ...p, address: e.target.value }))} placeholder="Adresse complète" />
            </div>
            <div className="grid grid-cols-2 gap-4">
              <div className="space-y-2">
                <Label>Latitude</Label>
                <Input value={pickupForm.lat} onChange={(e) => setPickupForm((p) => ({ ...p, lat: e.target.value }))} placeholder="6.3703" />
              </div>
              <div className="space-y-2">
                <Label>Longitude</Label>
                <Input value={pickupForm.lng} onChange={(e) => setPickupForm((p) => ({ ...p, lng: e.target.value }))} placeholder="2.3912" />
              </div>
            </div>
            <div className="space-y-2">
              <Label>URL Google Maps</Label>
              <Input value={pickupForm.maps_url} onChange={(e) => setPickupForm((p) => ({ ...p, maps_url: e.target.value }))} placeholder="https://maps.google.com/..." />
            </div>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setEditPickup(null)}>Annuler</Button>
            <Button onClick={savePickup}>Enregistrer</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
