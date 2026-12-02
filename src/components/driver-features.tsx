import { useEffect, useRef, useState } from "react"
import { toast } from "sonner"
import jsQR from "jsqr"
import SignatureCanvas from "react-signature-canvas"
import {
  Camera,
  MapPin,
  Signature as SignatureIcon,
  Wallet,
  Loader as Loader2,
  Download,
  Car,
  Bell,
  BellRing,
  CircleCheck as CheckCircle,
} from "lucide-react"
import jsPDF from "jspdf"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { Switch } from "@/components/ui/switch"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Badge } from "@/components/ui/badge"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Tabs, TabsList, TabsTrigger, TabsContent } from "@/components/ui/tabs"
import { supabase } from "@/lib/supabase"

type T = (k: string) => string

export function QrScanDialog({
  token,
  t,
  onScan,
}: {
  token: string
  t: T
  onScan: (ref: string) => Promise<void>
}) {
  const [open, setOpen] = useState(false)
  const videoRef = useRef<HTMLVideoElement | null>(null)
  const canvasRef = useRef<HTMLCanvasElement | null>(null)
  const streamRef = useRef<MediaStream | null>(null)
  const loopRef = useRef<number | null>(null)
  const [scanning, setScanning] = useState(false)

  async function start() {
    try {
      const stream = await navigator.mediaDevices.getUserMedia({
        video: { facingMode: "environment" },
      })
      streamRef.current = stream
      if (videoRef.current) {
        videoRef.current.srcObject = stream
        await videoRef.current.play()
      }
      setScanning(true)
      tick()
    } catch {
      toast.error(t("driver.portal.cameraErr"))
    }
  }

  function stop() {
    setScanning(false)
    if (loopRef.current) cancelAnimationFrame(loopRef.current)
    if (streamRef.current) {
      streamRef.current.getTracks().forEach((tr) => tr.stop())
      streamRef.current = null
    }
  }

  function tick() {
    if (!videoRef.current || !canvasRef.current) return
    const v = videoRef.current
    const c = canvasRef.current
    if (v.readyState === v.HAVE_ENOUGH_DATA) {
      c.width = v.videoWidth
      c.height = v.videoHeight
      const ctx = c.getContext("2d")
      if (!ctx) return
      ctx.drawImage(v, 0, 0, c.width, c.height)
      const img = ctx.getImageData(0, 0, c.width, c.height)
      const code = jsQR(img.data, c.width, c.height)
      if (code && code.data) {
        try {
          const obj = JSON.parse(code.data)
          if (obj && obj.ref) {
            stop()
            setOpen(false)
            handleScan(obj.ref)
            return
          }
        } catch {
          if (code.data.length < 24) {
            stop()
            setOpen(false)
            handleScan(code.data)
            return
          }
        }
      }
    }
    loopRef.current = requestAnimationFrame(tick)
  }

  async function handleScan(ref: string) {
    const { data, error } = await supabase.rpc("driver_scan_ticket", {
      p_token: token,
      p_reference: ref,
    })
    const res = data as { ok: boolean; error?: string } | null
    if (error || !res?.ok) {
      // Fixed message only: backend error codes are internal detail.
      toast.error(t("driver.portal.scanErr"))
      return
    }
    toast.success(t("driver.portal.scanOk"))
    await onScan(ref)
  }

  useEffect(() => {
    if (!open) stop()
  }, [open])

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button variant="outline" size="sm">
          <Camera className="mr-2 size-4" /> {t("driver.portal.scanQr")}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t("driver.portal.scanQr")}</DialogTitle>
          <DialogDescription>{t("driver.portal.scanDesc")}</DialogDescription>
        </DialogHeader>
        <div className="relative aspect-square w-full overflow-hidden rounded-lg bg-black">
          <video ref={videoRef} className="h-full w-full object-cover" playsInline muted />
          <canvas ref={canvasRef} className="hidden" />
        </div>
        <DialogFooter>
          {!scanning ? (
            <Button onClick={start}>{t("driver.portal.startScan")}</Button>
          ) : (
            <Button variant="outline" onClick={stop}>
              {t("driver.portal.stopScan")}
            </Button>
          )}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

