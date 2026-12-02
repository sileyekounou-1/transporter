import { Link } from "react-router-dom"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import {
  Accordion,
  AccordionContent,
  AccordionItem,
  AccordionTrigger,
} from "@/components/ui/accordion"
import { MessageCircle, Phone, Mail, MapPin, ShieldCheck, Lock, Cookie, ArrowLeft } from "lucide-react"
import {
  PHONE_NUMBER,
  WHATSAPP_LINK,
  WHATSAPP_NUMBER_DISPLAY,
} from "@/lib/supabase"
import { useI18n } from "@/lib/i18n"

function BackLink() {
  const { t } = useI18n()
  return (
    <Link to="/" className="mb-6 inline-flex items-center gap-1 text-sm text-primary hover:underline">
      <ArrowLeft className="size-4" /> {t("common.back")}
    </Link>
  )
}

export function ContactPage() {
  const { t } = useI18n()
  return (
    <div className="mx-auto w-full max-w-3xl px-4 py-12 sm:px-6">
      <BackLink />
      <h1 className="text-3xl font-bold tracking-tight">{t("contact.title")}</h1>
      <p className="mt-2 text-muted-foreground">{t("contact.subtitle")}</p>

      <div className="mt-8 grid gap-4 sm:grid-cols-2">
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <MessageCircle className="size-5 text-primary" /> WhatsApp
            </CardTitle>
          </CardHeader>
          <CardContent>
            <p className="text-sm text-muted-foreground">{t("contact.waHint")}</p>
            <a href={WHATSAPP_LINK} target="_blank" rel="noreferrer noopener">
              <Button className="mt-4 w-full">{WHATSAPP_NUMBER_DISPLAY}</Button>
            </a>
          </CardContent>
        </Card>
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <Phone className="size-5 text-primary" /> {t("contact.callTitle")}
            </CardTitle>
          </CardHeader>
          <CardContent>
            <p className="text-sm text-muted-foreground">{t("contact.callHint")}</p>
            <a href={`tel:${PHONE_NUMBER}`}>
              <Button variant="outline" className="mt-4 w-full">
                {WHATSAPP_NUMBER_DISPLAY}
              </Button>
            </a>
          </CardContent>
        </Card>
      </div>

      <Card className="mt-6">
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <Mail className="size-5 text-primary" /> {t("contact.emailTitle")}
          </CardTitle>
        </CardHeader>
        <CardContent>
          <p className="text-sm">
            {t("contact.emailLine")}{" "}
            <a href="mailto:contact@letransporteurvip.com" className="text-primary underline">
              contact@letransporteurvip.com
            </a>
          </p>
        </CardContent>
      </Card>

      <Card className="mt-6">
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <MapPin className="size-5 text-primary" /> {t("contact.zonesTitle")}
          </CardTitle>
        </CardHeader>
        <CardContent className="grid gap-2 text-sm text-muted-foreground">
          <p>{t("contact.zonesCotonou")}</p>
          <p>{t("contact.zonesLome")}</p>
          <Link to="/reserver" className="mt-3">
            <Button size="sm">{t("contact.reserveBtn")}</Button>
          </Link>
        </CardContent>
      </Card>
    </div>
  )
}

export function FaqPage() {
  const { t } = useI18n()
  const items = [1, 2, 3, 4, 5, 6, 7, 8].map((n) => ({
    q: t(`faq.q${n}`),
    a: t(`faq.a${n}`),
  }))
  return (
    <div className="mx-auto w-full max-w-3xl px-4 py-12 sm:px-6">
      <BackLink />
      <h1 className="text-3xl font-bold tracking-tight">{t("faq.title")}</h1>
      <p className="mt-2 text-muted-foreground">{t("faq.subtitle")}</p>
      <Accordion type="single" collapsible className="mt-8">
        {items.map((it, i) => (
          <AccordionItem key={i} value={`item-${i}`}>
            <AccordionTrigger className="text-left">{it.q}</AccordionTrigger>
            <AccordionContent className="text-muted-foreground">{it.a}</AccordionContent>
          </AccordionItem>
        ))}
      </Accordion>
    </div>
  )
}

export function TermsPage() {
  const { t } = useI18n()
  const clauses = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((n) => ({
    t: t(`terms.c${n}.t`),
    c: t(`terms.c${n}.c`),
  }))
  return (
    <div className="mx-auto w-full max-w-3xl px-4 py-12 sm:px-6">
      <BackLink />
      <div className="mb-8 flex items-center gap-3">
        <span className="flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary">
          <ShieldCheck className="size-5" />
        </span>
        <div>
          <h1 className="text-3xl font-bold tracking-tight">{t("terms.title")}</h1>
          <p className="text-sm text-muted-foreground">{t("terms.effective")}</p>
        </div>
      </div>
      <ol className="grid gap-5">
        {clauses.map((c, i) => (
          <li key={i}>
            <Card>
              <CardHeader>
                <CardTitle className="text-lg">
                  {i + 1}. {c.t}
                </CardTitle>
              </CardHeader>
              <CardContent className="text-sm leading-7 text-muted-foreground">{c.c}</CardContent>
            </Card>
          </li>
        ))}
      </ol>
    </div>
  )
}

