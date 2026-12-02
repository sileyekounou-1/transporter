import { useEffect, useState } from "react"
import { Link, useParams } from "react-router-dom"
import { toast } from "sonner"
import { Loader as Loader2, ShieldAlert, Users, Coins, FileText, Upload } from "lucide-react"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import { Badge } from "@/components/ui/badge"
import { supabase } from "@/lib/supabase"
import { useI18n } from "@/lib/i18n"

type Stats = {
  ok: boolean
  error?: string
  partner: { name: string; city: string; commission_pct: number }
  count: number
  gross: number
  commission: number
  payouts: Array<{
    period_start: string
    period_end: string
    commission_amount: number
    status: string
    paid_at: string | null
  }>
  documents: Array<{
    kind: string
    label: string
    url: string
    expires_at: string | null
  }>
}

export default function PartnerPortalPage() {
  const { token } = useParams()
  const { t } = useI18n()
  const [stats, setStats] = useState<Stats | null>(null)
  const [loading, setLoading] = useState(true)
  const [invalid, setInvalid] = useState(false)

  async function reload() {
    if (!token) return
    const { data, error } = await supabase.rpc("partner_stats", { p_token: token })
    const res = data as Stats | null
    if (error || !res || !res.ok) {
      setInvalid(true)
      return
    }
    setStats(res)
  }

  useEffect(() => {
    async function load() {
      if (!token) return
      await reload()
      setLoading(false)
    }
    load()

  }, [token])

  if (loading) {
    return (
      <div className="flex min-h-svh items-center justify-center">
        <Loader2 className="size-6 animate-spin text-primary" />
      </div>
    )
  }

  if (invalid || !stats) {
    return (
      <div className="flex min-h-svh flex-col items-center justify-center px-6 text-center">
        <ShieldAlert className="size-12 text-destructive" />
        <h1 className="mt-4 text-2xl font-bold">{t("partner.portal.invalid")}</h1>
        <Link to="/" className="mt-6">
          <Button variant="outline">{t("common.back")}</Button>
        </Link>
      </div>
    )
  }

  const pending = stats.payouts
    .filter((p) => p.status !== "paid")
    .reduce((s, p) => s + (p.commission_amount || 0), 0)
  const paid = stats.payouts
    .filter((p) => p.status === "paid")
    .reduce((s, p) => s + (p.commission_amount || 0), 0)

  return (
    <div className="mx-auto w-full max-w-5xl px-4 py-10 sm:px-6">
      <div className="mb-8">
        <h1 className="text-3xl font-extrabold tracking-tight">{t("partner.portal.title")}</h1>
        <p className="text-muted-foreground">
          {stats.partner.name} — {stats.partner.city} · {stats.partner.commission_pct}%
        </p>
      </div>

      <div className="mb-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <StatCard
          icon={<Users className="size-5" />}
          label={t("partner.portal.referrals")}
          value={String(stats.count)}
        />
        <StatCard
          icon={<Coins className="size-5" />}
          label={t("partner.portal.earnings")}
          value={formatFcfa(stats.commission)}
        />
        <StatCard
          icon={<Coins className="size-5" />}
          label={t("partner.portal.pending")}
          value={formatFcfa(pending)}
        />
        <StatCard
          icon={<Coins className="size-5" />}
          label={t("partner.portal.paid")}
          value={formatFcfa(paid)}
        />
      </div>

      <Tabs defaultValue="payouts">
        <TabsList>
          <TabsTrigger value="payouts">{t("partner.portal.payouts")}</TabsTrigger>
          <TabsTrigger value="documents">{t("partner.portal.documents")}</TabsTrigger>
        </TabsList>
        <TabsContent value="payouts" className="mt-4">
          <Card>
            <CardHeader>
              <CardTitle>{t("partner.portal.payouts")}</CardTitle>
            </CardHeader>
            <CardContent className="grid gap-2">
              {stats.payouts.length === 0 && (
                <p className="py-6 text-center text-sm text-muted-foreground">—</p>
              )}
              {stats.payouts.map((p, i) => (
                <div
                  key={`${p.period_start}-${p.period_end}-${i}`}
                  className="flex items-center justify-between rounded-md border p-3 text-sm"
                >
                  <div>
                    <div className="font-semibold">{formatFcfa(p.commission_amount)}</div>
                    <div className="text-xs text-muted-foreground">
                      {p.period_start} → {p.period_end}
                    </div>
                  </div>
                  <Badge variant={p.status === "paid" ? "default" : "secondary"}>{p.status}</Badge>
                </div>
              ))}
            </CardContent>
          </Card>
        </TabsContent>
        <TabsContent value="documents" className="mt-4">
          <Card>
            <CardHeader>
              <CardTitle>{t("partner.portal.documents")}</CardTitle>
            </CardHeader>
            <CardContent className="grid gap-3">
              <UploadDoc token={token!} onUpload={reload} t={t} />
              {stats.documents.length === 0 && (
                <p className="py-2 text-center text-xs text-muted-foreground">—</p>
              )}
              {stats.documents.map((d, i) => (
                <div key={`${d.url}-${i}`} className="flex items-center gap-3 rounded-md border p-3 text-sm">
                  <FileText className="size-4 text-primary" />
                  <div className="flex-1">
                    <div className="font-medium">{d.label || d.kind}</div>
                    <div className="text-xs text-muted-foreground">{d.kind}</div>
                  </div>
                </div>
              ))}
            </CardContent>
          </Card>
        </TabsContent>
      </Tabs>
    </div>
  )
}