export function GpsBroadcast({ token, activeTripId, t }: { token: string; activeTripId: string | null; t: T }) {
  const [active, setActive] = useState(false)
  const [last, setLast] = useState<{ lat: number; lon: number; at: Date } | null>(null)
  const watchIdRef = useRef<number | null>(null)

  useEffect(() => {
    return () => {
      if (watchIdRef.current !== null) {
        navigator.geolocation.clearWatch(watchIdRef.current)
      }
    }
  }, [])

  function toggle(v: boolean) {
    setActive(v)
    if (v) {
      if (!navigator.geolocation) {
        toast.error(t("driver.portal.gpsUnsupported"))
        setActive(false)
        return
      }
      watchIdRef.current = navigator.geolocation.watchPosition(
        async (pos) => {
          const lat = pos.coords.latitude
          const lon = pos.coords.longitude
          setLast({ lat, lon, at: new Date() })
          await supabase.rpc("driver_push_location", {
            p_token: token,
            p_trip_id: activeTripId,
            p_lat: lat,
            p_lng: lon,
            p_accuracy: pos.coords.accuracy || 0,
            p_speed: pos.coords.speed ? pos.coords.speed * 3.6 : 0,
            p_heading: pos.coords.heading || 0,
          })
        },
        () => toast.error(t("driver.portal.gpsErr")),
        { enableHighAccuracy: true, maximumAge: 10000, timeout: 15000 }
      )
    } else if (watchIdRef.current !== null) {
      navigator.geolocation.clearWatch(watchIdRef.current)
      watchIdRef.current = null
    }
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2 text-base">
          <MapPin className="size-5 text-primary" /> {t("driver.portal.gpsTitle")}
        </CardTitle>
      </CardHeader>
      <CardContent className="flex flex-col gap-3">
        <div className="flex items-center justify-between">
          <span className="text-sm text-muted-foreground">
            {active ? t("driver.portal.gpsOn") : t("driver.portal.gpsOff")}
          </span>
          <Switch checked={active} onCheckedChange={toggle} />
        </div>
        {last && (
          <p className="text-xs text-muted-foreground">
            {last.lat.toFixed(5)}, {last.lon.toFixed(5)} — {last.at.toLocaleTimeString()}
          </p>
        )}
      </CardContent>
    </Card>
  )
}

type Earnings = {
  ok: boolean
  total_pending: number
  total_paid: number
  this_month: number
  items: Array<{
    id: string
    amount: number
    status: string
    created_at: string
    paid_at: string | null
    note: string | null
  }>
}

export function EarningsPanel({ token, t }: { token: string; t: T }) {
  const [data, setData] = useState<Earnings | null>(null)
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    async function load() {
      const { data: res } = await supabase.rpc("driver_earnings_summary", { p_token: token })
      setData((res as Earnings) || null)
      setLoading(false)
    }
    load()
  }, [token])

  if (loading) {
    return (
      <div className="flex items-center justify-center py-10">
        <Loader2 className="size-5 animate-spin text-primary" />
      </div>
    )
  }

  if (!data || !data.ok) {
    return (
      <Card>
        <CardContent className="py-6 text-center text-sm text-muted-foreground">
          {t("driver.portal.noEarnings")}
        </CardContent>
      </Card>
    )
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2 text-base">
          <Wallet className="size-5 text-primary" /> {t("driver.portal.earnings")}
        </CardTitle>
      </CardHeader>
      <CardContent className="grid gap-3 text-sm">
        <Row label={t("driver.portal.earningsPaid")} value={formatFcfa(data.total_paid)} />
        <Row label={t("driver.portal.earningsPending")} value={formatFcfa(data.total_pending)} strong />
        <Row label={t("driver.portal.earningsRecent")} value={formatFcfa(data.this_month)} />
        {data.items && data.items.length > 0 && (
          <div className="mt-2 space-y-1">
            {data.items.slice(0, 7).map((d) => (
              <div key={d.id} className="flex items-center justify-between text-xs">
                <span className="text-muted-foreground">
                  {new Date(d.created_at).toLocaleDateString()}
                </span>
                <span className="font-mono">
                  {formatFcfa(d.amount)} — {d.status}
                </span>
              </div>
            ))}
          </div>
        )}
      </CardContent>
    </Card>
  )
}

