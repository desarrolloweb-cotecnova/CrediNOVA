import { useState } from 'react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select';
import { Textarea } from '@/components/ui/textarea';
import { ANNOUNCEMENT_TYPES } from '@/components/layouts/AnnouncementsButton';
import { todayInColombia } from '@/hooks/use-announcements';
import {
  createAnnouncement,
  updateAnnouncement,
  type Announcement,
  type AnnouncementType,
} from '@/services/announcements';

interface AnnouncementDialogProps {
  /** Anuncio por editar; sin él se crea uno nuevo */
  announcement?: Announcement;
  onClose: () => void;
  onSaved: () => void;
}

/** Formulario para publicar o editar un anuncio. Se monta al abrirlo. */
export function AnnouncementDialog({ announcement, onClose, onSaved }: AnnouncementDialogProps) {
  const [title, setTitle] = useState(announcement?.title ?? '');
  const [body, setBody] = useState(announcement?.body ?? '');
  const [type, setType] = useState<AnnouncementType>(announcement?.type ?? 'informativo');
  const [expiresOn, setExpiresOn] = useState(announcement?.expiresOn ?? '');
  const [saving, setSaving] = useState(false);

  async function handleSave() {
    if (!title.trim() || !body.trim()) {
      toast.error('Escriba el título y el mensaje del anuncio');
      return;
    }
    if (!announcement && expiresOn && expiresOn < todayInColombia()) {
      toast.error('La fecha de vencimiento ya pasó');
      return;
    }

    setSaving(true);
    try {
      const input = { title, body, type, expiresOn: expiresOn || null };
      if (announcement) await updateAnnouncement(announcement.id, input);
      else await createAnnouncement(input);
      toast.success(announcement ? 'Anuncio actualizado' : 'Anuncio publicado');
      onSaved();
      onClose();
    } catch (error) {
      console.error('Error al guardar el anuncio:', error);
      toast.error('No se pudo guardar el anuncio');
      setSaving(false);
    }
  }

  return (
    <Dialog open onOpenChange={open => !open && !saving && onClose()}>
      <DialogContent className="max-w-[calc(100%-2rem)] md:max-w-lg">
        <DialogHeader>
          <DialogTitle>{announcement ? 'Editar anuncio' : 'Nuevo anuncio'}</DialogTitle>
          <DialogDescription>Lo verán todos los usuarios del panel en la campana de anuncios.</DialogDescription>
        </DialogHeader>
        <div className="space-y-4 py-4">
          <div className="space-y-2">
            <Label htmlFor="announcementTitle">Título</Label>
            <Input id="announcementTitle" value={title} maxLength={120} onChange={e => setTitle(e.target.value)} />
          </div>
          <div className="space-y-2">
            <Label htmlFor="announcementBody">Mensaje</Label>
            <Textarea
              id="announcementBody"
              value={body}
              maxLength={2000}
              rows={5}
              onChange={e => setBody(e.target.value)}
            />
          </div>
          <div className="grid gap-4 sm:grid-cols-2">
            <div className="space-y-2">
              <Label htmlFor="announcementType">Tipo</Label>
              <Select value={type} onValueChange={value => setType(value as AnnouncementType)}>
                <SelectTrigger id="announcementType">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {Object.entries(ANNOUNCEMENT_TYPES).map(([value, { label }]) => (
                    <SelectItem key={value} value={value}>
                      {label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="space-y-2">
              <Label htmlFor="announcementExpires">Visible hasta (opcional)</Label>
              <Input
                id="announcementExpires"
                type="date"
                value={expiresOn}
                onChange={e => setExpiresOn(e.target.value)}
              />
            </div>
          </div>
        </div>
        <DialogFooter>
          <Button variant="outline" onClick={onClose} disabled={saving}>
            Cancelar
          </Button>
          <Button onClick={handleSave} disabled={saving}>
            {saving ? 'Guardando...' : announcement ? 'Guardar' : 'Publicar'}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
