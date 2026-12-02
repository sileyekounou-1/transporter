import { useEffect, useState } from "react"
import { Link, useParams } from "react-router-dom"
import { toast } from "sonner"
import { format } from "date-fns"
import { fr, enGB } from "date-fns/locale"
import { useI18n } from "@/lib/i18n"
import { ArrowRight, CircleCheck as CheckCircle2, Clock, CreditCard, Download, ExternalLink, Loader as Loader2, MapPin, ShieldCheck, Upload, X } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import { Textarea } from "@/components/ui/textarea"
import { Badge } from "@/components/ui/badge"
import { Separator } from "@/components/ui/separator"
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  AlertDialogTrigger,
} from "@/components/ui/alert-dialog"
import {
  getDefaultTime,
  KKIAPAY_URL,
  WHATSAPP_LINK,
  WHATSAPP_NUMBER_DISPLAY,
  supabase,
  type Direction,
} from "@/lib/supabase"
import { MessageCircle } from "lucide-react"

type Booking = {
  id: string
  reference: string
  formula: string
  direction: Direction
  trip_date: string
  departure_time: string
  first_name: string
  last_name: string
  whatsapp: string
  amount: number
  status: string
  location_id: string | null
  ticket_valid_from?: string | null
  ticket_valid_until?: string | null
  linked_booking_id?: string | null
  expires_at?: string | null
}

type LinkedBooking = {
  id: string
  reference: string
  direction: Direction
  trip_date: string
  departure_time: string
  amount: number
  status: string
}

type Location = { id: string; name: string; city: string; maps_url: string }

