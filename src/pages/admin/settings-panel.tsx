import { useState, useEffect } from "react"
import { supabase } from "@/lib/supabase"
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Badge } from "@/components/ui/badge"
import {
  Table, TableBody, TableCell, TableHead, TableHeader, TableRow,
} from "@/components/ui/table"
import {
  Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle,
} from "@/components/ui/dialog"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from "@/components/ui/select"
import { Textarea } from "@/components/ui/textarea"
import { FormField } from "@/components/ui/form-field"
import { Plus, Trash2, ToggleLeft, ToggleRight, Pencil } from "lucide-react"
import { toast } from "sonner"

// ─── Types ───────────────────────────────────────────────────────────────────

interface TravelZone {
  id: string
  name: string
  origin_city: string
  destination_city: string
  is_active: boolean
}

interface DepartureTime {
  id: string
  zone_id: string
  departure_time: string
  label: string
  is_active: boolean
  day_type: "weekday" | "sunday"
}

interface WhatsAppTemplate {
  id: string
  step_key: string
  label: string
  template_body: string
  is_active: boolean
}

// ─── Travel Zones Tab ────────────────────────────────────────────────────────

function TravelZonesTab() {
  const [zones, setZones] = useState<TravelZone[]>([])
  const [name, setName] = useState("")
  const [origin, setOrigin] = useState("")
  const [destination, setDestination] = useState("")
  const [loading, setLoading] = useState(false)

  async function fetchZones() {
    const { data, error } = await supabase.from("travel_zones").select("*").order("name")
    if (error) return toast.error("Erreur lors du chargement des zones")
    setZones(data ?? [])
  }

  useEffect(() => { fetchZones() }, [])

  async function handleCreate() {
    if (!name.trim() || !origin.trim() || !destination.trim()) {
      return toast.error("Veuillez remplir tous les champs")
    }
    setLoading(true)
    const { error } = await supabase.from("travel_zones").insert({
      name: name.trim(), origin_city: origin.trim(),
      destination_city: destination.trim(), is_active: true,
    })
    setLoading(false)
    if (error) return toast.error("Erreur lors de la création")
    toast.success("Zone créée avec succès")
    setName(""); setOrigin(""); setDestination("")
    fetchZones()
  }

  async function toggleActive(zone: TravelZone) {
    const { error } = await supabase
      .from("travel_zones").update({ is_active: !zone.is_active }).eq("id", zone.id)
    if (error) return toast.error("Erreur lors de la mise à jour")
    fetchZones()
  }

  async function handleDelete(id: string) {
    const { error } = await supabase.from("travel_zones").delete().eq("id", id)
    if (error) return toast.error("Erreur lors de la suppression")
    toast.success("Zone supprimée")
    fetchZones()
  }

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Ajouter une zone</CardTitle>
        </CardHeader>
        <CardContent>
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
            <FormField>
              <Label>Nom</Label>
              <Input placeholder="Ex: Douala-Yaoundé" value={name} onChange={(e) => setName(e.target.value)} />
            </FormField>
            <FormField>
              <Label>Ville d'origine</Label>
              <Input placeholder="Ex: Douala" value={origin} onChange={(e) => setOrigin(e.target.value)} />
            </FormField>
            <FormField>
              <Label>Ville de destination</Label>
              <Input placeholder="Ex: Yaoundé" value={destination} onChange={(e) => setDestination(e.target.value)} />
            </FormField>
          </div>
          <Button className="mt-4" onClick={handleCreate} disabled={loading}>
            <Plus className="mr-2 size-4" />
            Ajouter
          </Button>
        </CardContent>
      </Card>

      <Card>
        <CardContent className="p-0">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Nom</TableHead>
                <TableHead>Origine</TableHead>
                <TableHead>Destination</TableHead>
                <TableHead>Statut</TableHead>
                <TableHead className="text-right">Actions</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {zones.map((zone) => (
                <TableRow key={zone.id}>
                  <TableCell className="font-medium">{zone.name}</TableCell>
                  <TableCell>{zone.origin_city}</TableCell>
                  <TableCell>{zone.destination_city}</TableCell>
                  <TableCell>
                    <Badge variant={zone.is_active ? "default" : "secondary"}>
                      {zone.is_active ? "Actif" : "Inactif"}
                    </Badge>
                  </TableCell>
                  <TableCell className="text-right">
                    <div className="flex items-center justify-end gap-2">
                      <Button variant="ghost" size="icon" onClick={() => toggleActive(zone)} title={zone.is_active ? "Désactiver" : "Activer"}>
                        {zone.is_active ? <ToggleRight className="size-4 text-primary" /> : <ToggleLeft className="size-4 text-muted-foreground" />}
                      </Button>
                      <Button variant="ghost" size="icon" onClick={() => handleDelete(zone.id)}>
                        <Trash2 className="size-4 text-destructive" />
                      </Button>
                    </div>
                  </TableCell>
                </TableRow>
              ))}
              {zones.length === 0 && (
                <TableRow>
                  <TableCell colSpan={5} className="text-center text-muted-foreground">Aucune zone configurée</TableCell>
                </TableRow>
              )}
            </TableBody>
          </Table>
        </CardContent>
      </Card>
    </div>
  )
}

