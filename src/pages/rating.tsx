import { useEffect, useState } from "react"
import { useParams, Link } from "react-router-dom"
import { toast } from "sonner"
import { Star, Loader as Loader2, CircleCheck as CheckCircle2 } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Textarea } from "@/components/ui/textarea"
import { supabase } from "@/lib/supabase"
import { useI18n } from "@/lib/i18n"

type Booking = {
  id: string
  reference: string
  first_name: string
  trip_id: string | null
  status: string
}

export default function RatingPage() {
  const { reference } = useParams()
  const { t } = useI18n()
  const [booking, setBooking] = useState<Booking | null>(null)
  const [driverId, setDriverId] = useState<string | null>(null)
  const [driverRating, setDriverRating] = useState(0)
  const [serviceRating, setServiceRating] = useState(0)
  const [punctuality, setPunctuality] = useState(0)
  const [comfort, setComfort] = useState(0)
  const [comment, setComment] = useState("")
  const [loading, setLoading] = useState(true)
  const [submitting, setSubmitting] = useState(false)
  const [done, setDone] = useState(false)

  useEffect(() => {
    async function load() {
      if (!reference) return
      // Booking rows are private; the reference code is the only public key.
      const { data: res } = await supabase.rpc("get_booking_by_reference", {
        p_reference: reference,
      })
      const payload = res as
        | { booking: Booking | null; driver_id: string | null }
        | null
      setBooking(payload?.booking ?? null)
      setDriverId(payload?.driver_id ?? null)
      setLoading(false)
    }
    load()
  }, [reference])

  async function submit() {
    if (!booking) return
    if (!driverRating || !serviceRating) {
      toast.error(t("rating.errRate"))
      return
    }
    setSubmitting(true)
    const { error } = await supabase.from("ratings").insert({
      booking_id: booking.id,
      driver_id: driverId,
      driver_rating: driverRating,
      service_rating: serviceRating,
      punctuality: punctuality || null,
      comfort: comfort || null,
      comment,
    })
    setSubmitting(false)
    if (error) {
      // Never surface the raw database error: it leaks table and rule details.
      toast.error(t("rating.errSubmit"))
      return
    }
    setDone(true)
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
        <Link to="/"><Button className="mt-6">{t("common.back")}</Button></Link>
      </div>
    )
  }

  if (done) {
    return (
      <div className="mx-auto max-w-lg px-4 py-16 text-center">
        <CheckCircle2 className="mx-auto size-12 text-primary" />
        <h2 className="mt-4 text-2xl font-bold">{t("rating.thanks", { name: booking.first_name })}</h2>
        <p className="mt-2 text-muted-foreground">{t("rating.thanksBody")}</p>
        <Link to="/"><Button className="mt-6">{t("common.backHome")}</Button></Link>
      </div>
    )
  }

  return (
    <div className="mx-auto w-full max-w-2xl px-4 py-10 sm:px-6">
      <Card>
        <CardHeader>
          <CardTitle>{t("rating.title")}</CardTitle>
          <CardDescription>
            {t("common.reference")} <span className="font-mono">{booking.reference}</span>
          </CardDescription>
        </CardHeader>
        <CardContent className="grid gap-6">
          <StarRow label={t("rating.driver")} value={driverRating} onChange={setDriverRating} />
          <StarRow label={t("rating.service")} value={serviceRating} onChange={setServiceRating} />
          <StarRow label={t("rating.punctuality")} value={punctuality} onChange={setPunctuality} />
          <StarRow label={t("rating.comfort")} value={comfort} onChange={setComfort} />
          <div className="grid gap-2">
            <label className="text-sm font-medium">{t("rating.commentLabel")}</label>
            <Textarea
              value={comment}
              onChange={(e) => setComment(e.target.value)}
              placeholder={t("rating.commentPh")}
              rows={4}
            />
          </div>
          <Button onClick={submit} disabled={submitting} size="lg">
            {submitting && <Loader2 className="mr-2 size-4 animate-spin" />}
            {t("rating.submit")}
          </Button>
        </CardContent>
      </Card>
    </div>
  )
}

function StarRow({
  label,
  value,
  onChange,
}: {
  label: string
  value: number
  onChange: (v: number) => void
}) {
  return (
    <div className="flex items-center justify-between">
      <span className="text-sm font-medium">{label}</span>
      <div className="flex gap-1">
        {[1, 2, 3, 4, 5].map((n) => (
          <button
            key={n}
            type="button"
            onClick={() => onChange(n)}
            className="rounded p-1 transition-colors hover:bg-muted"
            aria-label={`${n} star${n > 1 ? "s" : ""}`}
          >
            <Star
              className={
                n <= value
                  ? "size-6 fill-[color:var(--gold)] text-[color:var(--gold)]"
                  : "size-6 text-muted-foreground"
              }
            />
          </button>
        ))}
      </div>
    </div>
  )
}