function Row({ label, value, strong }: { label: string; value: string; strong?: boolean }) {
  return (
    <div className="flex items-center justify-between">
      <span className="text-muted-foreground">{label}</span>
      <span className={strong ? "text-base font-bold text-primary" : "font-medium"}>{value}</span>
    </div>
  )
}

function formatFcfa(n: number): string {
  const v = Math.round(n || 0)
  return `${v.toString().replace(/\B(?=(\d{3})+(?!\d))/g, " ")} FCFA`
}

export function ManifestPdfButton({
  trip,
  manifest,
  t,
}: {
  trip: { trip_date: string; departure_time: string; direction: string }
  manifest: Array<{
    booking_reference: string
    first_name: string
    last_name: string
    whatsapp: string
    location_name: string
    baggage_count: number
    urgent: boolean
    notes: string
  }>
  t: T
}) {
  function generate() {
    const doc = new jsPDF()
    doc.setFont("helvetica", "bold")
    doc.setFontSize(16)
    doc.text("Manifest — Le Transporteur VIP", 14, 18)
    doc.setFont("helvetica", "normal")
    doc.setFontSize(10)
    doc.text(`${trip.direction} — ${trip.trip_date} ${trip.departure_time}`, 14, 26)

    let y = 38
    doc.setFontSize(9)
    doc.setFont("helvetica", "bold")
    doc.text("Ref", 14, y)
    doc.text("Name", 36, y)
    doc.text("WhatsApp", 84, y)
    doc.text("Pickup", 120, y)
    doc.text("Bags", 170, y)
    doc.setFont("helvetica", "normal")
    y += 4
    doc.line(14, y, 196, y)
    y += 6

    manifest.forEach((m) => {
      if (y > 280) {
        doc.addPage()
        y = 20
      }
      doc.text(m.booking_reference, 14, y)
      doc.text(`${m.first_name} ${m.last_name}`.slice(0, 24), 36, y)
      doc.text(m.whatsapp.slice(0, 18), 84, y)
      doc.text((m.location_name || "").slice(0, 22), 120, y)
      doc.text(String(m.baggage_count || 0), 170, y)
      y += 6
      if (m.notes) {
        doc.setTextColor(100)
        doc.text(`  ${m.notes}`.slice(0, 120), 14, y)
        doc.setTextColor(0)
        y += 5
      }
    })

    doc.save(`manifest-${trip.trip_date}.pdf`)
  }

  return (
    <Button size="sm" variant="outline" onClick={generate}>
      <Download className="mr-2 size-4" /> {t("driver.portal.manifestPdf")}
    </Button>
  )
}

