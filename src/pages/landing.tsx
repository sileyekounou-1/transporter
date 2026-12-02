import { Link } from "react-router-dom"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Badge } from "@/components/ui/badge"
import {
  ArrowRight,
  Crown,
  Coffee,
  ShieldCheck,
  Sparkles,
  Clock3,
  MapPin,
  CircleCheckBig,
  Car,
  Users,
} from "lucide-react"
import { BrandLogo } from "@/components/brand-logo"
import { useI18n } from "@/lib/i18n"
import { BRAND_NAME, DIRECTION_TIMES } from "@/lib/supabase"

export default function LandingPage() {
  const { t } = useI18n()
  return (
    <div className="flex flex-col">
      {/* Hero */}
      <section className="relative overflow-hidden border-b border-border/60">
        <div className="absolute inset-0 bg-gradient-to-br from-background via-background to-card" />
        <div
          className="pointer-events-none absolute -right-32 -top-24 size-[520px] rounded-full opacity-30 blur-3xl"
          style={{ background: "radial-gradient(closest-side, var(--primary), transparent 70%)" }}
        />
        <div
          className="pointer-events-none absolute -bottom-48 -left-24 size-[480px] rounded-full opacity-20 blur-3xl"
          style={{ background: "radial-gradient(closest-side, var(--gold), transparent 70%)" }}
        />

        <div className="relative mx-auto grid max-w-7xl gap-10 px-4 py-16 sm:px-6 sm:py-20 lg:grid-cols-2 lg:py-28">
          <div className="flex flex-col justify-center gap-6">
            <Badge variant="outline" className="w-fit border-primary/40 bg-primary/10 text-primary">
              <Sparkles className="mr-1 size-3" /> {t("landing.heroBadge")}
            </Badge>
            <h1 className="text-3xl font-extrabold leading-tight tracking-tight sm:text-5xl lg:text-7xl">
              Cotonou
              <span className="mx-3 inline-block text-primary">&#8596;</span>
              Lomé
              <span className="mt-2 block text-foreground/70 text-2xl font-semibold sm:text-3xl">
                {t("landing.heroSubtitle")}
              </span>
            </h1>
            <p className="max-w-xl text-base text-muted-foreground sm:text-lg leading-7">
              {t("landing.heroText")}
            </p>
            <div className="flex flex-wrap items-center gap-3">
              <Link to="/reserver">
                <Button size="lg" className="h-12 px-6 text-base font-semibold">
                  {t("landing.cta.reserveVip")}
                  <ArrowRight className="ml-2 size-5" />
                </Button>
              </Link>
              <Link to="/statut">
                <Button size="lg" variant="outline" className="h-12 px-6 text-base">
                  {t("nav.verifyReservation")}
                </Button>
              </Link>
            </div>
            <div className="flex flex-wrap items-center gap-5 pt-2 text-sm text-muted-foreground">
              <span className="flex items-center gap-2">
                <ShieldCheck className="size-4 text-primary" /> {t("landing.chip.securePay")}
              </span>
              <span className="flex items-center gap-2">
                <Coffee className="size-4 text-primary" /> {t("landing.chip.snack")}
              </span>
              <span className="flex items-center gap-2">
                <Crown className="size-4 text-[color:var(--gold)]" /> {t("landing.chip.vip")}
              </span>
            </div>
          </div>

          <div className="relative flex items-center justify-center">
            <div className="relative w-full max-w-md">
              <div className="absolute inset-0 -rotate-3 rounded-3xl bg-primary/10" />
              <Card className="relative overflow-hidden border-primary/30">
                <CardHeader>
                  <CardDescription>{t("landing.slot.dailyDeparts")}</CardDescription>
                  <CardTitle className="text-2xl">{t("landing.slot.today")}</CardTitle>
                </CardHeader>
                <CardContent className="grid gap-3">
                  {DIRECTION_TIMES.cotonou_to_lome.weekday.map((time) => (
                    <SlotRow key={`coto-${time}`} label={t("dir.cotoLome")} time={time} seats={3} />
                  ))}
                  {DIRECTION_TIMES.lome_to_cotonou.weekday.map((time) => (
                    <SlotRow key={`lome-${time}`} label={t("dir.lomeCoto")} time={time} seats={3} />
                  ))}
                  <div className="mt-2 rounded-lg border bg-muted/40 p-3 text-xs text-muted-foreground">
                    <span className="font-semibold text-foreground">{t("landing.slot.limited")}</span>{" "}
                    {t("landing.slot.limitedText")}
                  </div>
                </CardContent>
              </Card>
            </div>
          </div>
        </div>
      </section>

      {/* Formules */}
      <section className="mx-auto w-full max-w-7xl px-4 py-16 sm:px-6">
        <div className="mb-10 text-center">
          <h2 className="text-3xl font-bold tracking-tight sm:text-4xl">{t("landing.formulas.title")}</h2>
          <p className="mt-2 text-muted-foreground">{t("landing.formulas.subtitle")}</p>
        </div>
        <div className="grid gap-6 lg:grid-cols-2">
          <FormulaCard
            to="/reserver"
            icon={<Users className="size-5" />}
            title={t("landing.formula.carpool")}
            price={t("landing.formula.carpoolPrice")}
            suffix={t("landing.formula.carpoolSuffix")}
            features={[
              t("landing.formula.carpool.f1"),
              t("landing.formula.carpool.f2"),
              t("landing.formula.carpool.f3"),
              t("landing.formula.carpool.f4"),
            ]}
          />
          <FormulaCard
            to="/privatisation"
            icon={<Crown className="size-5 text-[color:var(--gold)]" />}
            title={t("landing.formula.private")}
            price={t("landing.formula.privatePrice")}
            suffix=""
            highlight
            features={[
              t("landing.formula.private.f1"),
              t("landing.formula.private.f2"),
              t("landing.formula.private.f3"),
              t("landing.formula.private.f4"),
            ]}
          />
        </div>
      </section>

      {/* How it works */}
      <section className="border-y border-border/60 bg-card/40">
        <div className="mx-auto w-full max-w-7xl px-4 py-16 sm:px-6">
          <div className="mb-10">
            <h2 className="text-3xl font-bold tracking-tight sm:text-4xl">{t("landing.how.title")}</h2>
          </div>
          <div className="grid gap-6 md:grid-cols-2 lg:grid-cols-4">
            <StepCard n={1} icon={<MapPin />} title={t("landing.how.s1.title")}>
              {t("landing.how.s1.body")}
            </StepCard>
            <StepCard n={2} icon={<Coffee />} title={t("landing.how.s2.title")}>
              {t("landing.how.s2.body")}
            </StepCard>
            <StepCard n={3} icon={<ShieldCheck />} title={t("landing.how.s3.title")}>
              {t("landing.how.s3.body")}
            </StepCard>
            <StepCard n={4} icon={<Car />} title={t("landing.how.s4.title")}>
              {t("landing.how.s4.body")}
            </StepCard>
          </div>
        </div>
      </section>

      {/* Points */}
      <section className="mx-auto w-full max-w-7xl px-4 py-16 sm:px-6">
        <div className="mb-10 flex items-end justify-between gap-4">
          <div>
            <h2 className="text-3xl font-bold tracking-tight sm:text-4xl">{t("landing.points.title")}</h2>
            <p className="mt-2 text-muted-foreground">{t("landing.points.subtitle")}</p>
          </div>
          <Clock3 className="hidden size-10 text-primary sm:block" />
        </div>
        <div className="grid gap-6 lg:grid-cols-2">
          <DirectionCard
            title={t("dir.cotoLome")}
            times={DIRECTION_TIMES.cotonou_to_lome.weekday}
            label={t("landing.points.embarkation")}
            mapsLabel={t("landing.points.viewMaps")}
            points={[
              { name: "Gbedjrominde", url: "https://maps.app.goo.gl/XdytipQkjoZwaUNYA" },
              {
                name: "Pharmacie St Paul, CEG Godomey",
                url: "https://maps.app.goo.gl/hHcu17cDXrR7Ae7r7",
              },
            ]}
          />
          <DirectionCard
            title={t("dir.lomeCoto")}
            times={DIRECTION_TIMES.lome_to_cotonou.weekday}
            label={t("landing.points.embarkation")}
            mapsLabel={t("landing.points.viewMaps")}
            points={[
              { name: "CIM Togo", url: "https://maps.app.goo.gl/8vuLWYC8evJ7sfqw9" },
              {
                name: "Dekon — Festival des Glaces",
                url: "https://maps.app.goo.gl/ZRWZ941TkT6zTEty9",
              },
            ]}
          />
        </div>
      </section>

      {/* CTA */}
      <section className="relative overflow-hidden border-t border-border/60 bg-sidebar text-sidebar-foreground">
        <div className="mx-auto flex max-w-7xl flex-col items-center justify-between gap-6 px-4 py-16 sm:flex-row sm:px-6">
          <div>
            <h3 className="text-2xl font-bold sm:text-3xl">{t("landing.ctaFooter.title")}</h3>
            <p className="mt-2 text-sidebar-foreground/80">{t("landing.ctaFooter.body")}</p>
          </div>
          <Link to="/reserver">
            <Button size="lg" className="h-12 px-6 text-base font-semibold">
              {t("landing.ctaFooter.btn")} <ArrowRight className="ml-2 size-5" />
            </Button>
          </Link>
        </div>
      </section>

      <footer className="border-t border-border/60 bg-background">
        <div className="mx-auto flex max-w-7xl flex-col items-center justify-between gap-4 px-4 py-8 sm:flex-row sm:px-6">
          <div className="flex items-center gap-3">
            <BrandLogo className="h-8 w-auto" />
          </div>
          <div className="flex flex-wrap items-center gap-4 text-xs text-muted-foreground">
            <Link to="/faq" className="hover:text-foreground">{t("nav.faq")}</Link>
            <Link to="/contact" className="hover:text-foreground">{t("nav.contact")}</Link>
            <Link to="/conditions" className="hover:text-foreground">{t("nav.terms")}</Link>
            <Link to="/confidentialite" className="hover:text-foreground">Confidentialité</Link>
            <Link to="/cookies" className="hover:text-foreground">Cookies</Link>
            <span>© {new Date().getFullYear()} {BRAND_NAME}</span>
          </div>
        </div>
      </footer>
    </div>
  )
}

