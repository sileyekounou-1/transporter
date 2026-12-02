import { useCallback, useEffect, useState } from "react"
import { toast } from "sonner"
import {
  LayoutDashboard,
  Loader as Loader2,
  LogOut,
  ShieldAlert,
  Shield,
  Receipt,
  Car,
  Users,
  Ticket,
  TriangleAlert,
  Star,
  Settings,
  ChevronDown,
  MapPin,
  ChartBar as BarChart3,
  CalendarDays,
  Undo2,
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
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
  DropdownMenuSeparator,
  DropdownMenuLabel,
} from "@/components/ui/dropdown-menu"
import { supabase } from "@/lib/supabase"
import {
  evaluatePassword,
  isPasswordBreached,
  rateLimitHit,
  recordLoginAttempt,
  recordPasswordHash,
  registerAdminSession,
  revokeAdminSession,
  touchAdminSession,
} from "@/lib/security"
import { can, fetchAdminRole, type Role } from "@/lib/permissions"
import { useIdleTimeout } from "@/hooks/use-idle-timeout"
import { PasswordPolicyHint } from "./admin-panels"
import { DashboardPanel } from "./admin/dashboard-panel"
import { SettingsPanel } from "./admin/settings-panel"
import { BookingsPanel } from "./admin/bookings-panel"
import { VehiclesPanel } from "./admin/vehicles-panel"
import { DriversPanel } from "./admin/drivers-panel"
import { DispatchPanel } from "./dispatch-panel"
import { CouponsPanel } from "./admin/coupons-panel"
import { IncidentsPanel, SessionsPanel } from "./admin-panels"
import {
  RevenueBreakdownPanel,
  CompliancePanel,
  RatingsModerationPanel,
} from "./admin-v2-panels"
import { ServiceDaysPanel } from "./admin/service-days-panel"
import { RefundsPanel } from "./admin/refunds-panel"

export default function AdminPage() {
  const [session, setSession] = useState<{ email?: string; userId?: string } | null>(null)
  const [authLoading, setAuthLoading] = useState(true)
  const [email, setEmail] = useState("")
  const [password, setPassword] = useState("")
  const [signing, setSigning] = useState(false)

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => {
      setSession(
        data.session
          ? { email: data.session.user.email, userId: data.session.user.id }
          : null
      )
      setAuthLoading(false)
    })
    const { data: sub } = supabase.auth.onAuthStateChange((_event, s) => {
      setSession(s ? { email: s.user.email, userId: s.user.id } : null)
    })
    return () => sub.subscription.unsubscribe()
  }, [])

  async function handleSignIn(e: React.FormEvent) {
    e.preventDefault()
    if (!email) return
    setSigning(true)
    const rl = await rateLimitHit("login", email.toLowerCase(), 5, 300)
    if (!rl.allowed) {
      setSigning(false)
      toast.error("Trop de tentatives. Réessayez dans 5 minutes.")
      return
    }
    const { error } = await supabase.auth.signInWithPassword({ email, password })
    await recordLoginAttempt(email, !error)
    setSigning(false)
    if (error) {
      // Generic message on purpose: a precise one would tell an attacker
      // whether the address corresponds to a real account.
      toast.error("Identifiants invalides")
      return
    }
    toast.success("Connexion réussie")
  }

  async function handleSignUp() {
    if (!email || !password) return
    const rl = await rateLimitHit("register", email.toLowerCase(), 3, 3600)
    if (!rl.allowed) {
      toast.error("Trop de tentatives d'inscription. Réessayez plus tard.")
      return
    }
    const check = evaluatePassword(password)
    if (!check.ok) {
      toast.error(`Mot de passe insuffisant: ${check.reasons.join(", ")}`)
      return
    }
    setSigning(true)
    const breached = await isPasswordBreached(password)
    if (breached) {
      setSigning(false)
      toast.error("Ce mot de passe a été trouvé dans une fuite de données. Choisissez-en un autre.")
      return
    }
    const { error } = await supabase.auth.signUp({ email, password })
    if (!error) {
      await recordPasswordHash(password).catch(() => null)
    }
    setSigning(false)
    // Same outcome whether or not the address is already registered, so the
    // form cannot be used to discover which accounts exist.
    toast.success(
      "Si cette adresse peut être utilisée, la demande a été enregistrée. Demandez à un super-admin de vous ajouter."
    )
  }

  if (authLoading) {
    return (
      <div className="flex min-h-[60vh] items-center justify-center">
        <Loader2 className="size-6 animate-spin text-primary" />
      </div>
    )
  }

  if (!session) {
    return (
      <div className="mx-auto max-w-md px-4 py-16 sm:px-6">
        <Card>
          <CardHeader>
            <CardTitle>Administration</CardTitle>
            <CardDescription>Connectez-vous pour accéder au back-office.</CardDescription>
          </CardHeader>
          <form onSubmit={handleSignIn}>
            <CardContent className="grid gap-4">
              <FormField>
                <Label htmlFor="admin-email">Email</Label>
                <Input
                  id="admin-email"
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  required
                />
              </FormField>
              <FormField>
                <Label htmlFor="admin-password">Mot de passe</Label>
                <Input
                  id="admin-password"
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  required
                />
              </FormField>
              <Button type="submit" disabled={signing}>
                {signing && <Loader2 className="mr-2 size-4 animate-spin" />}
                Se connecter
              </Button>
              <Button type="button" variant="ghost" size="sm" onClick={handleSignUp}>
                Créer un compte
              </Button>
              <PasswordPolicyHint />
            </CardContent>
          </form>
        </Card>
      </div>
    )
  }

  return <AdminShell email={session.email || ""} userId={session.userId || ""} />
}

