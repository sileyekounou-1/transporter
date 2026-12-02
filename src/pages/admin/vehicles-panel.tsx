import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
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
import { Car, Loader, Pencil, Trash2, Plus } from "lucide-react";
import { toast } from "sonner";
import { format, isBefore, addDays } from "date-fns";
import { fr } from "date-fns/locale";

interface Vehicle {
  id: string;
  make: string;
  model: string;
  year: number;
  plate: string;
  chassis_number: string;
  status: string;
  privatisation_price: number;
  insurance_expiry: string;
  inspection_expiry: string;
  tvm_expiry: string;
}

const FIELDS = "id, make, model, year, plate, chassis_number, status, privatisation_price, insurance_expiry, inspection_expiry, tvm_expiry";

function expiryClass(date: string): string {
  const d = new Date(date);
  const now = new Date();
  if (isBefore(d, now)) return "text-destructive font-semibold";
  if (isBefore(d, addDays(now, 30))) return "text-amber-500 font-medium";
  return "text-muted-foreground";
}

function formatDate(date: string) {
  return format(new Date(date), "dd MMM yyyy", { locale: fr });
}

const emptyForm = { make: "", model: "", year: new Date().getFullYear(), plate: "", chassis_number: "", insurance_expiry: "", inspection_expiry: "", tvm_expiry: "", privatisation_price: 35000 };