function SlotRow({ label, time, seats }: { label: string; time: string; seats: number }) {
  const { t } = useI18n()
  return (
    <div className="flex items-center justify-between rounded-lg border bg-background/60 p-3">
      <div className="flex items-center gap-3">
        <span className="flex size-9 items-center justify-center rounded-full bg-primary text-primary-foreground">
          <Clock3 className="size-4" />
        </span>
        <div>
          <div className="font-semibold">{label}</div>
          <div className="text-xs text-muted-foreground">{t("common.time")} {time}</div>
        </div>
      </div>
      <Badge variant="secondary" className="font-mono">{seats} {t("landing.slot.seats")}</Badge>
    </div>
  )
}

function FormulaCard({
  to,
  icon,
  title,
  price,
  suffix,
  features,
  highlight,
}: {
  to: string
  icon: React.ReactNode
  title: string
  price: string
  suffix?: string
  features: string[]
  highlight?: boolean
}) {
  const { t } = useI18n()
  return (
    <Card
      className={
        highlight
          ? "relative overflow-hidden border-primary/40 ring-1 ring-primary/20"
          : "relative overflow-hidden"
      }
    >
      {highlight && (
        <div className="absolute right-4 top-4">
          <Badge className="bg-[color:var(--gold)] text-[color:var(--gold-foreground)] hover:bg-[color:var(--gold)]">
            {t("landing.formula.recommended")}
          </Badge>
        </div>
      )}
      <CardHeader>
        <div className="mb-3 flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary">
          {icon}
        </div>
        <CardTitle className="text-2xl">{title}</CardTitle>
        <CardDescription className="flex items-baseline gap-1">
          <span className="text-3xl font-extrabold text-foreground">{price}</span>
          {suffix && <span className="text-sm">{suffix}</span>}
        </CardDescription>
      </CardHeader>
      <CardContent className="grid gap-2.5">
        {features.map((f) => (
          <div key={f} className="flex items-center gap-2 text-sm">
            <CircleCheckBig className="size-4 text-primary" /> {f}
          </div>
        ))}
        <Link to={to} className="mt-4">
          <Button className="w-full" variant={highlight ? "default" : "outline"}>
            {t("landing.formula.choose")}
          </Button>
        </Link>
      </CardContent>
    </Card>
  )
}