// ─── Departure Times Tab ─────────────────────────────────────────────────────

function DepartureTimesTab() {
  const [zones, setZones] = useState<TravelZone[]>([])
  const [selectedZoneId, setSelectedZoneId] = useState("")
  const [departures, setDepartures] = useState<DepartureTime[]>([])
  const [time, setTime] = useState("")
  const [label, setLabel] = useState("")
  const [dayType, setDayType] = useState<"weekday" | "sunday">("weekday")
  const [loading, setLoading] = useState(false)

  useEffect(() => {
    supabase.from("travel_zones").select("*").order("name").then(({ data }) => setZones(data ?? []))
  }, [])

  async function fetchDepartures() {
    if (!selectedZoneId) { setDepartures([]); return }
    const { data, error } = await supabase
      .from("departure_times").select("*").eq("zone_id", selectedZoneId).order("departure_time")
    if (error) return toast.error("Erreur lors du chargement des horaires")
    setDepartures(data ?? [])
  }

  useEffect(() => { fetchDepartures() }, [selectedZoneId])

  async function handleCreate() {
    if (!time.trim() || !label.trim()) return toast.error("Veuillez remplir tous les champs")
    setLoading(true)
    const { error } = await supabase.from("departure_times").insert({
      zone_id: selectedZoneId, departure_time: time.trim(), label: label.trim(), is_active: true, day_type: dayType,
    })
    setLoading(false)
    if (error) return toast.error("Erreur lors de la création")
    toast.success("Horaire ajouté avec succès")
    setTime(""); setLabel(""); setDayType("weekday")
    fetchDepartures()
  }

  async function toggleActive(dep: DepartureTime) {
    const { error } = await supabase
      .from("departure_times").update({ is_active: !dep.is_active }).eq("id", dep.id)
    if (error) return toast.error("Erreur lors de la mise à jour")
    fetchDepartures()
  }

  async function handleDelete(id: string) {
    const { error } = await supabase.from("departure_times").delete().eq("id", id)
    if (error) return toast.error("Erreur lors de la suppression")
    toast.success("Horaire supprimé")
    fetchDepartures()
  }

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Sélectionner une zone</CardTitle>
        </CardHeader>
        <CardContent>
          <Select value={selectedZoneId} onValueChange={setSelectedZoneId}>
            <SelectTrigger className="w-full sm:w-[300px]">
              <SelectValue placeholder="Choisir une zone de voyage" />
            </SelectTrigger>
            <SelectContent>
              {zones.map((zone) => (
                <SelectItem key={zone.id} value={zone.id}>{zone.name}</SelectItem>
              ))}
            </SelectContent>
          </Select>
        </CardContent>
      </Card>

      {selectedZoneId && (
        <>
          <Card>
            <CardHeader>
              <CardTitle>Ajouter un horaire</CardTitle>
            </CardHeader>
            <CardContent>
              <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
                <FormField>
                  <Label>Heure de départ</Label>
                  <Input type="time" value={time} onChange={(e) => setTime(e.target.value)} />
                </FormField>
                <FormField>
                  <Label>Libellé</Label>
                  <Input placeholder="Ex: Départ matin" value={label} onChange={(e) => setLabel(e.target.value)} />
                </FormField>
                <FormField>
                  <Label>Jour</Label>
                  <Select value={dayType} onValueChange={(v) => setDayType(v as "weekday" | "sunday")}>
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="weekday">Lun-Sam</SelectItem>
                      <SelectItem value="sunday">Dimanche</SelectItem>
                    </SelectContent>
                  </Select>
                </FormField>
              </div>
              <Button className="mt-4" onClick={handleCreate} disabled={loading}>
                <Plus className="mr-2 size-4" />
                Ajouter
              </Button>
            </CardContent>
          </Card>

          <Card>
            <CardContent className="p-0">
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Heure</TableHead>
                    <TableHead>Jour</TableHead>
                    <TableHead>Libellé</TableHead>
                    <TableHead>Statut</TableHead>
                    <TableHead className="text-right">Actions</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {departures.map((dep) => (
                    <TableRow key={dep.id}>
                      <TableCell className="font-medium">{dep.departure_time}</TableCell>
                      <TableCell>
                        <Badge variant="outline">{dep.day_type === "sunday" ? "Dim" : "Lun-Sam"}</Badge>
                      </TableCell>
                      <TableCell>{dep.label}</TableCell>
                      <TableCell>
                        <Badge variant={dep.is_active ? "default" : "secondary"}>
                          {dep.is_active ? "Actif" : "Inactif"}
                        </Badge>
                      </TableCell>
                      <TableCell className="text-right">
                        <div className="flex items-center justify-end gap-2">
                          <Button variant="ghost" size="icon" onClick={() => toggleActive(dep)} title={dep.is_active ? "Désactiver" : "Activer"}>
                            {dep.is_active ? <ToggleRight className="size-4 text-primary" /> : <ToggleLeft className="size-4 text-muted-foreground" />}
                          </Button>
                          <Button variant="ghost" size="icon" onClick={() => handleDelete(dep.id)}>
                            <Trash2 className="size-4 text-destructive" />
                          </Button>
                        </div>
                      </TableCell>
                    </TableRow>
                  ))}
                  {departures.length === 0 && (
                    <TableRow>
                      <TableCell colSpan={5} className="text-center text-muted-foreground">Aucun horaire pour cette zone</TableCell>
                    </TableRow>
                  )}
                </TableBody>
              </Table>
            </CardContent>
          </Card>
        </>
      )}
    </div>
  )
}