export function VehiclesPanel({ canWrite }: { canWrite: boolean }) {
  const [vehicles, setVehicles] = useState<Vehicle[]>([]);
  const [loading, setLoading] = useState(true);
  const [form, setForm] = useState(emptyForm);
  const [saving, setSaving] = useState(false);
  const [editVehicle, setEditVehicle] = useState<Vehicle | null>(null);
  const [editForm, setEditForm] = useState(emptyForm);

  const fetchVehicles = async () => {
    setLoading(true);
    const { data, error } = await supabase.from("vehicles").select(FIELDS).order("make");
    if (error) toast.error("Erreur chargement véhicules");
    else setVehicles(data ?? []);
    setLoading(false);
  };

  useEffect(() => { fetchVehicles(); }, []);

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    if (form.privatisation_price < 35000) { toast.error("Prix minimum : 35 000 FCFA"); return; }
    setSaving(true);
    const { error } = await supabase.from("vehicles").insert({ ...form, status: "active" });
    setSaving(false);
    if (error) toast.error("Erreur création");
    else { toast.success("Véhicule ajouté"); setForm(emptyForm); fetchVehicles(); }
  };

  const toggleStatus = async (v: Vehicle) => {
    const newStatus = v.status === "active" ? "maintenance" : "active";
    const { error } = await supabase.from("vehicles").update({ status: newStatus }).eq("id", v.id);
    if (error) toast.error("Erreur mise à jour");
    else { toast.success(`Statut → ${newStatus}`); fetchVehicles(); }
  };

  const handleDelete = async (id: string) => {
    const { error } = await supabase.rpc("admin_delete_vehicle", { p_vehicle_id: id });
    if (error) toast.error("Erreur suppression");
    else { toast.success("Véhicule supprimé"); fetchVehicles(); }
  };

  const openEdit = (v: Vehicle) => {
    setEditVehicle(v);
    setEditForm({ make: v.make, model: v.model, year: v.year, plate: v.plate, chassis_number: v.chassis_number || "", insurance_expiry: v.insurance_expiry, inspection_expiry: v.inspection_expiry, tvm_expiry: v.tvm_expiry, privatisation_price: v.privatisation_price });
  };

  const handleEdit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editVehicle) return;
    if (editForm.privatisation_price < 35000) { toast.error("Prix minimum : 35 000 FCFA"); return; }
    setSaving(true);
    const { error } = await supabase.from("vehicles").update(editForm).eq("id", editVehicle.id);
    setSaving(false);
    if (error) toast.error("Erreur modification");
    else { toast.success("Véhicule modifié"); setEditVehicle(null); fetchVehicles(); }
  };

  if (loading) return <div className="flex items-center justify-center py-12"><Loader className="animate-spin h-6 w-6" /></div>;

  return (
    <div className="grid gap-6 lg:grid-cols-[1fr_320px]">
      {/* Vehicle grid */}
      <div className="space-y-4">
        <h2 className="text-lg font-semibold flex items-center gap-2"><Car className="h-5 w-5" /> Véhicules ({vehicles.length})</h2>
        <div className="grid gap-4 sm:grid-cols-2">
          {vehicles.map((v) => (
            <Card key={v.id}>
              <CardHeader className="pb-2">
                <CardTitle className="text-base flex items-center justify-between">
                  <span>{v.make} {v.model}</span>
                  <Badge variant={v.status === "active" ? "default" : "secondary"}>{v.status}</Badge>
                </CardTitle>
              </CardHeader>
              <CardContent className="space-y-1 text-sm">
                <p><span className="font-medium">Plaque :</span> {v.plate}</p>
                {v.chassis_number && <p><span className="font-medium">Châssis :</span> <span className="font-mono text-xs">{v.chassis_number}</span></p>}
                <p><span className="font-medium">Année :</span> {v.year}</p>
                <p><span className="font-medium">Prix :</span> {v.privatisation_price.toLocaleString("fr-FR")} FCFA</p>
                <p className={expiryClass(v.insurance_expiry)}>Assurance : {formatDate(v.insurance_expiry)}</p>
                <p className={expiryClass(v.inspection_expiry)}>Visite tech. : {formatDate(v.inspection_expiry)}</p>
                <p className={expiryClass(v.tvm_expiry)}>TVM : {formatDate(v.tvm_expiry)}</p>
                {canWrite && (
                  <div className="flex gap-2 pt-2">
                    <Button size="sm" variant="outline" onClick={() => toggleStatus(v)}>
                      {v.status === "active" ? "Maintenance" : "Activer"}
                    </Button>
                    <Button size="sm" variant="outline" onClick={() => openEdit(v)}><Pencil className="h-3.5 w-3.5" /></Button>
                    <AlertDialog>
                      <AlertDialogTrigger asChild>
                        <Button size="sm" variant="destructive"><Trash2 className="h-3.5 w-3.5" /></Button>
                      </AlertDialogTrigger>
                      <AlertDialogContent>
                        <AlertDialogHeader>
                          <AlertDialogTitle>Supprimer ce véhicule ?</AlertDialogTitle>
                          <AlertDialogDescription>Cette action est irréversible. Le véhicule {v.make} {v.model} ({v.plate}) sera définitivement supprimé.</AlertDialogDescription>
                        </AlertDialogHeader>
                        <AlertDialogFooter>
                          <AlertDialogCancel>Annuler</AlertDialogCancel>
                          <AlertDialogAction onClick={() => handleDelete(v.id)}>Supprimer</AlertDialogAction>
                        </AlertDialogFooter>
                      </AlertDialogContent>
                    </AlertDialog>
                  </div>
                )}
              </CardContent>
            </Card>
          ))}
        </div>
      </div>

      {/* New vehicle form */}
      {canWrite && (
        <Card className="h-fit">
          <CardHeader>
            <CardTitle className="text-base flex items-center gap-2"><Plus className="h-4 w-4" /> Nouveau véhicule</CardTitle>
          </CardHeader>
          <CardContent>
            <form onSubmit={handleCreate} className="space-y-3">
              <div><Label>Marque</Label><Input required value={form.make} onChange={(e) => setForm({ ...form, make: e.target.value })} /></div>
              <div><Label>Modèle</Label><Input required value={form.model} onChange={(e) => setForm({ ...form, model: e.target.value })} /></div>
              <div><Label>Année</Label><Input type="number" required value={form.year} onChange={(e) => setForm({ ...form, year: +e.target.value })} /></div>
              <div><Label>Plaque</Label><Input required value={form.plate} onChange={(e) => setForm({ ...form, plate: e.target.value })} /></div>
              <div><Label>N° Châssis</Label><Input value={form.chassis_number} onChange={(e) => setForm({ ...form, chassis_number: e.target.value })} placeholder="Optionnel" /></div>
              <div><Label>Expiration assurance</Label><Input type="date" required value={form.insurance_expiry} onChange={(e) => setForm({ ...form, insurance_expiry: e.target.value })} /></div>
              <div><Label>Expiration visite technique</Label><Input type="date" required value={form.inspection_expiry} onChange={(e) => setForm({ ...form, inspection_expiry: e.target.value })} /></div>
              <div><Label>Expiration TVM</Label><Input type="date" required value={form.tvm_expiry} onChange={(e) => setForm({ ...form, tvm_expiry: e.target.value })} /></div>
              <div><Label>Prix privatisation (FCFA)</Label><Input type="number" min={35000} required value={form.privatisation_price} onChange={(e) => setForm({ ...form, privatisation_price: +e.target.value })} /></div>
              <Button type="submit" className="w-full" disabled={saving}>{saving ? <Loader className="animate-spin h-4 w-4" /> : "Ajouter"}</Button>
            </form>
          </CardContent>
        </Card>
      )}

      {/* Edit dialog */}
      <Dialog open={!!editVehicle} onOpenChange={(open) => { if (!open) setEditVehicle(null); }}>
        <DialogContent>
          <DialogHeader><DialogTitle>Modifier le véhicule</DialogTitle></DialogHeader>
          <form onSubmit={handleEdit} className="space-y-3">
            <div><Label>Marque</Label><Input required value={editForm.make} onChange={(e) => setEditForm({ ...editForm, make: e.target.value })} /></div>
            <div><Label>Modèle</Label><Input required value={editForm.model} onChange={(e) => setEditForm({ ...editForm, model: e.target.value })} /></div>
            <div><Label>Année</Label><Input type="number" required value={editForm.year} onChange={(e) => setEditForm({ ...editForm, year: +e.target.value })} /></div>
            <div><Label>Plaque</Label><Input required value={editForm.plate} onChange={(e) => setEditForm({ ...editForm, plate: e.target.value })} /></div>
            <div><Label>N° Châssis</Label><Input value={editForm.chassis_number} onChange={(e) => setEditForm({ ...editForm, chassis_number: e.target.value })} placeholder="Optionnel" /></div>
            <div><Label>Expiration assurance</Label><Input type="date" required value={editForm.insurance_expiry} onChange={(e) => setEditForm({ ...editForm, insurance_expiry: e.target.value })} /></div>
            <div><Label>Expiration visite technique</Label><Input type="date" required value={editForm.inspection_expiry} onChange={(e) => setEditForm({ ...editForm, inspection_expiry: e.target.value })} /></div>
            <div><Label>Expiration TVM</Label><Input type="date" required value={editForm.tvm_expiry} onChange={(e) => setEditForm({ ...editForm, tvm_expiry: e.target.value })} /></div>
            <div><Label>Prix privatisation (FCFA)</Label><Input type="number" min={35000} required value={editForm.privatisation_price} onChange={(e) => setEditForm({ ...editForm, privatisation_price: +e.target.value })} /></div>
            <Button type="submit" className="w-full" disabled={saving}>{saving ? <Loader className="animate-spin h-4 w-4" /> : "Enregistrer"}</Button>
          </form>
        </DialogContent>
      </Dialog>
    </div>
  );
}
