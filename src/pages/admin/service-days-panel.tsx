import { useState, useEffect, useMemo } from "react"
import {
  format,
  startOfMonth,
  endOfMonth,
  eachDayOfInterval,
  getDay,
  addMonths,
  subMonths,
  isSameMonth,
  isBefore,
  startOfDay,
} from "date-fns"
import { fr } from "date-fns/locale"
import { supabase } from "@/lib/supabase"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Badge } from "@/components/ui/badge"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import {
  Dialog,
  DialogContent,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import {
  ChevronLeft,
  ChevronRight,
  Plus,
  Trash2,
  CalendarDays,
} from "lucide-react"
import { toast } from "sonner"
import { cn } from "@/lib/utils"

type DirectionValue = "both" | "cotonou_to_lome" | "lome_to_cotonou"
type FormulaValue = "both" | "covoiturage" | "privatisation"

interface DisabledDay {
  id: string
  day: string
  reason: string | null
  direction: string | null
  formula: string | null
  created_at: string
}

function directionLabel(direction: string | null): string {
  if (direction === "cotonou_to_lome") return "Cotonou \u2192 Lom\u00e9"
  if (direction === "lome_to_cotonou") return "Lom\u00e9 \u2192 Cotonou"
  return "Toutes directions"
}

function formulaLabel(formula: string | null): string {
  if (formula === "covoiturage") return "F1 Confort"
  if (formula === "privatisation") return "F2 VIP"
  return "Toutes formules"
}

function closureStatusBadge(closures: DisabledDay[]) {
  if (closures.length === 0) return null

  const hasFullClose = closures.some((c) => c.direction === null && c.formula === null)
  if (hasFullClose) {
    return <Badge variant="destructive" className="text-[10px] px-1 py-0">Fermé</Badge>
  }

  return <Badge variant="secondary" className="text-[10px] px-1 py-0">Partiel</Badge>
}

const WEEKDAY_HEADERS = ["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"]

export function ServiceDaysPanel() {
  const [currentMonth, setCurrentMonth] = useState(startOfMonth(new Date()))
  const [disabledDays, setDisabledDays] = useState<DisabledDay[]>([])
  const [selectedDate, setSelectedDate] = useState<string | null>(null)
  const [showAddDialog, setShowAddDialog] = useState(false)
  const [newDirection, setNewDirection] = useState<DirectionValue>("both")
  const [newFormula, setNewFormula] = useState<FormulaValue>("both")
  const [newReason, setNewReason] = useState("")
  const [adding, setAdding] = useState(false)

  async function fetchMonth() {
    const from = format(startOfMonth(currentMonth), "yyyy-MM-dd")
    const to = format(endOfMonth(currentMonth), "yyyy-MM-dd")
    const { data, error } = await supabase
      .from("trip_day_disabled")
      .select("*")
      .gte("day", from)
      .lte("day", to)
      .order("day")
    if (error) return toast.error("Erreur lors du chargement")
    setDisabledDays(data ?? [])
  }

  useEffect(() => { fetchMonth() }, [currentMonth])

  const closuresByDay = useMemo(() => {
    const map: Record<string, DisabledDay[]> = {}
    for (const d of disabledDays) {
      if (!map[d.day]) map[d.day] = []
      map[d.day].push(d)
    }
    return map
  }, [disabledDays])

  const days = useMemo(() => {
    const monthStart = startOfMonth(currentMonth)
    const monthEnd = endOfMonth(currentMonth)
    const allDays = eachDayOfInterval({ start: monthStart, end: monthEnd })
    const startWeekday = getDay(monthStart)
    const offset = startWeekday === 0 ? 6 : startWeekday - 1
    return { allDays, offset }
  }, [currentMonth])

  const selectedClosures = selectedDate ? closuresByDay[selectedDate] ?? [] : []

  function openDayDetail(dateStr: string) {
    setSelectedDate(dateStr)
  }

  function openAddForDate(dateStr: string) {
    setSelectedDate(dateStr)
    setNewDirection("both")
    setNewFormula("both")
    setNewReason("")
    setShowAddDialog(true)
  }

  async function handleAdd() {
    if (!selectedDate) return
    setAdding(true)
    const { error } = await supabase.from("trip_day_disabled").insert({
      day: selectedDate,
      reason: newReason.trim() || null,
      direction: newDirection === "both" ? null : newDirection,
      formula: newFormula === "both" ? null : newFormula,
    })
    setAdding(false)
    if (error) {
      if (error.code === "23505") {
        toast.error("Cette fermeture existe déjà pour ce jour")
      } else {
        toast.error("Erreur lors de l'ajout")
      }
      return
    }
    toast.success("Jour fermé ajouté")
    setShowAddDialog(false)
    fetchMonth()
  }

  async function handleRemove(d: DisabledDay) {
    const { error } = await supabase.from("trip_day_disabled").delete().eq("id", d.id)
    if (error) return toast.error("Erreur lors de la suppression")
    toast.success("Jour réactivé")
    fetchMonth()
  }

  const today = startOfDay(new Date())

  return (
    <div className="space-y-6">
      <div>
        <h2 className="text-2xl font-semibold tracking-tight flex items-center gap-2">
          <CalendarDays className="size-6 text-primary" />
          Jours de service
        </h2>
        <p className="text-muted-foreground">
          Ouvrez ou fermez les jours d'opération par direction et par formule.
          Cliquez sur un jour pour voir ses fermetures ou en ajouter.
        </p>
      </div>

      {/* Month navigation */}
      <Card>
        <CardHeader className="pb-2">
          <div className="flex items-center justify-between">
            <Button variant="outline" size="icon" onClick={() => setCurrentMonth(subMonths(currentMonth, 1))}>
              <ChevronLeft className="size-4" />
            </Button>
            <CardTitle className="capitalize">
              {format(currentMonth, "MMMM yyyy", { locale: fr })}
            </CardTitle>
            <Button variant="outline" size="icon" onClick={() => setCurrentMonth(addMonths(currentMonth, 1))}>
              <ChevronRight className="size-4" />
            </Button>
          </div>
        </CardHeader>
        <CardContent>
          {/* Weekday headers */}
          <div className="grid grid-cols-7 gap-1 mb-1">
            {WEEKDAY_HEADERS.map((d) => (
              <div key={d} className="text-center text-xs font-medium text-muted-foreground py-1">
                {d}
              </div>
            ))}
          </div>
          {/* Day grid */}
          <div className="grid grid-cols-7 gap-1">
            {Array.from({ length: days.offset }).map((_, i) => (
              <div key={`empty-${i}`} />
            ))}
            {days.allDays.map((day) => {
              const dateStr = format(day, "yyyy-MM-dd")
              const closures = closuresByDay[dateStr] ?? []
              const isPast = isBefore(day, today) && !isSameMonth(day, today) ? false : isBefore(day, today)
              const isToday = dateStr === format(today, "yyyy-MM-dd")
              const hasFullClose = closures.some((c) => c.direction === null && c.formula === null)
              const hasPartial = closures.length > 0 && !hasFullClose

              return (
                <button
                  key={dateStr}
                  onClick={() => openDayDetail(dateStr)}
                  className={cn(
                    "relative flex flex-col items-center justify-start gap-0.5 rounded-md border p-1 text-sm transition-colors min-h-[52px]",
                    "hover:bg-accent hover:text-accent-foreground",
                    isPast && "opacity-50",
                    isToday && "ring-2 ring-primary",
                    hasFullClose && "bg-destructive/10 border-destructive/30",
                    hasPartial && "bg-amber-500/10 border-amber-500/30",
                    !hasFullClose && !hasPartial && "bg-card",
                    selectedDate === dateStr && "ring-2 ring-ring"
                  )}
                >
                  <span className={cn("font-medium text-xs", isToday && "text-primary font-bold")}>
                    {format(day, "d")}
                  </span>
                  {closureStatusBadge(closures)}
                </button>
              )
            })}
          </div>

          {/* Legend */}
          <div className="mt-4 flex flex-wrap gap-4 text-xs text-muted-foreground">
            <div className="flex items-center gap-1.5">
              <div className="size-3 rounded-sm bg-card border" />
              Ouvert
            </div>
            <div className="flex items-center gap-1.5">
              <div className="size-3 rounded-sm bg-amber-500/10 border border-amber-500/30" />
              Fermeture partielle
            </div>
            <div className="flex items-center gap-1.5">
              <div className="size-3 rounded-sm bg-destructive/10 border border-destructive/30" />
              Fermé
            </div>
          </div>
        </CardContent>
      </Card>

      {/* Day detail panel */}
      {selectedDate && (
        <Card>
          <CardHeader>
            <div className="flex items-center justify-between">
              <CardTitle className="text-lg">
                {format(new Date(selectedDate + "T00:00:00"), "EEEE d MMMM yyyy", { locale: fr })}
              </CardTitle>
              <Button size="sm" onClick={() => openAddForDate(selectedDate)}>
                <Plus className="mr-2 size-4" /> Ajouter une fermeture
              </Button>
            </div>
          </CardHeader>
          <CardContent>
            {selectedClosures.length === 0 ? (
              <p className="text-sm text-muted-foreground">
                Ce jour est entièrement ouvert. Cliquez sur "Ajouter une fermeture" pour désactiver le service.
              </p>
            ) : (
              <div className="space-y-2">
                {selectedClosures.map((c, i) => (
                  <div
                    key={i}
                    className="flex items-center justify-between rounded-lg border p-3"
                  >
                    <div className="flex flex-wrap gap-2">
                      <Badge variant="outline">{directionLabel(c.direction)}</Badge>
                      <Badge variant="outline">{formulaLabel(c.formula)}</Badge>
                      {c.reason && (
                        <span className="text-sm text-muted-foreground">
                          &mdash; {c.reason}
                        </span>
                      )}
                    </div>
                    <Button
                      variant="ghost"
                      size="icon"
                      onClick={() => handleRemove(c)}
                      title="Réactiver"
                    >
                      <Trash2 className="size-4 text-destructive" />
                    </Button>
                  </div>
                ))}
              </div>
            )}
          </CardContent>
        </Card>
      )}

      {/* Add closure dialog */}
      <Dialog open={showAddDialog} onOpenChange={setShowAddDialog}>
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>
              Fermer le {selectedDate && format(new Date(selectedDate + "T00:00:00"), "d MMMM yyyy", { locale: fr })}
            </DialogTitle>
          </DialogHeader>
          <div className="space-y-4">
            <FormField>
              <Label>Direction</Label>
              <Select value={newDirection} onValueChange={(v) => setNewDirection(v as DirectionValue)}>
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="both">Toutes directions</SelectItem>
                  <SelectItem value="cotonou_to_lome">Cotonou &rarr; Lom&eacute;</SelectItem>
                  <SelectItem value="lome_to_cotonou">Lom&eacute; &rarr; Cotonou</SelectItem>
                </SelectContent>
              </Select>
            </FormField>
            <FormField>
              <Label>Formule</Label>
              <Select value={newFormula} onValueChange={(v) => setNewFormula(v as FormulaValue)}>
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="both">Toutes formules</SelectItem>
                  <SelectItem value="covoiturage">F1 Confort Partagé</SelectItem>
                  <SelectItem value="privatisation">F2 Privatisation VIP</SelectItem>
                </SelectContent>
              </Select>
            </FormField>
            <FormField>
              <Label>Raison (optionnel)</Label>
              <Input
                placeholder="Ex: Jour férié"
                value={newReason}
                onChange={(e) => setNewReason(e.target.value)}
              />
            </FormField>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setShowAddDialog(false)}>Annuler</Button>
            <Button onClick={handleAdd} disabled={adding}>
              Fermer ce jour
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