export function PrivacyPolicyPage() {
  const { t } = useI18n()
  return (
    <div className="mx-auto w-full max-w-3xl px-4 py-12 sm:px-6">
      <BackLink />
      <div className="mb-8 flex items-center gap-3">
        <span className="flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary">
          <Lock className="size-5" />
        </span>
        <h1 className="text-3xl font-bold tracking-tight">
          {t("privacy.title")}
        </h1>
      </div>

      <ol className="grid gap-5">
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">1. Données collectées</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Dans le cadre de nos services de transport, nous collectons les données personnelles
              suivantes : nom et prénom, numéro WhatsApp, adresse e-mail, informations relatives au
              voyage (itinéraire, date, nombre de passagers), ainsi que les références de paiement.
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">2. Finalité de la collecte</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Vos données sont utilisées exclusivement pour : la gestion et le suivi de vos
              réservations, la communication relative à votre voyage (confirmations, modifications,
              rappels), et le respect de nos obligations légales et fiscales.
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">3. Conservation des données</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Les données liées à vos réservations sont conservées pendant une durée de 5 ans
              conformément aux obligations fiscales en vigueur. Au-delà de cette période, vos
              données sont supprimées ou anonymisées.
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">4. Partage des données</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Vos données personnelles ne sont partagées qu'avec notre processeur de paiement dans
              le cadre du traitement de vos transactions, et avec les autorités compétentes
              lorsque la loi l'exige. Nous ne vendons ni ne louons vos données à des tiers.
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">5. Vos droits</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Vous disposez d'un droit d'accès, de rectification et de suppression de vos données
              personnelles. Pour exercer ces droits, veuillez nous contacter par e-mail à{" "}
              <a href="mailto:contact@letransporteurvip.com" className="text-primary underline">
                contact@letransporteurvip.com
              </a>{" "}
              ou via notre page{" "}
              <Link to="/contact" className="text-primary underline">
                Contact
              </Link>
              .
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">6. Cookies</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Notre site utilise uniquement des cookies fonctionnels strictement nécessaires au bon
              fonctionnement du service (session, préférence de thème). Aucun cookie de suivi ou
              publicitaire n'est utilisé. Pour plus de détails, consultez notre{" "}
              <Link to="/cookies" className="text-primary underline">
                Politique de Cookies
              </Link>
              .
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">7. Contact</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Pour toute question relative à la protection de vos données personnelles, vous pouvez
              nous écrire à{" "}
              <a href="mailto:contact@letransporteurvip.com" className="text-primary underline">
                contact@letransporteurvip.com
              </a>
              .
            </CardContent>
          </Card>
        </li>
      </ol>
    </div>
  )
}

export function CookiePolicyPage() {
  const { t } = useI18n()
  return (
    <div className="mx-auto w-full max-w-3xl px-4 py-12 sm:px-6">
      <BackLink />
      <div className="mb-8 flex items-center gap-3">
        <span className="flex size-10 items-center justify-center rounded-lg bg-primary/10 text-primary">
          <Cookie className="size-5" />
        </span>
        <h1 className="text-3xl font-bold tracking-tight">
          {t("cookies.title")}
        </h1>
      </div>

      <ol className="grid gap-5">
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">1. Cookies utilisés</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Notre site utilise un nombre limité de cookies strictement fonctionnels :{" "}
              <strong>cookie de session</strong> pour maintenir votre connexion active pendant
              votre navigation, et <strong>cookie de préférence de thème</strong> pour mémoriser
              votre choix d'affichage (clair ou sombre).
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">2. Aucun cookie de suivi ou publicitaire</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Nous n'utilisons aucun cookie de traçage, d'analyse comportementale ou de publicité
              ciblée. Aucune donnée n'est transmise à des réseaux publicitaires ou à des services
              d'analyse tiers via des cookies.
            </CardContent>
          </Card>
        </li>
        <li>
          <Card>
            <CardHeader>
              <CardTitle className="text-lg">3. Gestion des cookies</CardTitle>
            </CardHeader>
            <CardContent className="text-sm leading-7 text-muted-foreground">
              Vous pouvez à tout moment gérer ou supprimer les cookies via les paramètres de votre
              navigateur. Veuillez noter que la désactivation des cookies fonctionnels peut
              affecter le bon fonctionnement du site. Consultez l'aide de votre navigateur pour
              savoir comment modifier vos préférences en matière de cookies.
            </CardContent>
          </Card>
        </li>
      </ol>
    </div>
  )
}