function StepCard({
  n,
  icon,
  title,
  children,
}: {
  n: number
  icon: React.ReactNode
  title: string
  children: React.ReactNode
}) {
  return (
    <Card className="relative overflow-hidden">
      <CardHeader>
        <div className="flex items-center justify-between">
          <span className="flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary">
            {icon}
          </span>
          <span className="font-display text-5xl leading-none text-primary/20">0{n}</span>
        </div>
        <CardTitle className="mt-2 text-lg">{title}</CardTitle>
      </CardHeader>
      <CardContent className="text-sm text-muted-foreground">{children}</CardContent>
    </Card>
  )
}

function DirectionCard({
  title,
  times,
  label,
  mapsLabel,
  points,
}: {
  title: string
  times: string[]
  label: string
  mapsLabel: string
  points: { name: string; url: string }[]
}) {
  return (
    <Card>
      <CardHeader>
        <div className="flex items-center justify-between">
          <CardTitle>{title}</CardTitle>
          <div className="flex gap-1.5">
            {times.map((time) => (
              <Badge key={time} variant="outline" className="border-primary/40 bg-primary/10 text-primary">
                <Clock3 className="mr-1 size-3" /> {time}
              </Badge>
            ))}
          </div>
        </div>
        <CardDescription>{label}</CardDescription>
      </CardHeader>
      <CardContent className="grid gap-3">
        {points.map((p) => (
          <a
            key={p.name}
            href={p.url}
            target="_blank"
            rel="noreferrer noopener"
            className="flex items-center justify-between rounded-lg border bg-background/60 p-3 transition-colors hover:border-primary/40"
          >
            <span className="flex items-center gap-3">
              <MapPin className="size-4 text-primary" /> {p.name}
            </span>
            <span className="text-xs font-medium text-primary">{mapsLabel}</span>
          </a>
        ))}
      </CardContent>
    </Card>
  )
}
