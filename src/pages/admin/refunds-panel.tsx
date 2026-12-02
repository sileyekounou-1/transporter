import { useCallback, useEffect, useState } from "react"
import { supabase } from "@/lib/supabase"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Badge } from "@/components/ui/badge"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Textarea } from "@/components/ui/textarea"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { AlertTriangle, Loader, RefreshCw, Undo2 } from "lucide-react"
import { toast } from "sonner"
import { format } from "date-fns"
import { fr } from "date-fns/locale"

type RefundStatus = "pending" | "refunded" | "rebooked" | "rejected"
type Resolution = Exclude<RefundStatus, "pending">

interface RefundRow {
  id: string
  amount: number
  currency: string
  reason: string
  status: RefundStatus
  provider_reference: string | null
  admin_note: string | null
  created_at: string
  resolved_at: string | null
  bookings: {
    reference: string
    first_name: string
    last_name: string
    whatsapp: string
    trip_date: string
  } | null
}

const REASON_LABELS: Record<string, string> = {
  trip_full: "Départ complet au moment du paiement",
  vehicle_taken: "Véhicule déjà réservé",
  amount_short: "Montant reçu insuffisant",
  booking_cancelled: "Réservation annulée",
  booking_expired: "Réservation expirée",
  not_payable: "Réservation non payable",
}

const STATUS_LABELS: Record<RefundStatus, string> = {
  pending: "À traiter",
  refunded: "Remboursé",
  rebooked: "Client replacé",
  rejected: "Refusé",
}

const RESOLUTION_TITLES: Record<Resolution, string> = {
  refunded: "Confirmer le remboursement",
  rebooked: "Client replacé sur un autre départ",
  rejected: "Refuser la demande",
}

const ERROR_LABELS: Record<string, string> = {
  forbidden: "Action réservée aux administrateurs",
  provider_ref_required: "La référence KKiaPay du remboursement est obligatoire",
  already_resolved: "Cette demande a déjà été traitée",
  not_found: "Demande introuvable",
  invalid_status: "Action non autorisée",
}