function UploadDoc({
  token,
  onUpload,
  t,
}: {
  token: string
  onUpload: () => Promise<void>
  t: (k: string) => string
}) {
  const [label, setLabel] = useState("")
  const [kind, setKind] = useState("other")
  const [file, setFile] = useState<File | null>(null)
  const [sending, setSending] = useState(false)

  async function submit() {
    if (!file || !label.trim()) return
    setSending(true)
    const ext = file.name.split(".").pop() || "bin"
    const path = `${token}/${Date.now()}.${ext}`
    const { error: upErr } = await supabase.storage
      .from("partner-docs")
      .upload(path, file, { contentType: file.type })
    if (upErr) {
      toast.error(t("partner.portal.uploadErr"))
      setSending(false)
      return
    }
    const { data, error } = await supabase.rpc("partner_upload_doc", {
      p_token: token,
      p_label: label.trim(),
      p_kind: kind.trim() || "other",
      p_url: path,
    })
    setSending(false)
    const res = data as { ok: boolean; error?: string } | null
    if (error || !res?.ok) {
      toast.error(t("partner.portal.saveErr"))
      return
    }
    toast.success(t("partner.portal.uploadOk"))
    setLabel("")
    setKind("other")
    setFile(null)
    await onUpload()
  }

  return (
    <div className="grid gap-2 rounded-lg border p-3">
      <FormField>
        <Label>{t("partner.portal.docLabel")}</Label>
        <Input value={label} onChange={(e) => setLabel(e.target.value)} />
      </FormField>
      <FormField>
        <Label>{t("partner.portal.docKind")}</Label>
        <Input value={kind} onChange={(e) => setKind(e.target.value)} />
      </FormField>
      <FormField>
        <Label>{t("partner.portal.docFile")}</Label>
        <Input
          type="file"
          accept="image/*,application/pdf"
          onChange={(e) => setFile(e.target.files?.[0] ?? null)}
        />
      </FormField>
      <Button onClick={submit} disabled={sending || !file || !label.trim()}>
        {sending ? (
          <Loader2 className="mr-2 size-4 animate-spin" />
        ) : (
          <Upload className="mr-2 size-4" />
        )}
        {t("partner.portal.uploadDoc")}
      </Button>
    </div>
  )
}

function StatCard({
  icon,
  label,
  value,
}: {
  icon: React.ReactNode
  label: string
  value: string
}) {
  return (
    <Card>
      <CardContent className="flex items-center gap-3 p-5">
        <div className="flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary">
          {icon}
        </div>
        <div>
          <div className="text-xs text-muted-foreground">{label}</div>
          <div className="font-display text-xl font-bold">{value}</div>
        </div>
      </CardContent>
    </Card>
  )
}

function formatFcfa(n: number): string {
  const v = Math.round(n || 0)
  return `${v.toString().replace(/\B(?=(\d{3})+(?!\d))/g, " ")} FCFA`
}