export default function ConfirmationPage() {
  const { reference } = useParams()
  const { t, lang } = useI18n()
  const dirLabel = (d: Direction) =>
    d === "cotonou_to_lome" ? t("dir.cotoLome") : t("dir.lomeCoto")
  const [booking, setBooking] = useState<Booking | null>(null)
  const [linkedBooking, setLinkedBooking] = useState<LinkedBooking | null>(null)
  const [location, setLocation] = useState<Location | null>(null)
  const [loading, setLoading] = useState(true)
  const [proofRef, setProofRef] = useState("")
  const [proofNote, setProofNote] = useState("")
  const [proofFile, setProofFile] = useState<File | null>(null)
  const [submittingProof, setSubmittingProof] = useState(false)
  const [cancelReason, setCancelReason] = useState("")
  const [cancelWhatsapp, setCancelWhatsapp] = useState("")
  const [cancelling, setCancelling] = useState(false)
  const [ticketing, setTicketing] = useState(false)
  const [now, setNow] = useState(() => Date.now())

  const expiresAtMs = booking?.expires_at ? new Date(booking.expires_at).getTime() : null
  useEffect(() => {
    if (expiresAtMs === null) return
    const id = window.setInterval(() => setNow(Date.now()), 1000)
    return () => window.clearInterval(id)
  }, [expiresAtMs])

  useEffect(() => {
    async function load() {
      if (!reference) return
      // Booking rows are no longer readable through the public API. The only
      // public path is this lookup, which requires the unguessable reference.
      const { data: res } = await supabase.rpc("get_booking_by_reference", {
        p_reference: reference,
      })
      const payload = res as
        | { booking: Booking | null; linked: LinkedBooking | null }
        | null
      const data = payload?.booking ?? null
      setBooking(data)
      setLinkedBooking(payload?.linked ?? null)
      if (data?.location_id) {
        const { data: loc } = await supabase
          .from("embarkation_locations")
          .select("id, name, city, maps_url")
          .eq("id", data.location_id)
          .maybeSingle()
        setLocation(loc as Location | null)
      }
      setLoading(false)
    }
    load()
  }, [reference])

  async function submitProof() {
    if (!booking) return
    setSubmittingProof(true)
    try {
      let proofUrl = ""
      if (proofFile) {
        const ext = proofFile.name.split(".").pop() || "bin"
        const path = `${booking.reference}/${Date.now()}.${ext}`
        const { error: upErr } = await supabase.storage
          .from("payment-proofs")
          .upload(path, proofFile, { upsert: false, contentType: proofFile.type })
        if (upErr) throw upErr
        proofUrl = path
      }
      const { data, error } = await supabase.rpc("client_submit_payment_proof", {
        p_reference: booking.reference,
        p_tx_ref: proofRef,
        p_note: proofNote,
        p_proof_url: proofUrl,
      })
      if (error) throw error
      const res = data as { ok: boolean; reason?: string } | null
      if (!res?.ok) {
        if (res?.reason === "expired") {
          toast.error(t("conf.proofExpired"))
          setBooking({ ...booking, status: "expired" })
        } else if (res?.reason === "too_many") {
          toast.error(t("conf.proofTooMany"))
        } else {
          toast.error(t("conf.proofErr"))
        }
        return
      }
      toast.success(t("conf.proofOk"))
      setProofRef("")
      setProofNote("")
      setProofFile(null)
      setBooking({ ...booking, status: "payment_initiated" })
    } catch {
      toast.error(t("conf.proofErr"))
    } finally {
      setSubmittingProof(false)
    }
  }

  async function handleCancel() {
    if (!booking) return
    setCancelling(true)
    try {
      const { data, error } = await supabase.rpc("client_cancel_booking", {
        p_reference: booking.reference,
        p_whatsapp: cancelWhatsapp.trim(),
        p_reason: cancelReason.trim(),
      })
      if (error) throw error
      const res = data as { ok: boolean; error?: string }
      if (!res?.ok) {
        if (res?.error === "too_late") toast.error(t("conf.cancelErrTooLate"))
        else if (res?.error === "not_found") toast.error(t("conf.cancelErrNotFound"))
        else toast.error(t("conf.cancelErrGeneric"))
        return
      }
      toast.success(t("conf.cancelOk"))
      setBooking({ ...booking, status: "cancelled" })
      if (linkedBooking) {
        setLinkedBooking({ ...linkedBooking, status: "cancelled" })
      }
    } catch {
      toast.error(t("conf.cancelErrGeneric"))
    } finally {
      setCancelling(false)
    }
  }

  async function handleDownloadTicket() {
    if (!booking) return
    setTicketing(true)
    try {
      const { downloadTicketPDF } = await import("@/lib/ticket")
      await downloadTicketPDF({
        reference: booking.reference,
        firstName: booking.first_name,
        lastName: booking.last_name,
        direction: dirLabel(booking.direction),
        tripDate: format(new Date(booking.trip_date), "EEEE d MMMM yyyy", {
          locale: lang === "en" ? enGB : fr,
        }),
        departureTime: booking.departure_time?.slice(0, 5) || getDefaultTime(booking.direction),
        formula: booking.formula === "covoiturage" ? t("conf.carpool") : t("conf.private"),
        locationName: location?.name,
        amount: booking.amount,
        lang,
        validFrom: booking.ticket_valid_from
          ? format(new Date(booking.ticket_valid_from), "dd/MM/yyyy HH:mm")
          : undefined,
        validUntil: booking.ticket_valid_until
          ? format(new Date(booking.ticket_valid_until), "dd/MM/yyyy HH:mm")
          : undefined,
      })
    } finally {
      setTicketing(false)
    }
  }

  if (loading) {
    return (
      <div className="flex min-h-[60vh] items-center justify-center">
        <Loader2 className="size-6 animate-spin text-primary" />
      </div>
    )
  }

  if (!booking) {
    return (
      <div className="mx-auto max-w-lg px-4 py-16 text-center">
        <h2 className="text-2xl font-bold">{t("conf.notFound")}</h2>
        <p className="mt-2 text-muted-foreground">{t("conf.notFoundDesc")}</p>
        <Link to="/" className="mt-6 inline-block">
          <Button>{t("common.backHome")}</Button>
        </Link>
      </div>
    )
  }

  const confirmed = booking.status === "confirmed"
  const cancelled = booking.status === "cancelled"
  const awaiting = booking.status === "pending_payment" || booking.status === "payment_initiated"
  const remainingMs = expiresAtMs !== null ? Math.max(0, expiresAtMs - now) : null
  const expired =
    booking.status === "expired" || (awaiting && remainingMs !== null && remainingMs <= 0)
  const countdown =
    remainingMs !== null
      ? `${String(Math.floor(remainingMs / 60000)).padStart(2, "0")}:${String(Math.floor((remainingMs % 60000) / 1000)).padStart(2, "0")}`
      : null

  return (
    <div className="mx-auto w-full max-w-3xl px-4 py-8 sm:px-6 sm:py-12">
      {/* Premium branded header */}
      <div className="relative mb-8 overflow-hidden rounded-2xl border border-border/60 bg-gradient-to-br from-background via-background to-muted/30 p-6 sm:p-8">
        <div className="absolute -top-24 -right-24 size-48 rounded-full bg-destructive/5 blur-3xl" />
        <div className="absolute -bottom-16 -left-16 size-36 rounded-full bg-destructive/5 blur-3xl" />
        <div className="relative">
          <div className="mb-4 flex items-center justify-center">
            <img
              src="/LOGO_TRVIP_BLANC.png"
              alt="Le Transporteur VIP"
              className="hidden h-8 w-auto dark:block"
            />
            <img
              src="/LOGO_TRVIP_NOIR.png"
              alt="Le Transporteur VIP"
              className="block h-8 w-auto dark:hidden"
            />
          </div>
          <div className="mb-4 flex justify-center">
            <Badge
              variant={cancelled ? "destructive" : confirmed ? "default" : "secondary"}
              className={confirmed ? "bg-destructive text-destructive-foreground hover:bg-destructive/90" : ""}
            >
              {cancelled ? (
                <>
                  <X className="mr-1 size-3" /> {t("conf.cancelled")}
                </>
              ) : confirmed ? (
                <>
                  <CheckCircle2 className="mr-1 size-3" /> {t("conf.confirmed")}
                </>
              ) : (
                expired ? t("conf.expired") : t("conf.pending")
              )}
            </Badge>
          </div>
          <h1 className="text-center text-3xl font-extrabold tracking-tight sm:text-4xl">
            {t("conf.refPrefix")} {booking.reference}
          </h1>
          <p className="mt-2 text-center text-sm text-muted-foreground">
            {confirmed
              ? (lang === "fr" ? "Votre voyage VIP est confirmé — bon voyage !" : "Your VIP trip is confirmed — enjoy the ride!")
              : cancelled
                ? (lang === "fr" ? "Cette réservation a été annulée" : "This booking has been cancelled")
                : (lang === "fr" ? "En attente de confirmation de paiement" : "Awaiting payment confirmation")}
          </p>
        </div>
      </div>

      <Card className="mb-6">
        <CardHeader>
          <CardTitle>{t("conf.details")}</CardTitle>
        </CardHeader>
        <CardContent className="grid gap-3 text-sm">
          <Row label={t("common.traveller")} value={`${booking.first_name} ${booking.last_name}`} />
          <Row label={t("common.whatsapp")} value={booking.whatsapp} />
          <Row label={t("common.trip")} value={dirLabel(booking.direction)} />
          <Row
            label={t("common.date")}
            value={format(new Date(booking.trip_date), "EEEE d MMMM yyyy", {
              locale: lang === "en" ? enGB : fr,
            })}
          />
          <Row label={t("common.time")} value={booking.departure_time?.slice(0, 5) || getDefaultTime(booking.direction)} />
          <Row
            label={t("common.formula")}
            value={booking.formula === "covoiturage" ? t("conf.carpool") : t("conf.private")}
          />
          <Separator />
          <div className="flex items-center justify-between">
            <span className="text-muted-foreground">{t("common.amount")}</span>
            <span className="font-display text-2xl font-bold text-primary">
              {booking.amount.toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} FCFA
            </span>
          </div>
        </CardContent>
      </Card>

      {location && (
        <Card className="mb-6">
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <MapPin className="size-5 text-primary" /> {t("conf.embark")}
            </CardTitle>
          </CardHeader>
          <CardContent>
            <div className="flex items-center justify-between rounded-lg border bg-card p-4">
              <div>
                <div className="font-semibold">{location.name}</div>
                <div className="text-xs text-muted-foreground">{location.city}</div>
              </div>
              <a
                href={location.maps_url}
                target="_blank"
                rel="noreferrer noopener"
              >
                <Button variant="outline" size="sm">
                  {t("conf.openMaps")} <ExternalLink className="ml-2 size-4" />
                </Button>
              </a>
            </div>
          </CardContent>
        </Card>
      )}

      {linkedBooking && (
        <Card className="mb-6">
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <ArrowRight className="size-5 text-primary" /> {t("conf.linkedBooking")}
            </CardTitle>
          </CardHeader>
          <CardContent className="grid gap-3 text-sm">
            <Row label={t("conf.linkedBookingRef")} value={linkedBooking.reference} />
            <Row label={t("common.trip")} value={dirLabel(linkedBooking.direction)} />
            <Row
              label={t("conf.linkedBookingDate")}
              value={format(new Date(linkedBooking.trip_date), "EEEE d MMMM yyyy", {
                locale: lang === "en" ? enGB : fr,
              })}
            />
            <Row label={t("common.time")} value={linkedBooking.departure_time?.slice(0, 5) || getDefaultTime(linkedBooking.direction)} />
            <div className="flex items-center justify-between">
              <span className="text-muted-foreground">{t("common.amount")}</span>
              <span className="font-semibold">
                {linkedBooking.amount.toLocaleString(lang === "en" ? "en-GB" : "fr-FR")} FCFA
              </span>
            </div>
            <div className="flex items-center justify-between">
              <span className="text-muted-foreground">Status</span>
              <Badge
                variant={
                  linkedBooking.status === "cancelled"
                    ? "destructive"
                    : linkedBooking.status === "confirmed"
                      ? "default"
                      : "secondary"
                }
              >
                {linkedBooking.status === "cancelled"
                  ? t("conf.cancelled")
                  : linkedBooking.status === "confirmed"
                    ? t("conf.confirmed")
                    : t("conf.pending")}
              </Badge>
            </div>
          </CardContent>
        </Card>
      )}

      {confirmed && (
        <div className="mb-6 grid gap-3 sm:grid-cols-2">
          <Button
            size="lg"
            className="h-12 bg-destructive text-destructive-foreground hover:bg-destructive/90 text-base font-semibold shadow-lg shadow-destructive/20"
            onClick={handleDownloadTicket}
            disabled={ticketing}
          >
            {ticketing ? (
              <Loader2 className="mr-2 size-5 animate-spin" />
            ) : (
              <Download className="mr-2 size-5" />
            )}
            {ticketing ? t("conf.ticketGen") : t("conf.downloadTicket")}
          </Button>
          <AlertDialog>
            <AlertDialogTrigger asChild>
              <Button size="lg" variant="outline" className="h-12 text-base">
                <X className="mr-2 size-5" />
                {t("conf.cancelBtn")}
              </Button>
            </AlertDialogTrigger>
            <AlertDialogContent>
              <AlertDialogHeader>
                <AlertDialogTitle>{t("conf.cancelConfirm")}</AlertDialogTitle>
                <AlertDialogDescription>
                  {t("conf.cancelConfirmDesc")} {t("conf.cancelDesc")}
                </AlertDialogDescription>
              </AlertDialogHeader>
              <div className="grid gap-4">
                <FormField>
                  <Label htmlFor="cancel-whatsapp">{t("conf.confirmWhatsapp")}</Label>
                  <Input
                    id="cancel-whatsapp"
                    value={cancelWhatsapp}
                    onChange={(e) => setCancelWhatsapp(e.target.value)}
                    placeholder={booking.whatsapp}
                  />
                </FormField>
                <FormField>
                  <Label htmlFor="cancel-reason">{t("conf.cancelReason")}</Label>
                  <Textarea
                    id="cancel-reason"
                    value={cancelReason}
                    onChange={(e) => setCancelReason(e.target.value)}
                  />
                </FormField>
              </div>
              <AlertDialogFooter>
                <AlertDialogCancel>{t("conf.cancelNo")}</AlertDialogCancel>
                <AlertDialogAction
                  onClick={handleCancel}
                  disabled={cancelling || !cancelWhatsapp.trim()}
                >
                  {cancelling && <Loader2 className="mr-2 size-4 animate-spin" />}
                  {t("conf.cancelYes")}
                </AlertDialogAction>
              </AlertDialogFooter>
            </AlertDialogContent>
          </AlertDialog>
        </div>
      )}

      {cancelled && (
        <Card className="mb-6 border-destructive/40">
          <CardContent className="flex items-center gap-3 py-5 text-sm">
            <X className="size-5 text-destructive" />
            <p>{t("conf.cancelledDesc")}</p>
          </CardContent>
        </Card>
      )}

      {expired && (
        <Card className="mb-6 border-destructive/40">
          <CardContent className="flex flex-col gap-4 py-5 text-sm sm:flex-row sm:items-center sm:justify-between">
            <div className="flex items-center gap-3">
              <Clock className="size-5 shrink-0 text-destructive" />
              <p>{t("conf.proofExpired")}</p>
            </div>
            <Button asChild size="sm">
              <Link to="/reserver">{t("nav.reserve")}</Link>
            </Button>
          </CardContent>
        </Card>
      )}

      {awaiting && !expired && (
        <>
          {countdown !== null ? (
            <Card className="mb-6 border-primary/40" role="timer" aria-live="polite">
              <CardContent className="flex items-center justify-between gap-4 py-5">
                <div className="flex items-start gap-3">
                  <Clock className="mt-0.5 size-5 shrink-0 text-primary" />
                  <div>
                    <p className="font-semibold">{t("conf.holdTitle")}</p>
                    <p className="text-sm text-muted-foreground">{t("conf.holdDesc")}</p>
                  </div>
                </div>
                <div className="text-right">
                  <div className="text-xs text-muted-foreground">{t("conf.holdLeft")}</div>
                  <div className="font-mono text-2xl font-bold tabular-nums text-primary">{countdown}</div>
                </div>
              </CardContent>
            </Card>
          ) : booking.status === "payment_initiated" ? (
            <Card className="mb-6">
              <CardContent className="flex items-center gap-3 py-5 text-sm">
                <CheckCircle2 className="size-5 shrink-0 text-primary" />
                <p>{t("conf.holdProofReceived")}</p>
              </CardContent>
            </Card>
          ) : null}
          <Card className="mb-6 border-primary/40 ring-1 ring-primary/20">
            <CardHeader>
              <CardTitle className="flex items-center gap-2">
                <ShieldCheck className="size-5 text-primary" /> {t("conf.securePay")}
              </CardTitle>
              <CardDescription>{t("conf.securePayDesc")}</CardDescription>
            </CardHeader>
            <CardContent className="grid gap-4">
              <a href={KKIAPAY_URL} target="_blank" rel="noreferrer noopener">
                <Button size="lg" className="h-12 w-full text-base font-semibold">
                  <CreditCard className="mr-2 size-5" />
                  {t("conf.payBtn")}
                  <ArrowRight className="ml-2 size-5" />
                </Button>
              </a>
              <p className="text-center text-xs text-muted-foreground">{t("conf.payNote")}</p>
            </CardContent>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle className="flex items-center gap-2">
                <Upload className="size-5 text-primary" /> {t("conf.proof")}
              </CardTitle>
              <CardDescription>{t("conf.proofDesc")}</CardDescription>
            </CardHeader>
            <CardContent className="grid gap-4">
              <FormField>
                <Label htmlFor="proof-ref">{t("conf.proofRef")}</Label>
                <Input
                  id="proof-ref"
                  value={proofRef}
                  onChange={(e) => setProofRef(e.target.value)}
                />
              </FormField>
              <FormField>
                <Label htmlFor="proof-file">{t("conf.proofFile")}</Label>
                <Input
                  id="proof-file"
                  type="file"
                  accept="image/*,application/pdf"
                  onChange={(e) => setProofFile(e.target.files?.[0] ?? null)}
                />
              </FormField>
              <FormField>
                <Label htmlFor="proof-note">{t("conf.proofNote")}</Label>
                <Textarea
                  id="proof-note"
                  value={proofNote}
                  onChange={(e) => setProofNote(e.target.value)}
                />
              </FormField>
              <Button
                onClick={submitProof}
                disabled={submittingProof || (!proofRef.trim() && !proofFile)}
                variant="outline"
              >
                {submittingProof && <Loader2 className="mr-2 size-4 animate-spin" />}
                {t("conf.proofSubmit")}
              </Button>
              <a
                href={WHATSAPP_LINK}
                target="_blank"
                rel="noreferrer noopener"
                className="text-center text-xs text-muted-foreground hover:text-foreground"
              >
                <MessageCircle className="mr-1 inline size-3" /> {t("conf.needHelp")} {WHATSAPP_NUMBER_DISPLAY}
              </a>
            </CardContent>
          </Card>
        </>
      )}
    </div>
  )
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex items-center justify-between gap-4">
      <span className="text-muted-foreground">{label}</span>
      <span className="font-medium text-foreground">{value}</span>
    </div>
  )
}
