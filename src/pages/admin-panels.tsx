import { useEffect, useState } from "react"
import { toast } from "sonner"
import { format } from "date-fns"
import { fr } from "date-fns/locale"
import { Loader as Loader2, Check, X, Shield, FileCheck } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Label } from "@/components/ui/label"
import { FormField } from "@/components/ui/form-field"
import { Badge } from "@/components/ui/badge"
import { Textarea } from "@/components/ui/textarea"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table"
import { supabase } from "@/lib/supabase"

type Incident = {
  id: string
  driver_id: string
  trip_id: string | null
  kind: string
  description: string
  severity: string
  reported_at: string
  resolved_at: string | null
  attachment_url: string
  resolution_notes: string
  drivers?: { first_name: string; last_name: string } | null
}

export function IncidentsPanel() {
  const [items, setItems] = useState<Incident[]>([])
  const [loading, setLoading] = useState(true)
  const [filter, setFilter] = useState<"open" | "all">("open")
  const [resolving, setResolving] = useState<Incident | null>(null)
  const [notes, setNotes] = useState("")

  async function load() {
    setLoading(true)
    let q = supabase
      .from("driver_incidents")
      .select(
        "id, driver_id, trip_id, kind, description, severity, reported_at, resolved_at, attachment_url, resolution_notes, drivers(first_name, last_name)"
      )
      .order("reported_at", { ascending: false })
      .limit(200)
    if (filter === "open") q = q.is("resolved_at", null)
    const { data } = await q
    setItems((data as unknown as Incident[]) || [])
    setLoading(false)
  }

  useEffect(() => {
    load()
  }, [filter])

  async function openResolution(i: Incident) {
    setResolving(i)
    setNotes(i.resolution_notes || "")
  }

  async function submitResolution() {
    if (!resolving) return
    const { data, error } = await supabase.rpc("admin_resolve_incident", {
      p_incident_id: resolving.id,
      p_notes: notes,
    })
    const r = data as { ok: boolean } | null
    if (error || !r?.ok) {
      toast.error("Échec de la résolution")
      return
    }
    toast.success("Incident résolu")
    setResolving(null)
    setNotes("")
    load()
  }

  async function attachmentUrl(path: string): Promise<string | null> {
    if (!path) return null
    const { data } = await supabase.storage
      .from("incident-attachments")
      .createSignedUrl(path, 600)
    return data?.signedUrl || null
  }

  return (
    <Card>
      <CardHeader>
        <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <CardTitle>Incidents chauffeurs</CardTitle>
            <CardDescription>
              Déclarations de panne, accident, retard ou incident passager.
            </CardDescription>
          </div>
          <div className="flex gap-2">
            <Button
              size="sm"
              variant={filter === "open" ? "default" : "outline"}
              onClick={() => setFilter("open")}
            >
              Ouverts
            </Button>
            <Button
              size="sm"
              variant={filter === "all" ? "default" : "outline"}
              onClick={() => setFilter("all")}
            >
              Tous
            </Button>
          </div>
        </div>
      </CardHeader>
      <CardContent>
        {loading ? (
          <Loader2 className="mx-auto size-6 animate-spin text-primary" />
        ) : items.length === 0 ? (
          <div className="py-8 text-center text-sm text-muted-foreground">
            Aucun incident.
          </div>
        ) : (
          <div className="overflow-x-auto">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Date</TableHead>
                  <TableHead>Chauffeur</TableHead>
                  <TableHead>Type</TableHead>
                  <TableHead>Gravité</TableHead>
                  <TableHead>Description</TableHead>
                  <TableHead>Pièce jointe</TableHead>
                  <TableHead>Statut</TableHead>
                  <TableHead></TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {items.map((i) => (
                  <TableRow key={i.id}>
                    <TableCell className="whitespace-nowrap text-xs">
                      {format(new Date(i.reported_at), "dd MMM HH:mm", { locale: fr })}
                    </TableCell>
                    <TableCell>
                      {i.drivers
                        ? `${i.drivers.first_name} ${i.drivers.last_name}`
                        : "—"}
                    </TableCell>
                    <TableCell>
                      <Badge variant="outline">{i.kind}</Badge>
                    </TableCell>
                    <TableCell>
                      <SeverityBadge severity={i.severity} />
                    </TableCell>
                    <TableCell className="max-w-xs truncate text-xs">
                      {i.description}
                    </TableCell>
                    <TableCell>
                      {i.attachment_url ? (
                        <AttachmentLink path={i.attachment_url} resolver={attachmentUrl} />
                      ) : (
                        <span className="text-xs text-muted-foreground">—</span>
                      )}
                    </TableCell>
                    <TableCell>
                      {i.resolved_at ? (
                        <Badge className="bg-primary text-primary-foreground">Résolu</Badge>
                      ) : (
                        <Badge variant="outline">Ouvert</Badge>
                      )}
                    </TableCell>
                    <TableCell>
                      {!i.resolved_at && (
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => openResolution(i)}
                        >
                          <FileCheck className="mr-1 size-3" /> Résoudre
                        </Button>
                      )}
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        )}
      </CardContent>

      <Dialog open={!!resolving} onOpenChange={(o) => !o && setResolving(null)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Résoudre l'incident</DialogTitle>
            <DialogDescription>
              Ajoutez une note de résolution pour traçabilité.
            </DialogDescription>
          </DialogHeader>
          <FormField>
            <Label htmlFor="res-notes">Notes</Label>
            <Textarea
              id="res-notes"
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              rows={4}
            />
          </FormField>
          <DialogFooter>
            <Button variant="outline" onClick={() => setResolving(null)}>
              Annuler
            </Button>
            <Button onClick={submitResolution}>
              <Check className="mr-1 size-4" /> Marquer résolu
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </Card>
  )
}

function SeverityBadge({ severity }: { severity: string }) {
  const map: Record<string, string> = {
    low: "",
    medium: "border-[color:var(--gold)] text-[color:var(--gold-foreground)]",
    high: "bg-destructive text-destructive-foreground",
    critical: "bg-destructive text-destructive-foreground",
  }
  return <Badge className={map[severity]}>{severity}</Badge>
}

function AttachmentLink({
  path,
  resolver,
}: {
  path: string
  resolver: (path: string) => Promise<string | null>
}) {
  const [url, setUrl] = useState<string | null>(null)
  useEffect(() => {
    resolver(path).then(setUrl)
  }, [path])
  if (!url) return <span className="text-xs text-muted-foreground">…</span>
  return (
    <a
      href={url}
      target="_blank"
      rel="noreferrer noopener"
      className="text-xs text-primary underline"
    >
      Voir
    </a>
  )
}

type AdminSession = {
  id: string
  fingerprint: string
  user_agent: string
  ip_address: string
  created_at: string
  last_seen_at: string
  revoked_at: string | null
}

export function SessionsPanel({ currentSessionId }: { currentSessionId: string | null }) {
  const [items, setItems] = useState<AdminSession[]>([])
  const [loading, setLoading] = useState(true)

  async function load() {
    setLoading(true)
    await supabase.rpc("prune_old_admin_sessions")
    const { data } = await supabase
      .from("admin_sessions")
      .select("*")
      .order("last_seen_at", { ascending: false })
      .limit(10)
    setItems((data as AdminSession[]) || [])
    setLoading(false)
  }

  useEffect(() => {
    load()
  }, [])

  async function revoke(id: string) {
    const { error } = await supabase.rpc("revoke_admin_session", { p_session_id: id })
    if (error) return toast.error(error.message)
    toast.success("Session révoquée")
    load()
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2">
          <Shield className="size-5 text-primary" /> Sessions actives
        </CardTitle>
        <CardDescription>
          Limite de 3 sessions concurrentes. Les 10 sessions les plus récentes sont affichées.
        </CardDescription>
      </CardHeader>
      <CardContent>
        {loading ? (
          <Loader2 className="mx-auto size-6 animate-spin text-primary" />
        ) : items.length === 0 ? (
          <div className="py-8 text-center text-sm text-muted-foreground">Aucune session.</div>
        ) : (
          <div className="overflow-x-auto">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Ouverte le</TableHead>
                  <TableHead>Dernière activité</TableHead>
                  <TableHead className="hidden md:table-cell">Empreinte</TableHead>
                  <TableHead className="hidden md:table-cell">Agent</TableHead>
                  <TableHead>Statut</TableHead>
                  <TableHead></TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {items.map((s) => (
                  <TableRow key={s.id}>
                    <TableCell className="whitespace-nowrap text-xs">
                      {format(new Date(s.created_at), "dd MMM HH:mm", { locale: fr })}
                    </TableCell>
                    <TableCell className="whitespace-nowrap text-xs">
                      {format(new Date(s.last_seen_at), "dd MMM HH:mm", { locale: fr })}
                    </TableCell>
                    <TableCell className="hidden font-mono text-xs md:table-cell">
                      {s.fingerprint.slice(0, 16)}…
                    </TableCell>
                    <TableCell className="hidden max-w-xs truncate text-xs md:table-cell">{s.user_agent}</TableCell>
                    <TableCell>
                      {s.revoked_at ? (
                        <Badge variant="outline">Révoquée</Badge>
                      ) : s.id === currentSessionId ? (
                        <Badge className="bg-primary text-primary-foreground">Actuelle</Badge>
                      ) : (
                        <Badge variant="outline">Active</Badge>
                      )}
                    </TableCell>
                    <TableCell>
                      {!s.revoked_at && s.id !== currentSessionId && (
                        <Button
                          size="sm"
                          variant="outline"
                          className="h-8 px-2 text-destructive"
                          onClick={() => revoke(s.id)}
                        >
                          <X className="size-3" />
                        </Button>
                      )}
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        )}
      </CardContent>
    </Card>
  )
}

export function PasswordPolicyHint() {
  return (
    <ul className="space-y-1 text-xs text-muted-foreground">
      <li>12 caractères minimum</li>
      <li>Majuscules + minuscules + chiffres + caractères spéciaux</li>
      <li>Ne doit pas figurer dans les bases de mots de passe compromis</li>
    </ul>
  )
}