// ─── WhatsApp Templates Tab ──────────────────────────────────────────────────

const PLACEHOLDERS = ["{{prenom}}", "{{reference}}", "{{date}}", "{{heure}}", "{{montant}}"]

function WhatsAppTemplatesTab() {
  const [templates, setTemplates] = useState<WhatsAppTemplate[]>([])
  const [editing, setEditing] = useState<WhatsAppTemplate | null>(null)
  const [editBody, setEditBody] = useState("")
  const [editLabel, setEditLabel] = useState("")
  const [saving, setSaving] = useState(false)

  const NOT_CONNECTED_NOTICE = true

  async function fetchTemplates() {
    const { data, error } = await supabase.from("whatsapp_templates").select("*").order("step_key")
    if (error) return toast.error("Erreur lors du chargement des templates")
    setTemplates(data ?? [])
  }

  useEffect(() => { fetchTemplates() }, [])

  function openEdit(tpl: WhatsAppTemplate) {
    setEditing(tpl); setEditBody(tpl.template_body); setEditLabel(tpl.label)
  }

  async function handleSave() {
    if (!editing) return
    setSaving(true)
    const { error } = await supabase
      .from("whatsapp_templates").update({ template_body: editBody, label: editLabel }).eq("id", editing.id)
    setSaving(false)
    if (error) return toast.error("Erreur lors de la sauvegarde")
    toast.success("Template mis à jour")
    setEditing(null)
    fetchTemplates()
  }

  async function toggleActive(tpl: WhatsAppTemplate) {
    const { error } = await supabase
      .from("whatsapp_templates").update({ is_active: !tpl.is_active }).eq("id", tpl.id)
    if (error) return toast.error("Erreur lors de la mise à jour")
    fetchTemplates()
  }

  return (
    <div className="space-y-6">
      {NOT_CONNECTED_NOTICE && (
        <Card className="border-amber-500/30 bg-amber-500/5">
          <CardContent className="py-4">
            <p className="text-sm text-amber-700 dark:text-amber-400">
              <strong>Non connecté :</strong> Ces templates sont enregistrés en base de données mais ne sont pas encore utilisés par le système d'envoi.
              Les emails de confirmation et de rappel utilisent actuellement des modèles intégrés au code.
            </p>
          </CardContent>
        </Card>
      )}
      <Card>
        <CardContent className="p-0">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Etape</TableHead>
                <TableHead>Libellé</TableHead>
                <TableHead className="hidden md:table-cell">Aperçu</TableHead>
                <TableHead>Statut</TableHead>
                <TableHead className="text-right">Actions</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {templates.map((tpl) => (
                <TableRow key={tpl.id} className="cursor-pointer hover:bg-muted/50" onClick={() => openEdit(tpl)}>
                  <TableCell className="font-mono text-xs">{tpl.step_key}</TableCell>
                  <TableCell className="font-medium">{tpl.label}</TableCell>
                  <TableCell className="hidden max-w-[300px] truncate text-muted-foreground md:table-cell">
                    {tpl.template_body}
                  </TableCell>
                  <TableCell>
                    <Badge variant={tpl.is_active ? "default" : "secondary"}>
                      {tpl.is_active ? "Actif" : "Inactif"}
                    </Badge>
                  </TableCell>
                  <TableCell className="text-right">
                    <div className="flex items-center justify-end gap-2">
                      <Button variant="ghost" size="icon" onClick={(e) => { e.stopPropagation(); toggleActive(tpl) }} title={tpl.is_active ? "Désactiver" : "Activer"}>
                        {tpl.is_active ? <ToggleRight className="size-4 text-primary" /> : <ToggleLeft className="size-4 text-muted-foreground" />}
                      </Button>
                      <Button variant="ghost" size="icon" onClick={(e) => { e.stopPropagation(); openEdit(tpl) }}>
                        <Pencil className="size-4" />
                      </Button>
                    </div>
                  </TableCell>
                </TableRow>
              ))}
              {templates.length === 0 && (
                <TableRow>
                  <TableCell colSpan={5} className="text-center text-muted-foreground">Aucun template configuré</TableCell>
                </TableRow>
              )}
            </TableBody>
          </Table>
        </CardContent>
      </Card>

      <Dialog open={!!editing} onOpenChange={(open) => !open && setEditing(null)}>
        <DialogContent className="sm:max-w-lg">
          <DialogHeader>
            <DialogTitle>Modifier le template</DialogTitle>
          </DialogHeader>
          <div className="space-y-4">
            <FormField>
              <Label>Libellé</Label>
              <Input value={editLabel} onChange={(e) => setEditLabel(e.target.value)} />
            </FormField>
            <FormField>
              <Label>Corps du message</Label>
              <Textarea rows={6} value={editBody} onChange={(e) => setEditBody(e.target.value)} />
            </FormField>
            <div>
              <p className="mb-2 text-sm font-medium text-muted-foreground">Placeholders disponibles :</p>
              <div className="flex flex-wrap gap-2">
                {PLACEHOLDERS.map((p) => (
                  <Badge key={p} variant="outline" className="font-mono text-xs">{p}</Badge>
                ))}
              </div>
            </div>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setEditing(null)}>Annuler</Button>
            <Button onClick={handleSave} disabled={saving}>Enregistrer</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}

