import { useCallback, useEffect, useState } from "react"
import { toast } from "sonner"
import { format, subDays } from "date-fns"
import { Loader as Loader2, FileText, MessageSquareWarning, ChartBar as BarChart3, Play } from "lucide-react"
import {
  Bar,
  BarChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import { Badge } from "@/components/ui/badge"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Textarea } from "@/components/ui/textarea"
import { supabase } from "@/lib/supabase"

function formatFcfa(n: number): string {
  const v = Math.round(n || 0)
  return `${v.toString().replace(/\B(?=(\d{3})+(?!\d))/g, " ")} FCFA`
}

type RevenueBreakdown = {
  by_formula: Record<string, number> | null
  by_direction: Record<string, number> | null
  by_day: Array<{ day: string; total: number }> | null
}

export function RevenueBreakdownPanel() {
  const [from, setFrom] = useState(format(subDays(new Date(), 30), "yyyy-MM-dd"))
  const [to, setTo] = useState(format(new Date(), "yyyy-MM-dd"))
  const [data, setData] = useState<RevenueBreakdown | null>(null)
  const [loading, setLoading] = useState(false)

  const load = useCallback(async () => {
    setLoading(true)
    const { data: res, error } = await supabase.rpc("admin_revenue_breakdown", {
      p_from: from,
      p_to: to,
    })
    setLoading(false)
    if (error) {
      toast.error(error.message)
      return
    }
    setData(res as RevenueBreakdown)
  }, [from, to])

  useEffect(() => {
    load()
  }, [load])

  const byFormula = Object.entries(data?.by_formula ?? {}).map(([k, v]) => ({
    name: k,
    total: Number(v) || 0,
  }))
  const byDirection = Object.entries(data?.by_direction ?? {}).map(([k, v]) => ({
    name: k,
    total: Number(v) || 0,
  }))
  const byDay = (data?.by_day ?? []).map((d) => ({
    ...d,
    day: d.day?.slice(5),
  }))

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2">
          <BarChart3 className="size-5 text-primary" /> Analyse revenus
        </CardTitle>
        <CardDescription>Répartition par formule, direction et jour.</CardDescription>
      </CardHeader>
      <CardContent className="grid gap-4">
        <div className="flex flex-wrap items-end gap-3">
          <FormField>
            <Label>Du</Label>
            <Input type="date" value={from} onChange={(e) => setFrom(e.target.value)} />
          </FormField>
          <FormField>
            <Label>Au</Label>
            <Input type="date" value={to} onChange={(e) => setTo(e.target.value)} />
          </FormField>
          <Button onClick={load} disabled={loading}>
            {loading ? <Loader2 className="mr-2 size-4 animate-spin" /> : null}
            Actualiser
          </Button>
        </div>

        {data && (
          <div className="grid gap-6 md:grid-cols-2">
            <ChartCard title="Par formule" data={byFormula} />
            <ChartCard title="Par direction" data={byDirection} />
            <div className="md:col-span-2">
              <ChartCard title="Par jour" data={byDay} xKey="day" />
            </div>
          </div>
        )}
      </CardContent>
    </Card>
  )
}

function ChartCard({
  title,
  data,
  xKey = "name",
}: {
  title: string
  data: Array<Record<string, string | number>>
  xKey?: string
}) {
  if (data.length === 0) {
    return (
      <div className="rounded-lg border p-6 text-center text-sm text-muted-foreground">
        {title} — aucune donnée
      </div>
    )
  }
  return (
    <div className="rounded-lg border p-4">
      <div className="mb-2 text-sm font-semibold">{title}</div>
      <div className="h-64 w-full">
        <ResponsiveContainer width="100%" height="100%">
          <BarChart data={data}>
            <CartesianGrid strokeDasharray="3 3" />
            <XAxis dataKey={xKey} />
            <YAxis />
            <Tooltip formatter={(v) => formatFcfa(Number(v ?? 0))} />
            <Bar dataKey="total" fill="var(--primary)" />
          </BarChart>
        </ResponsiveContainer>
      </div>
    </div>
  )
}

type ComplianceReport = {
  period_start: string
  period_end: string
  bookings_total: number
  bookings_confirmed: number
  incidents: number
  audit_events: number
  revenue: number
  ratings_pending_moderation: number
  yellow_card_missing: number
}

export function CompliancePanel() {
  const [from, setFrom] = useState(format(subDays(new Date(), 30), "yyyy-MM-dd"))
  const [to, setTo] = useState(format(new Date(), "yyyy-MM-dd"))
  const [report, setReport] = useState<ComplianceReport | null>(null)
  const [loading, setLoading] = useState(false)

  async function generate() {
    setLoading(true)
    const { data, error } = await supabase.rpc("admin_compliance_report", {
      p_from: from,
      p_to: to,
    })
    setLoading(false)
    if (error) {
      toast.error(error.message)
      return
    }
    setReport(data as ComplianceReport)
    toast.success("Rapport généré.")
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2">
          <FileText className="size-5 text-primary" /> Rapport de conformité
        </CardTitle>
        <CardDescription>Synthèse d'activité sur une période.</CardDescription>
      </CardHeader>
      <CardContent className="grid gap-4">
        <div className="flex flex-wrap items-end gap-3">
          <FormField>
            <Label>Du</Label>
            <Input type="date" value={from} onChange={(e) => setFrom(e.target.value)} />
          </FormField>
          <FormField>
            <Label>Au</Label>
            <Input type="date" value={to} onChange={(e) => setTo(e.target.value)} />
          </FormField>
          <Button onClick={generate} disabled={loading}>
            {loading && <Loader2 className="mr-2 size-4 animate-spin" />}
            <Play className="mr-2 size-4" /> Générer
          </Button>
        </div>
        {report && (
          <div className="grid gap-3 sm:grid-cols-2">
            <ReportRow label="Réservations totales" value={String(report.bookings_total)} />
            <ReportRow
              label="Confirmées / Terminées"
              value={String(report.bookings_confirmed)}
            />
            <ReportRow label="Chiffre d'affaires" value={formatFcfa(report.revenue)} />
            <ReportRow label="Incidents" value={String(report.incidents)} />
            <ReportRow label="Événements d'audit" value={String(report.audit_events)} />
            <ReportRow
              label="Avis en attente de modération"
              value={String(report.ratings_pending_moderation)}
            />
            <ReportRow
              label="Carte jaune manquante"
              value={String(report.yellow_card_missing)}
            />
          </div>
        )}
      </CardContent>
    </Card>
  )
}

