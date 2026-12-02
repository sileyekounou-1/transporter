import { useEffect, useState, useCallback } from "react"
import { supabase } from "@/lib/supabase"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Badge } from "@/components/ui/badge"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Loader, Plus, Ban, Ticket } from "lucide-react"
import { toast } from "sonner"

interface Coupon {
  id: string; code: string; type: string; value: number
  client_whatsapp: string | null; max_uses: number; uses: number
  status: string; expires_at: string | null; description: string | null
}

const TYPE_LABELS: Record<string, string> = { percentage: "Pourcentage", fixed: "Montant fixe", free_trip: "Voyage gratuit" }

function formatType(type: string, value: number) {
  if (type === "percentage") return `${value}%`
  if (type === "fixed") return `${value} FCFA`
  return "Gratuit"
}

export function CouponsPanel() {
  const [coupons, setCoupons] = useState<Coupon[]>([])
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)
  const [form, setForm] = useState({ code: "", type: "percentage", value: "", client_whatsapp: "", max_uses: "1", expires_at: "", description: "" })

  const fetchCoupons = useCallback(async () => {
    setLoading(true)
    const { data, error } = await supabase
      .from("coupons")
      .select("id, code, type, value, client_whatsapp, max_uses, uses, status, expires_at, description")
      .order("created_at", { ascending: false })
    if (error) toast.error("Erreur chargement coupons")
    else setCoupons(data ?? [])
    setLoading(false)
  }, [])

  useEffect(() => { fetchCoupons() }, [fetchCoupons])

  const handleCancel = async (id: string) => {
    const { error } = await supabase.from("coupons").update({ status: "cancelled" }).eq("id", id)
    if (error) toast.error("Erreur annulation")
    else { toast.success("Coupon annulé"); fetchCoupons() }
  }

  const handleCreate = async () => {
    if (!form.code || !form.type) { toast.error("Code et type requis"); return }
    setSaving(true)
    const payload = {
      code: form.code.toUpperCase(),
      type: form.type,
      value: form.type === "free_trip" ? 0 : Number(form.value),
      client_whatsapp: form.client_whatsapp || null,
      max_uses: Number(form.max_uses) || 1,
      expires_at: form.expires_at || null,
      description: form.description || null,
    }
    const { error } = await supabase.from("coupons").insert(payload)
    if (error) toast.error("Erreur création coupon")
    else {
      toast.success("Coupon créé")
      setForm({ code: "", type: "percentage", value: "", client_whatsapp: "", max_uses: "1", expires_at: "", description: "" })
      fetchCoupons()
    }
    setSaving(false)
  }

  return (
    <div className="grid gap-6 lg:grid-cols-[1fr_320px]">
      <Card>
        <CardHeader>
          <CardTitle className="flex items-center gap-2"><Ticket className="size-5" />Coupons</CardTitle>
        </CardHeader>
        <CardContent>
          {loading ? (
            <div className="flex justify-center py-8"><Loader className="size-5 animate-spin text-muted-foreground" /></div>
          ) : (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Code</TableHead>
                  <TableHead>Type</TableHead>
                  <TableHead>Valeur</TableHead>
                  <TableHead>Utilisations</TableHead>
                  <TableHead>Statut</TableHead>
                  <TableHead>Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {coupons.map((c) => (
                  <TableRow key={c.id}>
                    <TableCell className="font-mono font-medium">{c.code}</TableCell>
                    <TableCell>{TYPE_LABELS[c.type] ?? c.type}</TableCell>
                    <TableCell>{formatType(c.type, c.value)}</TableCell>
                    <TableCell>{c.uses}/{c.max_uses}</TableCell>
                    <TableCell>
                      <Badge variant={c.status === "active" ? "default" : "secondary"}>{c.status}</Badge>
                    </TableCell>
                    <TableCell>
                      {c.status === "active" && (
                        <Button variant="ghost" size="sm" onClick={() => handleCancel(c.id)}>
                          <Ban className="size-4 mr-1" />Annuler
                        </Button>
                      )}
                    </TableCell>
                  </TableRow>
                ))}
                {coupons.length === 0 && (
                  <TableRow><TableCell colSpan={6} className="text-center text-muted-foreground py-8">Aucun coupon</TableCell></TableRow>
                )}
              </TableBody>
            </Table>
          )}
        </CardContent>
      </Card>

      <Card className="h-fit">
        <CardHeader><CardTitle className="text-base">Nouveau coupon</CardTitle></CardHeader>
        <CardContent className="space-y-3">
          <div><Label>Code</Label><Input value={form.code} onChange={(e) => setForm({ ...form, code: e.target.value.toUpperCase() })} placeholder="EX: PROMO10" /></div>
          <div>
            <Label>Type</Label>
            <Select value={form.type} onValueChange={(v) => setForm({ ...form, type: v, value: v === "free_trip" ? "" : form.value })}>
              <SelectTrigger className="w-full"><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem value="percentage">Pourcentage</SelectItem>
                <SelectItem value="fixed">Montant fixe</SelectItem>
                <SelectItem value="free_trip">Voyage gratuit</SelectItem>
              </SelectContent>
            </Select>
          </div>
          <div>
            <Label>Valeur</Label>
            <Input type="number" value={form.value} onChange={(e) => setForm({ ...form, value: e.target.value })} disabled={form.type === "free_trip"} placeholder={form.type === "percentage" ? "10" : "5000"} />
          </div>
          <div><Label>WhatsApp client (optionnel)</Label><Input value={form.client_whatsapp} onChange={(e) => setForm({ ...form, client_whatsapp: e.target.value })} placeholder="+229..." /></div>
          <div><Label>Utilisations max</Label><Input type="number" value={form.max_uses} onChange={(e) => setForm({ ...form, max_uses: e.target.value })} /></div>
          <div><Label>Expiration</Label><Input type="date" value={form.expires_at} onChange={(e) => setForm({ ...form, expires_at: e.target.value })} /></div>
          <div><Label>Description</Label><Input value={form.description} onChange={(e) => setForm({ ...form, description: e.target.value })} placeholder="Note interne..." /></div>
          <Button className="w-full" onClick={handleCreate} disabled={saving}>
            {saving ? <Loader className="size-4 animate-spin mr-2" /> : <Plus className="size-4 mr-2" />}Créer le coupon
          </Button>
        </CardContent>
      </Card>
    </div>
  )
}