// ─── Tarification Tab ───────────────────────────────────────────────────────

interface LuggageSettings {
  included_kg: number
  excess_fee_per_kg: number
}

function TarificationTab() {
  const [luggage, setLuggage] = useState<LuggageSettings>({ included_kg: 20, excess_fee_per_kg: 300 })
  const [savingLuggage, setSavingLuggage] = useState(false)

  useEffect(() => {
    async function load() {
      const { data, error } = await supabase
        .from("app_settings")
        .select("key, value")
        .eq("key", "luggage")
      if (error) return toast.error("Erreur lors du chargement des tarifs")
      for (const row of data ?? []) {
        if (row.key === "luggage") setLuggage(row.value as LuggageSettings)
      }
    }
    load()
  }, [])

  async function saveLuggage() {
    setSavingLuggage(true)
    const { error } = await supabase
      .from("app_settings")
      .upsert({ key: "luggage", value: luggage })
    setSavingLuggage(false)
    if (error) return toast.error("Erreur lors de la sauvegarde")
    toast.success("Tarifs bagages enregistrés")
  }

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Bagages</CardTitle>
        </CardHeader>
        <CardContent>
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            <FormField>
              <Label>Poids inclus (kg)</Label>
              <Input
                type="number"
                min={0}
                value={luggage.included_kg}
                onChange={(e) => setLuggage({ ...luggage, included_kg: Number(e.target.value) })}
              />
            </FormField>
            <FormField>
              <Label>Frais excédent par kg (FCFA)</Label>
              <Input
                type="number"
                min={0}
                value={luggage.excess_fee_per_kg}
                onChange={(e) => setLuggage({ ...luggage, excess_fee_per_kg: Number(e.target.value) })}
              />
            </FormField>
          </div>
          <Button className="mt-4" onClick={saveLuggage} disabled={savingLuggage}>
            Enregistrer
          </Button>
        </CardContent>
      </Card>
    </div>
  )
}

// ─── Main Settings Panel ─────────────────────────────────────────────────────

export function SettingsPanel() {
  return (
    <div className="space-y-6">
      <div>
        <h2 className="text-2xl font-semibold tracking-tight">Paramètres</h2>
        <p className="text-muted-foreground">
          Gérez les zones de voyage, horaires de départ, templates WhatsApp et les tarifs bagages.
        </p>
      </div>
      <Tabs defaultValue="zones">
        <TabsList>
          <TabsTrigger value="zones">Zones de voyage</TabsTrigger>
          <TabsTrigger value="departures">Horaires de départ</TabsTrigger>
          <TabsTrigger value="whatsapp">Templates WhatsApp</TabsTrigger>
          <TabsTrigger value="tarification">Tarification</TabsTrigger>
        </TabsList>
        <TabsContent value="zones">
          <TravelZonesTab />
        </TabsContent>
        <TabsContent value="departures">
          <DepartureTimesTab />
        </TabsContent>
        <TabsContent value="whatsapp">
          <WhatsAppTemplatesTab />
        </TabsContent>
        <TabsContent value="tarification">
          <TarificationTab />
        </TabsContent>
      </Tabs>
    </div>
  )
}