export function SignatureDialog({
  token,
  tripId,
  t,
}: {
  token: string
  tripId: string
  t: T
}) {
  const [open, setOpen] = useState(false)
  const [name, setName] = useState("")
  const [sending, setSending] = useState(false)
  const [mode, setMode] = useState<"draw" | "upload">("draw")
  const [uploadedDataUrl, setUploadedDataUrl] = useState<string>("")
  const sigRef = useRef<SignatureCanvas | null>(null)

  async function handleFile(file: File) {
    if (!file.type.startsWith("image/")) {
      toast.error(t("driver.portal.sigErr"))
      return
    }
    const reader = new FileReader()
    reader.onload = () => {
      const img = new Image()
      img.onload = () => {
        const maxW = 900
        const maxH = 300
        let w = img.width
        let h = img.height
        const ratio = Math.min(maxW / w, maxH / h, 1)
        w = Math.round(w * ratio)
        h = Math.round(h * ratio)
        const canvas = document.createElement("canvas")
        canvas.width = w
        canvas.height = h
        const ctx = canvas.getContext("2d")
        if (!ctx) return
        ctx.fillStyle = "#ffffff"
        ctx.fillRect(0, 0, w, h)
        ctx.drawImage(img, 0, 0, w, h)
        setUploadedDataUrl(canvas.toDataURL("image/png"))
      }
      img.src = reader.result as string
    }
    reader.readAsDataURL(file)
  }

  async function submit() {
    let dataUrl = ""
    if (mode === "draw") {
      if (!sigRef.current || sigRef.current.isEmpty()) {
        toast.error(t("driver.portal.sigEmpty"))
        return
      }
      dataUrl = sigRef.current.toDataURL("image/png")
    } else {
      if (!uploadedDataUrl) {
        toast.error(t("driver.portal.sigEmpty"))
        return
      }
      dataUrl = uploadedDataUrl
    }
    setSending(true)
    const signature = name ? `${name}:${dataUrl}` : dataUrl
    const { data, error } = await supabase.rpc("driver_sign_manifest", {
      p_token: token,
      p_trip_id: tripId,
      p_signature: signature,
    })
    setSending(false)
    const res = data as { ok: boolean } | null
    if (error || !res?.ok) {
      toast.error(t("driver.portal.sigErr"))
      return
    }
    toast.success(t("driver.portal.sigOk"))
    setOpen(false)
    sigRef.current?.clear()
    setUploadedDataUrl("")
    setName("")
  }

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button size="sm" variant="outline">
          <SignatureIcon className="mr-2 size-4" /> {t("driver.portal.sign")}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t("driver.portal.sign")}</DialogTitle>
          <DialogDescription>{t("driver.portal.signDesc")}</DialogDescription>
        </DialogHeader>
        <div className="grid gap-3">
          <input
            className="rounded-md border bg-background px-3 py-2 text-sm"
            placeholder={t("driver.portal.signName")}
            value={name}
            onChange={(e) => setName(e.target.value)}
          />
          <Tabs value={mode} onValueChange={(v) => setMode(v as "draw" | "upload")}>
            <TabsList className="grid w-full grid-cols-2">
              <TabsTrigger value="draw">Dessiner</TabsTrigger>
              <TabsTrigger value="upload">Importer une image</TabsTrigger>
            </TabsList>
            <TabsContent value="draw" className="grid gap-2">
              <div className="overflow-hidden rounded-md border bg-white">
                <SignatureCanvas
                  ref={sigRef}
                  canvasProps={{ width: 450, height: 180, className: "w-full" }}
                />
              </div>
              <Button variant="outline" size="sm" onClick={() => sigRef.current?.clear()}>
                {t("driver.portal.signClear")}
              </Button>
            </TabsContent>
            <TabsContent value="upload" className="grid gap-2">
              <input
                type="file"
                accept="image/png,image/jpeg,image/webp"
                className="rounded-md border bg-background px-3 py-2 text-sm"
                onChange={(e) => {
                  const f = e.target.files?.[0]
                  if (f) handleFile(f)
                }}
              />
              {uploadedDataUrl && (
                <div className="overflow-hidden rounded-md border bg-white p-2">
                  <img src={uploadedDataUrl} alt="signature" className="mx-auto max-h-40" />
                </div>
              )}
              {uploadedDataUrl && (
                <Button variant="outline" size="sm" onClick={() => setUploadedDataUrl("")}>
                  {t("driver.portal.signClear")}
                </Button>
              )}
            </TabsContent>
          </Tabs>
        </div>
        <DialogFooter>
          <Button onClick={submit} disabled={sending}>
            {sending && <Loader2 className="mr-2 size-4 animate-spin" />}
            {t("driver.portal.signSubmit")}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

