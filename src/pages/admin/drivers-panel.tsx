import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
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
} from "@/components/ui/alert-dialog";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { User, Loader, Trash2, Plus, Link as LinkIcon, Key, Copy, Ban } from "lucide-react";
import { toast } from "sonner";
import { format } from "date-fns";
import { fr } from "date-fns/locale";

interface Driver {
  id: string;
  first_name: string;
  last_name: string;
  whatsapp: string;
  status: string;
  rating_avg: number | null;
}

interface DriverToken {
  id: string;
  token: string;
  status: string;
  last_used_at: string | null;
  created_at: string;
}

const FIELDS = "id, first_name, last_name, whatsapp, status, rating_avg";

export function DriversPanel() {
  const [drivers, setDrivers] = useState<Driver[]>([]);
  const [loading, setLoading] = useState(true);
  const [form, setForm] = useState({ first_name: "", last_name: "", whatsapp: "" });
  const [saving, setSaving] = useState(false);
  const [generatingLink, setGeneratingLink] = useState<string | null>(null);
  const [tokenDriver, setTokenDriver] = useState<Driver | null>(null);
  const [tokens, setTokens] = useState<DriverToken[]>([]);
  const [tokensLoading, setTokensLoading] = useState(false);

  const fetchDrivers = async () => {
    setLoading(true);
    const { data, error } = await supabase.from("drivers").select(FIELDS).order("last_name");
    if (error) toast.error("Erreur chargement chauffeurs");
    else setDrivers(data ?? []);
    setLoading(false);
  };

  useEffect(() => { fetchDrivers(); }, []);

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    setSaving(true);
    const { error } = await supabase.from("drivers").insert({ ...form, status: "active" });
    setSaving(false);
    if (error) toast.error("Erreur création chauffeur");
    else { toast.success("Chauffeur ajouté"); setForm({ first_name: "", last_name: "", whatsapp: "" }); fetchDrivers(); }
  };

  const handleDelete = async (id: string) => {
    const { error } = await supabase.rpc("admin_delete_driver", { p_driver_id: id });
    if (error) toast.error("Erreur suppression");
    else { toast.success("Chauffeur supprimé"); fetchDrivers(); }
  };

  const generateToken = async (driverId: string) => {
    setGeneratingLink(driverId);
    const { data, error } = await supabase
      .from("driver_access_tokens")
      .insert({ driver_id: driverId })
      .select("token")
      .single();
    setGeneratingLink(null);
    if (error || !data) {
      toast.error("Erreur génération du token");
      return;
    }
    await copyToken(data.token);
    if (tokenDriver?.id === driverId) fetchTokens(driverId);
  };

  const copyToken = async (token: string) => {
    try {
      await navigator.clipboard.writeText(token);
      toast.success("Code copié dans le presse-papiers");
    } catch {
      toast.info(`Code : ${token}`);
    }
  };

  const copyLink = async (token: string) => {
    const url = `${window.location.origin}/chauffeur/${token}`;
    try {
      await navigator.clipboard.writeText(url);
      toast.success("Lien copié dans le presse-papiers");
    } catch {
      toast.info(url);
    }
  };

  const revokeToken = async (tokenId: string) => {
    const { error } = await supabase
      .from("driver_access_tokens")
      .update({ status: "revoked" })
      .eq("id", tokenId);
    if (error) toast.error("Erreur révocation");
    else {
      toast.success("Token révoqué");
      if (tokenDriver) fetchTokens(tokenDriver.id);
    }
  };

  const fetchTokens = async (driverId: string) => {
    setTokensLoading(true);
    const { data } = await supabase
      .from("driver_access_tokens")
      .select("id, token, status, last_used_at, created_at")
      .eq("driver_id", driverId)
      .order("created_at", { ascending: false });
    setTokens(data ?? []);
    setTokensLoading(false);
  };

  const openTokens = (driver: Driver) => {
    setTokenDriver(driver);
    fetchTokens(driver.id);
  };

  const statusBadge = (status: string) => {
    switch (status) {
      case "active": return <Badge>Actif</Badge>;
      case "inactive": return <Badge variant="secondary">Inactif</Badge>;
      case "suspended": return <Badge variant="destructive">Suspendu</Badge>;
      default: return <Badge variant="outline">{status}</Badge>;
    }
  };

  if (loading) return <div className="flex items-center justify-center py-12"><Loader className="animate-spin h-6 w-6" /></div>;

  return (
    <div className="grid gap-6 lg:grid-cols-[1fr_300px]">
      <div className="space-y-4">
        <h2 className="text-lg font-semibold flex items-center gap-2"><User className="h-5 w-5" /> Chauffeurs ({drivers.length})</h2>
        <div className="rounded-md border">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Nom</TableHead>
                <TableHead className="hidden sm:table-cell">WhatsApp</TableHead>
                <TableHead>Statut</TableHead>
                <TableHead>Note</TableHead>
                <TableHead className="text-right">Actions</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {drivers.map((d) => (
                <TableRow key={d.id}>
                  <TableCell className="font-medium">{d.last_name} {d.first_name}</TableCell>
                  <TableCell className="hidden sm:table-cell">{d.whatsapp}</TableCell>
                  <TableCell>{statusBadge(d.status)}</TableCell>
                  <TableCell>{d.rating_avg != null ? `${d.rating_avg.toFixed(1)} \u2605` : "\u2014"}</TableCell>
                  <TableCell className="text-right">
                    <div className="flex justify-end gap-1">
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={() => openTokens(d)}
                        title="Gérer les tokens"
                      >
                        <Key className="h-3.5 w-3.5" />
                        <span className="sr-only">Tokens</span>
                      </Button>
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={() => generateToken(d.id)}
                        disabled={generatingLink === d.id}
                        title="Générer un nouveau token"
                      >
                        {generatingLink === d.id ? <Loader className="animate-spin h-3.5 w-3.5" /> : <Plus className="h-3.5 w-3.5" />}
                        <span className="sr-only">Nouveau token</span>
                      </Button>
                      <AlertDialog>
                        <AlertDialogTrigger asChild>
                          <Button size="sm" variant="destructive" title="Supprimer">
                            <Trash2 className="h-3.5 w-3.5" />
                            <span className="sr-only">Supprimer</span>
                          </Button>
                        </AlertDialogTrigger>
                        <AlertDialogContent>
                          <AlertDialogHeader>
                            <AlertDialogTitle>Supprimer ce chauffeur ?</AlertDialogTitle>
                            <AlertDialogDescription>
                              Cette action est irréversible. Le chauffeur {d.first_name} {d.last_name} sera définitivement supprimé.
                            </AlertDialogDescription>
                          </AlertDialogHeader>
                          <AlertDialogFooter>
                            <AlertDialogCancel>Annuler</AlertDialogCancel>
                            <AlertDialogAction onClick={() => handleDelete(d.id)}>Supprimer</AlertDialogAction>
                          </AlertDialogFooter>
                        </AlertDialogContent>
                      </AlertDialog>
                    </div>
                  </TableCell>
                </TableRow>
              ))}
              {drivers.length === 0 && (
                <TableRow>
                  <TableCell colSpan={5} className="text-center text-muted-foreground py-8">
                    Aucun chauffeur enregistré
                  </TableCell>
                </TableRow>
              )}
            </TableBody>
          </Table>
        </div>
      </div>

      <Card className="h-fit">
        <CardHeader>
          <CardTitle className="text-base flex items-center gap-2"><Plus className="h-4 w-4" /> Nouveau chauffeur</CardTitle>
        </CardHeader>
        <CardContent>
          <form onSubmit={handleCreate} className="space-y-3">
            <div><Label>Prénom</Label><Input required value={form.first_name} onChange={(e) => setForm({ ...form, first_name: e.target.value })} /></div>
            <div><Label>Nom</Label><Input required value={form.last_name} onChange={(e) => setForm({ ...form, last_name: e.target.value })} /></div>
            <div><Label>WhatsApp</Label><Input required value={form.whatsapp} onChange={(e) => setForm({ ...form, whatsapp: e.target.value })} placeholder="+225..." /></div>
            <Button type="submit" className="w-full" disabled={saving}>
              {saving ? <Loader className="animate-spin h-4 w-4" /> : "Ajouter"}
            </Button>
          </form>
        </CardContent>
      </Card>

      <Dialog open={!!tokenDriver} onOpenChange={(open) => { if (!open) setTokenDriver(null); }}>
        <DialogContent className="max-w-lg">
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2">
              <Key className="h-5 w-5" /> Tokens &mdash; {tokenDriver?.first_name} {tokenDriver?.last_name}
            </DialogTitle>
            <DialogDescription>
              Chaque token est un code d'accès au portail chauffeur. Vous pouvez en créer plusieurs ou révoquer ceux qui ne sont plus nécessaires.
            </DialogDescription>
          </DialogHeader>

          <div className="space-y-3">
            <Button
              size="sm"
              onClick={() => tokenDriver && generateToken(tokenDriver.id)}
              disabled={generatingLink === tokenDriver?.id}
            >
              {generatingLink === tokenDriver?.id ? <Loader className="animate-spin h-4 w-4 mr-2" /> : <Plus className="h-4 w-4 mr-2" />}
              Nouveau token
            </Button>

            {tokensLoading ? (
              <div className="flex justify-center py-6"><Loader className="animate-spin h-5 w-5" /></div>
            ) : tokens.length === 0 ? (
              <p className="text-sm text-muted-foreground text-center py-4">Aucun token pour ce chauffeur.</p>
            ) : (
              <div className="space-y-2 max-h-80 overflow-y-auto">
                {tokens.map((tk) => (
                  <div key={tk.id} className="flex items-center gap-2 rounded-lg border p-3 text-sm">
                    <div className="flex-1 min-w-0 space-y-1">
                      <div className="flex items-center gap-2">
                        <code className="truncate text-xs bg-muted px-1.5 py-0.5 rounded font-mono">{tk.token}</code>
                        {tk.status === "active" ? (
                          <Badge variant="default" className="shrink-0">Actif</Badge>
                        ) : (
                          <Badge variant="secondary" className="shrink-0">Révoqué</Badge>
                        )}
                      </div>
                      <div className="text-xs text-muted-foreground">
                        Créé le {format(new Date(tk.created_at), "dd MMM yyyy HH:mm", { locale: fr })}
                        {tk.last_used_at && (
                          <> &middot; Dernier accès {format(new Date(tk.last_used_at), "dd MMM yyyy HH:mm", { locale: fr })}</>
                        )}
                      </div>
                    </div>
                    <div className="flex shrink-0 gap-1">
                      {tk.status === "active" && (
                        <>
                          <Button size="sm" variant="ghost" onClick={() => copyToken(tk.token)} title="Copier le code">
                            <Copy className="h-3.5 w-3.5" />
                          </Button>
                          <Button size="sm" variant="ghost" onClick={() => copyLink(tk.token)} title="Copier le lien direct">
                            <LinkIcon className="h-3.5 w-3.5" />
                          </Button>
                          <Button size="sm" variant="ghost" onClick={() => revokeToken(tk.id)} title="Révoquer">
                            <Ban className="h-3.5 w-3.5 text-destructive" />
                          </Button>
                        </>
                      )}
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>
        </DialogContent>
      </Dialog>
    </div>
  );
}