function AdminShell({ email, userId }: { email: string; userId: string }) {
  const [role, setRole] = useState<Role | null>(null)
  const [roleLoading, setRoleLoading] = useState(true)
  const [sessionId, setSessionId] = useState<string | null>(null)
  const [idleWarnOpen, setIdleWarnOpen] = useState(false)

  useEffect(() => {
    let cancelled = false
    async function init() {
      const r = await fetchAdminRole(userId)
      if (cancelled) return
      setRole(r)
      setRoleLoading(false)
      if (r) {
        const sid = await registerAdminSession()
        if (!cancelled) setSessionId(sid)
      }
    }
    init()
    return () => { cancelled = true }
  }, [userId])

  useEffect(() => {
    if (!sessionId) return
    const t = setInterval(() => touchAdminSession(sessionId), 60_000)
    return () => clearInterval(t)
  }, [sessionId])

  const handleTimeout = useCallback(async () => {
    if (sessionId) await revokeAdminSession(sessionId)
    await supabase.auth.signOut()
    toast.info("Session expirée pour inactivité")
  }, [sessionId])

  const { showWarning } = useIdleTimeout(handleTimeout, !!role)

  useEffect(() => {
    setIdleWarnOpen(showWarning)
  }, [showWarning])

  async function signOut() {
    if (sessionId) await revokeAdminSession(sessionId)
    await supabase.auth.signOut()
  }

  if (roleLoading) {
    return (
      <div className="flex min-h-[60vh] items-center justify-center">
        <Loader2 className="size-6 animate-spin text-primary" />
      </div>
    )
  }

  if (!role) {
    return (
      <div className="mx-auto max-w-md px-4 py-16 sm:px-6">
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <ShieldAlert className="size-5 text-destructive" /> Accès refusé
            </CardTitle>
            <CardDescription>
              Votre compte n'a pas de rôle administrateur. Contactez un super-admin.
            </CardDescription>
          </CardHeader>
          <CardContent>
            <Button variant="outline" onClick={signOut}>
              <LogOut className="mr-2 size-4" /> Déconnexion
            </Button>
          </CardContent>
        </Card>
      </div>
    )
  }

  return (
    <>
      <AdminShellInner
        email={email}
        role={role}
        sessionId={sessionId}
        onSignOut={signOut}
      />
      <Dialog open={idleWarnOpen} onOpenChange={setIdleWarnOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Session bientôt expirée</DialogTitle>
            <DialogDescription>
              Pour votre sécurité, vous serez déconnecté dans 2 minutes sans activité.
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button onClick={() => setIdleWarnOpen(false)}>Rester connecté</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  )
}

type NavSection = {
  label: string
  icon: React.ReactNode
  items: { key: string; label: string; icon: React.ReactNode; permission?: string }[]
}

function AdminShellInner({
  email,
  role,
  sessionId,
  onSignOut,
}: {
  email: string
  role: Role
  sessionId: string | null
  onSignOut: () => void
}) {
  const [activePanel, setActivePanel] = useState("dashboard")

  const navSections: NavSection[] = [
    {
      label: "Opérations",
      icon: <Receipt className="size-4" />,
      items: [
        { key: "bookings", label: "Réservations", icon: <Receipt className="size-4" />, permission: "bookings.read" },
        { key: "refunds", label: "Remboursements", icon: <Undo2 className="size-4" />, permission: "bookings.read" },
        { key: "dispatch", label: "Dispatch", icon: <MapPin className="size-4" />, permission: "drivers.read" },
        { key: "vehicles", label: "Véhicules", icon: <Car className="size-4" />, permission: "vehicles.read" },
        { key: "drivers", label: "Chauffeurs", icon: <Users className="size-4" />, permission: "drivers.read" },
        { key: "service-days", label: "Jours de service", icon: <CalendarDays className="size-4" />, permission: "drivers.read" },
      ],
    },
    {
      label: "Commercial",
      icon: <Ticket className="size-4" />,
      items: [
        { key: "coupons", label: "Coupons", icon: <Ticket className="size-4" />, permission: "coupons.read" },
        { key: "revenue", label: "Analyse revenus", icon: <BarChart3 className="size-4" />, permission: "dashboard.read" },
      ],
    },
    {
      label: "Qualité",
      icon: <TriangleAlert className="size-4" />,
      items: [
        { key: "incidents", label: "Incidents", icon: <TriangleAlert className="size-4" />, permission: "incidents.read" },
        { key: "reviews", label: "Modération avis", icon: <Star className="size-4" />, permission: "incidents.write" },
        { key: "compliance", label: "Conformité", icon: <Shield className="size-4" />, permission: "dashboard.read" },
      ],
    },
    {
      label: "Sécurité",
      icon: <Shield className="size-4" />,
      items: [
        { key: "sessions", label: "Sessions actives", icon: <Shield className="size-4" /> },
      ],
    },
  ]

  const filteredSections = navSections.map((section) => ({
    ...section,
    items: section.items.filter(
      (item) => !item.permission || can(role, item.permission as never)
    ),
  })).filter((section) => section.items.length > 0)

  return (
    <div className="mx-auto w-full max-w-7xl px-4 py-8 sm:px-6">
      {/* Header */}
      <div className="mb-6 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h1 className="flex items-center gap-2 text-2xl font-bold">
            <LayoutDashboard className="size-6 text-primary" /> Back-office
          </h1>
          <p className="text-sm text-muted-foreground">
            Connecté en tant que {email}{" "}
            <Badge variant="outline" className="ml-2">
              <Shield className="mr-1 size-3" />
              {role}
            </Badge>
          </p>
        </div>
        <Button variant="outline" onClick={onSignOut}>
          <LogOut className="mr-2 size-4" /> Déconnexion
        </Button>
      </div>

      {/* Navigation bar */}
      <nav className="mb-8 flex flex-wrap items-center gap-2 rounded-lg border bg-card p-2">
        {/* Dashboard button */}
        {can(role, "dashboard.read") && (
          <Button
            variant={activePanel === "dashboard" ? "default" : "ghost"}
            size="sm"
            onClick={() => setActivePanel("dashboard")}
          >
            <LayoutDashboard className="mr-2 size-4" />
            Tableau de bord
          </Button>
        )}

        {/* Grouped dropdowns */}
        {filteredSections.map((section) => (
          <DropdownMenu key={section.label}>
            <DropdownMenuTrigger asChild>
              <Button
                variant={section.items.some((i) => i.key === activePanel) ? "secondary" : "ghost"}
                size="sm"
              >
                {section.icon}
                <span className="ml-2">{section.label}</span>
                <ChevronDown className="ml-1 size-3" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start">
              <DropdownMenuLabel>{section.label}</DropdownMenuLabel>
              <DropdownMenuSeparator />
              {section.items.map((item) => (
                <DropdownMenuItem
                  key={item.key}
                  onClick={() => setActivePanel(item.key)}
                  className={activePanel === item.key ? "bg-accent" : ""}
                >
                  {item.icon}
                  <span className="ml-2">{item.label}</span>
                </DropdownMenuItem>
              ))}
            </DropdownMenuContent>
          </DropdownMenu>
        ))}

        {/* Settings button */}
        {can(role, "settings.read") && (
          <Button
            variant={activePanel === "settings" ? "default" : "ghost"}
            size="sm"
            onClick={() => setActivePanel("settings")}
            className="ml-auto"
          >
            <Settings className="mr-2 size-4" />
            Paramètres
          </Button>
        )}
      </nav>

      {/* Active panel content */}
      <div>
        {activePanel === "dashboard" && can(role, "dashboard.read") && <DashboardPanel />}
        {activePanel === "bookings" && can(role, "bookings.read") && <BookingsPanel canWrite={can(role, "bookings.write")} />}
        {activePanel === "refunds" && can(role, "bookings.read") && <RefundsPanel canWrite={can(role, "bookings.write")} />}
        {activePanel === "vehicles" && can(role, "vehicles.read") && <VehiclesPanel canWrite={can(role, "vehicles.write")} />}
        {activePanel === "drivers" && can(role, "drivers.read") && <DriversPanel />}
        {activePanel === "dispatch" && can(role, "drivers.read") && <DispatchPanel canWrite={can(role, "drivers.write")} />}
        {activePanel === "service-days" && can(role, "drivers.read") && <ServiceDaysPanel />}
        {activePanel === "coupons" && can(role, "coupons.read") && <CouponsPanel />}
        {activePanel === "incidents" && can(role, "incidents.read") && <IncidentsPanel />}
        {activePanel === "revenue" && can(role, "dashboard.read") && <RevenueBreakdownPanel />}
        {activePanel === "reviews" && can(role, "incidents.write") && <RatingsModerationPanel />}
        {activePanel === "compliance" && can(role, "dashboard.read") && <CompliancePanel />}
        {activePanel === "sessions" && <SessionsPanel currentSessionId={sessionId} />}
        {activePanel === "settings" && can(role, "settings.read") && <SettingsPanel />}
      </div>
    </div>
  )
}