function ReportRow({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex items-center justify-between rounded-md border p-3 text-sm">
      <span className="text-muted-foreground">{label}</span>
      <span className="font-semibold">{value}</span>
    </div>
  )
}

type ModerationReview = {
  id: string
  driver_rating: number | null
  service_rating: number | null
  comment: string | null
  created_at: string
  moderation_status: string
  flag_count: number
  booking_id: string
}

export function RatingsModerationPanel() {
  const [rows, setRows] = useState<ModerationReview[]>([])
  const [loading, setLoading] = useState(true)
  const [status, setStatus] = useState<string>("pending")
  const [responding, setResponding] = useState<string | null>(null)
  const [responseText, setResponseText] = useState("")

  const load = useCallback(async () => {
    setLoading(true)
    const { data, error } = await supabase
      .from("ratings")
      .select(
        "id, driver_rating, service_rating, comment, created_at, moderation_status, flag_count, booking_id"
      )
      .eq("moderation_status", status)
      .order("created_at", { ascending: false })
      .limit(100)
    setLoading(false)
    if (error) {
      toast.error(error.message)
      return
    }
    setRows((data as ModerationReview[]) || [])
  }, [status])

  useEffect(() => {
    load()
  }, [load])

  async function moderate(id: string, s: string) {
    const { data, error } = await supabase.rpc("moderate_review", {
      p_rating_id: id,
      p_status: s,
    })
    const res = data as { ok: boolean; error?: string } | null
    if (error || !res?.ok) {
      toast.error(res?.error || error?.message || "Erreur")
      return
    }
    toast.success("OK")
    await load()
  }

  async function respond(ratingId: string) {
    if (!responseText.trim()) return
    const { error } = await supabase.from("review_responses").insert({
      rating_id: ratingId,
      body: responseText.trim(),
    })
    if (error) {
      toast.error(error.message)
      return
    }
    toast.success("Réponse envoyée.")
    setResponding(null)
    setResponseText("")
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2">
          <MessageSquareWarning className="size-5 text-primary" /> Modération des avis
        </CardTitle>
        <CardDescription>Approuver, rejeter ou répondre aux avis clients.</CardDescription>
      </CardHeader>
      <CardContent className="grid gap-3">
        <FormField>
          <Label>Statut</Label>
          <Select value={status} onValueChange={setStatus}>
            <SelectTrigger className="w-full sm:w-48">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="pending">pending</SelectItem>
              <SelectItem value="approved">approved</SelectItem>
              <SelectItem value="rejected">rejected</SelectItem>
              <SelectItem value="flagged">flagged</SelectItem>
            </SelectContent>
          </Select>
        </FormField>
        {loading ? (
          <div className="flex items-center justify-center py-10">
            <Loader2 className="size-5 animate-spin text-primary" />
          </div>
        ) : rows.length === 0 ? (
          <p className="py-6 text-center text-sm text-muted-foreground">Aucun avis.</p>
        ) : (
          rows.map((r) => (
            <div key={r.id} className="grid gap-2 rounded-md border p-3">
              <div className="flex items-center justify-between text-xs text-muted-foreground">
                <span>{new Date(r.created_at).toLocaleString()}</span>
                <span className="flex items-center gap-2">
                  <Badge variant="outline">chauffeur {r.driver_rating ?? "—"}/5</Badge>
                  <Badge variant="outline">service {r.service_rating ?? "—"}/5</Badge>
                  {r.flag_count > 0 && (
                    <Badge variant="destructive">{r.flag_count} signalement(s)</Badge>
                  )}
                </span>
              </div>
              {r.comment && <p className="text-sm">{r.comment}</p>}
              <div className="flex flex-wrap gap-2">
                <Button size="sm" onClick={() => moderate(r.id, "approved")}>
                  Approuver
                </Button>
                <Button size="sm" variant="outline" onClick={() => moderate(r.id, "rejected")}>
                  Rejeter
                </Button>
                <Button size="sm" variant="outline" onClick={() => moderate(r.id, "flagged")}>
                  Signaler
                </Button>
                <Button
                  size="sm"
                  variant="ghost"
                  onClick={() => {
                    setResponding(responding === r.id ? null : r.id)
                    setResponseText("")
                  }}
                >
                  Répondre
                </Button>
              </div>
              {responding === r.id && (
                <div className="grid gap-2">
                  <Textarea
                    value={responseText}
                    onChange={(e) => setResponseText(e.target.value)}
                    placeholder="Réponse publique"
                  />
                  <div className="flex justify-end">
                    <Button size="sm" onClick={() => respond(r.id)} disabled={!responseText.trim()}>
                      Envoyer
                    </Button>
                  </div>
                </div>
              )}
            </div>
          ))
        )}
      </CardContent>
    </Card>
  )
}
