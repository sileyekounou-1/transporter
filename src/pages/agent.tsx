import { useEffect, useState } from "react"
import { Link, useParams } from "react-router-dom"
import { Loader as Loader2, ShieldAlert, Users, TrendingUp, Coins, CheckCircle2 } from "lucide-react"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Badge } from "@/components/ui/badge"
import { supabase } from "@/lib/supabase"
import { useI18n } from "@/lib/i18n"

type Stats = {
  ok: boolean
  error?: string
  agent: { name: string; code: string; commission_pct: number }
  count: number
  confirmed: number
  completed: number
  gross: number
  commission: number
  items: Array<{
    reference: string
    status: string
    amount: number
    trip_date: string
    direction: string
    created_at: string
    commission_amount: number
  }>
}

export default function AgentPortalPage() {
  const { token } = useParams()
  const { t } = useI18n()
  const [stats, setStats] = useState<Stats | null>(null)
  const [loading, setLoading] = useState(true)
  const [invalid, setInvalid] = useState(false)

  useEffect(() => {
    async function load() {
      if (!token) return
      const { data, error } = await supabase.rpc("agent_stats", { p_token: token })
      const res = data as Stats | null
      if (error || !res || !res.ok) {
        setInvalid(true)
      } else {
        setStats(res)
      }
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
        <h1 className="mt-4 text-2xl font-bold">{t("agent.portal.invalid")}</h1>
        <Link to="/" className="mt-6">
          <Button variant="outline">{t("common.back")}</Button>
        </Link>
      </div>
    )
  }

  return (
    <div className="mx-auto w-full max-w-5xl px-4 py-10 sm:px-6">
      <div className="mb-8">
        <h1 className="text-3xl font-extrabold tracking-tight">{t("agent.portal.title")}</h1>
        <p className="text-muted-foreground">
          {stats.agent.name} — {stats.agent.code} · {stats.agent.commission_pct}%
        </p>
      </div>

      <div className="mb-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <StatCard
          icon={<Users className="size-5" />}
          label={t("agent.portal.totalBookings")}
          value={String(stats.count)}
        />
        <StatCard
          icon={<CheckCircle2 className="size-5" />}
          label={t("agent.portal.confirmed")}
          value={`${stats.confirmed} / ${stats.completed}`}
        />
        <StatCard
          icon={<TrendingUp className="size-5" />}
          label={t("agent.portal.totalRevenue")}
          value={formatFcfa(stats.gross)}
        />
        <StatCard
          icon={<Coins className="size-5" />}
          label={t("agent.portal.commissionEarned")}
          value={formatFcfa(stats.commission)}
        />
      </div>

      <Card>
        <CardHeader>
          <CardTitle>{t("agent.portal.recentBookings")}</CardTitle>
        </CardHeader>
        <CardContent>
          {stats.items.length === 0 ? (
            <p className="py-6 text-center text-sm text-muted-foreground">—</p>
          ) : (
            <div className="grid gap-2 text-sm">
              {stats.items.slice(0, 20).map((b) => (
                <div
                  key={b.reference}
                  className="flex items-center justify-between rounded-md border p-3"
                >
                  <div>
                    <div className="font-mono text-xs">{b.reference}</div>
                    <div className="text-xs text-muted-foreground">
                      {b.trip_date} — {b.direction}
                    </div>
                  </div>
                  <div className="text-right">
                    <div className="font-semibold">{formatFcfa(b.amount)}</div>
                    <div className="flex items-center justify-end gap-2">
                      <span className="text-xs text-primary">
                        +{formatFcfa(b.commission_amount || 0)}
                      </span>
                      <Badge variant={b.status === "completed" ? "default" : "secondary"}>
                        {b.status}
                      </Badge>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>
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