type VehicleOption = { id: string; label: string; status: string }

export function VehicleConfirmDialog({
  token,
  tripId,
  t,
  onConfirmed,
}: {
  token: string
  tripId: string
  t: T
  onConfirmed?: () => void
}) {
  const [open, setOpen] = useState(false)
  const [loading, setLoading] = useState(false)
  const [vehicles, setVehicles] = useState<VehicleOption[]>([])
  const [currentPlannedId, setCurrentPlannedId] = useState<string | null>(null)
  const [currentPlannedLabel, setCurrentPlannedLabel] = useState<string>("")
  const [currentActualId, setCurrentActualId] = useState<string | null>(null)
  const [selected, setSelected] = useState<string>("")
  const [sending, setSending] = useState(false)

  useEffect(() => {
    if (!open) return
    let cancelled = false
    ;(async () => {
      setLoading(true)
      const [{ data: veh }, { data: current }] = await Promise.all([
        supabase.rpc("admin_list_active_vehicles"),
        supabase.rpc("get_driver_trip_vehicles", { p_token: token, p_trip_id: tripId }),
      ])
      if (cancelled) return
      const list = (veh as VehicleOption[] | null) || []
      if (list.length === 0) {
        const { data: pub } = await supabase
          .from("vehicles")
          .select("id, make, model, plate, status")
          .in("status", ["active", "maintenance"])
          .order("make")
        setVehicles(
          (pub || []).map((v: { id: string; make: string; model: string; plate: string; status: string }) => ({
            id: v.id,
            label: `${v.make || ""} ${v.model || ""} (${v.plate || ""})`.trim(),
            status: v.status,
          }))
        )
      } else {
        setVehicles(list)
      }
      const row = (current as Array<{
        vehicle_planned_id: string | null
        vehicle_planned_label: string | null
        vehicle_actual_id: string | null
        vehicle_actual_label: string | null
      }> | null)?.[0]
      if (row) {
        setCurrentPlannedId(row.vehicle_planned_id)
        setCurrentPlannedLabel(row.vehicle_planned_label || "")
        setCurrentActualId(row.vehicle_actual_id)
        setSelected(row.vehicle_actual_id || row.vehicle_planned_id || "")
      }
      setLoading(false)
    })()
    return () => {
      cancelled = true
    }
  }, [open, token, tripId])

  async function submit() {
    if (!selected) return
    setSending(true)
    const { data, error } = await supabase.rpc("driver_confirm_vehicle_actual", {
      p_token: token,
      p_trip_id: tripId,
      p_vehicle_actual_id: selected,
    })
    setSending(false)
    const res = data as { ok: boolean; error?: string } | null
    if (error || !res?.ok) {
      toast.error(t("driver.portal.vehicleConfirmErr"))
      return
    }
    toast.success(t("driver.portal.vehicleConfirmOk"))
    setOpen(false)
    onConfirmed?.()
  }

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button size="sm" variant="outline">
          <Car className="mr-1 size-4" />
          {currentActualId ? t("driver.portal.vehicleChange") : t("driver.portal.vehicleConfirm")}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t("driver.portal.vehicleConfirmTitle")}</DialogTitle>
          <DialogDescription>{t("driver.portal.vehicleConfirmDesc")}</DialogDescription>
        </DialogHeader>
        <div className="grid gap-3">
          {currentPlannedId && (
            <div className="rounded-md border bg-muted/40 p-3 text-sm">
              <div className="text-xs text-muted-foreground">{t("driver.portal.vehiclePlanned")}</div>
              <div className="mt-1 font-medium">{currentPlannedLabel || "-"}</div>
            </div>
          )}
          {loading ? (
            <div className="flex items-center gap-2 text-sm text-muted-foreground">
              <Loader2 className="size-4 animate-spin" /> {t("common.loading")}
            </div>
          ) : (
            <Select value={selected} onValueChange={setSelected}>
              <SelectTrigger aria-label={t("driver.portal.vehicleConfirmTitle")}>
                <SelectValue placeholder={t("driver.portal.vehicleChoose")} />
              </SelectTrigger>
              <SelectContent>
                {vehicles.map((v) => (
                  <SelectItem key={v.id} value={v.id}>
                    {v.label} {v.status === "maintenance" ? `- ${t("driver.portal.vehicleMaintenance")}` : ""}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          )}
        </div>
        <DialogFooter>
          <Button onClick={submit} disabled={sending || !selected}>
            {sending && <Loader2 className="mr-2 size-4 animate-spin" />}
            <CheckCircle className="mr-1 size-4" />
            {t("driver.portal.vehicleConfirmSubmit")}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

type DriverNotification = {
  id: string
  kind: string
  title: string
  body: string
  metadata: Record<string, unknown>
  read_at: string | null
  created_at: string
}

export function NotificationsBell({ token, t }: { token: string; t: T }) {
  const [open, setOpen] = useState(false)
  const [items, setItems] = useState<DriverNotification[]>([])
  const unread = items.filter((i) => !i.read_at).length

  async function load() {
    const { data } = await supabase.rpc("driver_list_notifications", {
      p_token: token,
      p_limit: 30,
    })
    setItems((data as DriverNotification[] | null) || [])
  }

  useEffect(() => {
    load()
    const id = window.setInterval(load, 60_000)
    return () => window.clearInterval(id)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [token])

  async function markRead(id: string) {
    await supabase.rpc("driver_mark_notification_read", {
      p_token: token,
      p_notification_id: id,
    })
    setItems((prev) => prev.map((n) => (n.id === id ? { ...n, read_at: new Date().toISOString() } : n)))
  }

  return (
    <Dialog open={open} onOpenChange={(v) => { setOpen(v); if (v) load() }}>
      <DialogTrigger asChild>
        <Button size="icon" variant="outline" className="relative" aria-label={t("driver.portal.notifications")}>
          {unread > 0 ? <BellRing className="size-4" /> : <Bell className="size-4" />}
          {unread > 0 && (
            <Badge
              variant="destructive"
              className="absolute -right-1 -top-1 h-4 min-w-4 justify-center px-1 text-[10px]"
            >
              {unread}
            </Badge>
          )}
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>{t("driver.portal.notifications")}</DialogTitle>
          <DialogDescription>{t("driver.portal.notificationsDesc")}</DialogDescription>
        </DialogHeader>
        <ScrollArea className="h-[60vh] pr-3">
          {items.length === 0 ? (
            <p className="py-8 text-center text-sm text-muted-foreground">
              {t("driver.portal.notificationsEmpty")}
            </p>
          ) : (
            <ul className="space-y-2">
              {items.map((n) => (
                <li
                  key={n.id}
                  className={
                    "rounded-md border p-3 text-sm " +
                    (n.read_at ? "bg-background" : "bg-accent/40")
                  }
                >
                  <div className="flex items-start justify-between gap-2">
                    <div className="min-w-0">
                      <div className="font-medium">{n.title}</div>
                      <div className="text-muted-foreground">{n.body}</div>
                      <div className="mt-1 text-xs text-muted-foreground">
                        {new Date(n.created_at).toLocaleString()}
                      </div>
                    </div>
                    {!n.read_at && (
                      <Button size="sm" variant="ghost" onClick={() => markRead(n.id)}>
                        <CheckCircle className="size-4" />
                      </Button>
                    )}
                  </div>
                </li>
              ))}
            </ul>
          )}
        </ScrollArea>
      </DialogContent>
    </Dialog>
  )
}