export function RefundsPanel({ canWrite }: { canWrite: boolean }) {
  const [rows, setRows] = useState<RefundRow[]>([])
  const [loading, setLoading] = useState(true)
  const [loadError, setLoadError] = useState(false)
  const [action, setAction] = useState<{ row: RefundRow; status: Resolution } | null>(null)
  const [providerRef, setProviderRef] = useState("")
  const [note, setNote] = useState("")
  const [saving, setSaving] = useState(false)

  const fetchRows = useCallback(async () => {
    setLoading(true)
    setLoadError(false)
    const { data, error } = await supabase
      .from("refund_requests")
      .select("id, amount, currency, reason, status, provider_reference, admin_note, created_at, resolved_at, bookings(reference, first_name, last_name, whatsapp, trip_date)")
      .is("deleted_at", null)
      .order("created_at", { ascending: false })
      .limit(200)
    if (error) {
      setLoadError(true)
      setRows([])
    } else {
      setRows((data ?? []) as unknown as RefundRow[])
    }
    setLoading(false)
  }, [])

  useEffect(() => { fetchRows() }, [fetchRows])

  const openAction = (row: RefundRow, status: Resolution) => {
    setAction({ row, status })
    setProviderRef("")
    setNote("")
  }

  const submit = async () => {
    if (!action) return
    if (action.status === "refunded" && !providerRef.trim()) {
      toast.error(ERROR_LABELS.provider_ref_required)
      return
    }
    setSaving(true)
    const { data, error } = await supabase.rpc("admin_resolve_refund", {
      p_id: action.row.id,
      p_status: action.status,
      p_note: note.trim(),
      p_provider_ref: providerRef.trim(),
    })
    setSaving(false)
    const res = data as { ok?: boolean; error?: string } | null
    if (error || !res?.ok) {
      toast.error(ERROR_LABELS[res?.error ?? ""] ?? "Erreur lors de l'enregistrement")
      return
    }
    toast.success(STATUS_LABELS[action.status])
    setAction(null)
    fetchRows()
  }

  const pendingCount = rows.filter((r) => r.status === "pending").length

  return (
    <div className="flex flex-col gap-6">
      {pendingCount > 0 && (
        <Alert variant="destructive">
          <AlertTriangle />
          <AlertTitle>{pendingCount} remboursement(s) à valider</AlertTitle>
          <AlertDescription>
            Ces clients ont payé sans pouvoir obtenir de billet. Effectuez le remboursement dans KKiaPay, puis confirmez-le ici.
          </AlertDescription>
        </Alert>
      )}

      <Card>
        <CardHeader className="flex flex-row items-start justify-between gap-4">
          <div className="flex flex-col gap-1.5">
            <CardTitle className="flex items-center gap-2"><Undo2 className="size-5" />Remboursements</CardTitle>
            <CardDescription>Paiements reçus sans place disponible ou avec un montant incorrect.</CardDescription>
          </div>
          <Button variant="outline" size="sm" onClick={fetchRows} disabled={loading} aria-label="Actualiser la liste">
            <RefreshCw className={loading ? "animate-spin" : ""} />
            Actualiser
          </Button>
        </CardHeader>
        <CardContent>
          {loading ? (
            <div className="flex justify-center py-10">
              <Loader className="size-5 animate-spin text-muted-foreground" />
            </div>
          ) : loadError ? (
            <div className="flex flex-col items-center gap-3 py-10 text-sm text-muted-foreground">
              Impossible de charger les demandes.
              <Button variant="outline" size="sm" onClick={fetchRows}>Réessayer</Button>
            </div>
          ) : rows.length === 0 ? (
            <p className="py-10 text-center text-sm text-muted-foreground">Aucune demande de remboursement.</p>
          ) : (
            <div className="overflow-x-auto">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Date</TableHead>
                    <TableHead>Client</TableHead>
                    <TableHead>Réservation</TableHead>
                    <TableHead>Montant</TableHead>
                    <TableHead>Motif</TableHead>
                    <TableHead>Statut</TableHead>
                    <TableHead className="text-right">Actions</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {rows.map((r) => (
                    <TableRow key={r.id}>
                      <TableCell className="whitespace-nowrap text-xs text-muted-foreground">
                        {format(new Date(r.created_at), "dd MMM yyyy HH:mm", { locale: fr })}
                      </TableCell>
                      <TableCell>
                        <div className="font-medium">{r.bookings ? `${r.bookings.first_name} ${r.bookings.last_name}` : "-"}</div>
                        <div className="text-xs text-muted-foreground">{r.bookings?.whatsapp ?? ""}</div>
                      </TableCell>
                      <TableCell>
                        <div className="font-mono text-xs">{r.bookings?.reference ?? "-"}</div>
                        {r.bookings?.trip_date && (
                          <div className="text-xs text-muted-foreground">
                            {format(new Date(r.bookings.trip_date), "dd MMM yyyy", { locale: fr })}
                          </div>
                        )}
                      </TableCell>
                      <TableCell className="whitespace-nowrap font-medium">
                        {r.amount.toLocaleString("fr-FR")} {r.currency}
                      </TableCell>
                      <TableCell className="text-sm">{REASON_LABELS[r.reason] ?? r.reason}</TableCell>
                      <TableCell>
                        <Badge variant={r.status === "pending" ? "destructive" : r.status === "rejected" ? "outline" : "secondary"}>
                          {STATUS_LABELS[r.status]}
                        </Badge>
                        {r.provider_reference && (
                          <div className="mt-1 font-mono text-xs text-muted-foreground">{r.provider_reference}</div>
                        )}
                      </TableCell>
                      <TableCell className="text-right">
                        {r.status === "pending" && canWrite ? (
                          <div className="flex justify-end gap-2">
                            <Button size="sm" onClick={() => openAction(r, "refunded")}>Remboursé</Button>
                            <Button size="sm" variant="secondary" onClick={() => openAction(r, "rebooked")}>Client replacé</Button>
                            <Button size="sm" variant="ghost" onClick={() => openAction(r, "rejected")}>Refuser</Button>
                          </div>
                        ) : (
                          <span className="text-xs text-muted-foreground">{r.admin_note || ""}</span>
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

      <Dialog open={!!action} onOpenChange={(open) => { if (!open && !saving) setAction(null) }}>
        <DialogContent>
          {action && (
            <>
              <DialogHeader>
                <DialogTitle>{RESOLUTION_TITLES[action.status]}</DialogTitle>
                <DialogDescription>
                  {action.row.bookings?.reference ?? ""} - {action.row.amount.toLocaleString("fr-FR")} {action.row.currency}
                </DialogDescription>
              </DialogHeader>
              <div className="flex flex-col gap-4">
                {action.status === "refunded" && (
                  <div className="flex flex-col gap-2">
                    <Label htmlFor="refund-provider-ref">Référence du remboursement KKiaPay</Label>
                    <Input
                      id="refund-provider-ref"
                      value={providerRef}
                      maxLength={120}
                      onChange={(e) => setProviderRef(e.target.value)}
                      required
                    />
                  </div>
                )}
                <div className="flex flex-col gap-2">
                  <Label htmlFor="refund-note">Note interne</Label>
                  <Textarea id="refund-note" value={note} maxLength={1000} onChange={(e) => setNote(e.target.value)} />
                </div>
              </div>
              <DialogFooter>
                <Button variant="outline" onClick={() => setAction(null)} disabled={saving}>Annuler</Button>
                <Button onClick={submit} disabled={saving} variant={action.status === "rejected" ? "destructive" : "default"}>
                  {saving && <Loader className="animate-spin" />}
                  Confirmer
                </Button>
              </DialogFooter>
            </>
          )}
        </DialogContent>
      </Dialog>
    </div>
  )
}
