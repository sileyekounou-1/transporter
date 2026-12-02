import { useEffect, useState } from "react"
import { Loader as Loader2, Star, MessageSquare, Flag } from "lucide-react"
import { toast } from "sonner"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog"
import { Textarea } from "@/components/ui/textarea"
import { Label } from "@/components/ui/label"
import { supabase } from "@/lib/supabase"
import { useI18n } from "@/lib/i18n"

type PublicReview = {
  id: string
  driver_rating: number | null
  service_rating: number | null
  punctuality: number | null
  comfort: number | null
  comment: string | null
  created_at: string
  driver_first_name: string | null
  driver_last_name: string | null
  response: string | null
}

export default function ReviewsPage() {
  const { t } = useI18n()
  const [reviews, setReviews] = useState<PublicReview[]>([])
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    async function load() {
      const { data } = await supabase.rpc("public_reviews", { p_limit: 30 })
      setReviews((data as PublicReview[]) || [])
      setLoading(false)
    }
    load()
  }, [])

  if (loading) {
    return (
      <div className="flex min-h-[50vh] items-center justify-center">
        <Loader2 className="size-6 animate-spin text-primary" />
      </div>
    )
  }

  return (
    <div className="mx-auto w-full max-w-4xl px-4 py-10 sm:px-6">
      <div className="mb-8 text-center">
        <h1 className="text-4xl font-extrabold tracking-tight">{t("reviews.public.title")}</h1>
        <p className="mt-2 text-muted-foreground">{t("reviews.public.desc")}</p>
      </div>

      {reviews.length === 0 ? (
        <Card>
          <CardContent className="py-12 text-center text-sm text-muted-foreground">
            {t("reviews.public.empty")}
          </CardContent>
        </Card>
      ) : (
        <div className="grid gap-4">
          {reviews.map((r) => (
            <ReviewCard key={r.id} r={r} t={t} />
          ))}
        </div>
      )}
    </div>
  )
}

function ReviewCard({ r, t }: { r: PublicReview; t: (k: string) => string }) {
  const ratings = [r.driver_rating, r.service_rating, r.punctuality, r.comfort].filter(
    (n): n is number => typeof n === "number" && n > 0
  )
  const avg = ratings.length > 0 ? Math.round(ratings.reduce((a, b) => a + b, 0) / ratings.length) : 0
  const driverName = [r.driver_first_name, r.driver_last_name].filter(Boolean).join(" ").trim()

  return (
    <Card>
      <CardHeader>
        <div className="flex items-start justify-between gap-3">
          <div>
            <CardTitle className="flex items-center gap-2 text-base">
              {Array.from({ length: 5 }).map((_, i) => (
                <Star
                  key={i}
                  className={
                    i < avg
                      ? "size-4 fill-amber-400 text-amber-400"
                      : "size-4 text-muted-foreground"
                  }
                />
              ))}
            </CardTitle>
            <CardDescription>
              {new Date(r.created_at).toLocaleDateString()}
              {driverName ? ` — ${driverName}` : ""}
            </CardDescription>
          </div>
          <FlagButton reviewId={r.id} t={t} />
        </div>
      </CardHeader>
      <CardContent className="grid gap-3 text-sm">
        {r.comment && <p>{r.comment}</p>}
        {r.response && (
          <div className="rounded-lg border bg-muted/40 p-3">
            <div className="mb-1 flex items-center gap-2 text-xs font-semibold">
              <MessageSquare className="size-3" /> {t("reviews.public.driverResponse")}
            </div>
            <p className="text-muted-foreground">{r.response}</p>
          </div>
        )}
      </CardContent>
    </Card>
  )
}

function FlagButton({ reviewId, t }: { reviewId: string; t: (k: string) => string }) {
  const [open, setOpen] = useState(false)
  const [reason, setReason] = useState("")
  const [sending, setSending] = useState(false)

  async function submit() {
    setSending(true)
    const { error } = await supabase.rpc("flag_review", {
      p_rating_id: reviewId,
      p_reason: reason.trim(),
    })
    setSending(false)
    if (error) {
      toast.error("Error")
      return
    }
    toast.success(t("reviews.flagOk"))
    setOpen(false)
    setReason("")
  }

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button size="sm" variant="ghost">
          <Flag className="size-4" />
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t("reviews.flag")}</DialogTitle>
          <DialogDescription>{t("reviews.flagReason")}</DialogDescription>
        </DialogHeader>
        <Label>{t("reviews.flagReason")}</Label>
        <Textarea value={reason} onChange={(e) => setReason(e.target.value)} />
        <DialogFooter>
          <Button onClick={submit} disabled={sending || !reason.trim()}>
            {sending && <Loader2 className="mr-2 size-4 animate-spin" />}
            {t("reviews.flag")}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}
