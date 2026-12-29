import { useState } from 'react';
import { Bell, Pencil, Plus, Trash2 } from 'lucide-react';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover';
import { isExpired } from '@/hooks/use-announcements';
import { formatDateShort } from '@/lib/date';
import { cn } from '@/lib/utils';
import type { Announcement, AnnouncementType } from '@/services/announcements';

export const ANNOUNCEMENT_TYPES: Record<AnnouncementType, { label: string; className: string }> = {
  informativo: { label: 'Informativo', className: 'bg-slate-600 text-white hover:bg-slate-600' },
  novedad: { label: 'Novedad', className: 'bg-primary text-primary-foreground hover:bg-primary' },
  importante: { label: 'Importante', className: 'bg-red-600 text-white hover:bg-red-600' },
};

/** Fecha de publicación en hora de Colombia (created_at llega en UTC) */
const publishedOn = (createdAt: string) =>
  new Intl.DateTimeFormat('es-CO', {
    timeZone: 'America/Bogota',
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  }).format(new Date(createdAt));

interface AnnouncementsButtonProps {
  announcements: Announcement[];
  unreadIds: Set<string>;
  failed: boolean;
  /** Administrador y rector publican, editan y eliminan */
  canManage: boolean;
  onOpen: () => void;
  onClose: () => void;
  /** Sin anuncio = crear uno nuevo */
  onEdit: (announcement?: Announcement) => void;
  onDelete: (announcement: Announcement) => void;
}

/** Campana de anuncios del sistema. Al cerrarla, los anuncios quedan como vistos. */
export function AnnouncementsButton({
  announcements,
  unreadIds,
  failed,
  canManage,
  onOpen,
  onClose,
  onEdit,
  onDelete,
}: AnnouncementsButtonProps) {
  const [open, setOpen] = useState(false);
  const unread = unreadIds.size;

  const handleOpenChange = (next: boolean) => {
    setOpen(next);
    if (next) onOpen();
    else onClose();
  };

  const handleEdit = (announcement?: Announcement) => {
    handleOpenChange(false);
    onEdit(announcement);
  };

  return (
    <Popover open={open} onOpenChange={handleOpenChange}>
      <PopoverTrigger asChild>
        <Button
          variant="outline"
          size="icon"
          className="relative h-9 w-9"
          aria-label={unread > 0 ? `Anuncios del sistema, ${unread} sin leer` : 'Anuncios del sistema'}
          title="Anuncios"
        >
          <Bell className="h-4 w-4" />
          {unread > 0 && (
            <span className="absolute -right-1.5 -top-1.5 flex h-5 min-w-5 items-center justify-center rounded-full bg-red-600 px-1 text-[11px] font-semibold leading-none text-white">
              {unread > 9 ? '9+' : unread}
            </span>
          )}
        </Button>
      </PopoverTrigger>
      <PopoverContent
        align="end"
        collisionPadding={8}
        aria-label="Anuncios del sistema"
        className="w-[26rem] max-w-[calc(100vw-1rem)] max-h-[min(36rem,var(--radix-popover-content-available-height))] overflow-y-auto p-0"
      >
        <div className="flex min-h-14 items-center justify-between gap-3 border-b border-border px-4 py-2">
          <h2 className="text-base font-semibold">Anuncios del sistema</h2>
          {canManage && (
            <Button size="sm" onClick={() => handleEdit()}>
              <Plus className="mr-1 h-4 w-4" />
              Nuevo
            </Button>
          )}
        </div>

        {failed && (
          <p className="px-4 py-3 text-sm text-destructive">
            No se pudieron cargar los anuncios. Intente de nuevo más tarde.
          </p>
        )}
        {!failed && announcements.length === 0 && (
          <p className="px-4 py-8 text-center text-sm text-muted-foreground">No hay anuncios por ahora</p>
        )}

        <ul className="divide-y divide-border">
          {announcements.map(announcement => {
            const type = ANNOUNCEMENT_TYPES[announcement.type];
            const expired = isExpired(announcement);
            return (
              <li key={announcement.id} className={cn('px-4 py-3', unreadIds.has(announcement.id) && 'bg-primary/5')}>
                <div className="mb-1.5 flex items-center gap-2">
                  <Badge className={type.className}>{type.label}</Badge>
                  {expired && <Badge variant="outline">Vencido</Badge>}
                  <span className="text-xs text-muted-foreground">{publishedOn(announcement.createdAt)}</span>
                  {canManage && (
                    <div className="ml-auto flex">
                      <Button
                        variant="ghost"
                        size="icon"
                        className="h-8 w-8"
                        aria-label={`Editar anuncio: ${announcement.title}`}
                        onClick={() => handleEdit(announcement)}
                      >
                        <Pencil className="h-4 w-4" />
                      </Button>
                      <Button
                        variant="ghost"
                        size="icon"
                        className="h-8 w-8"
                        aria-label={`Eliminar anuncio: ${announcement.title}`}
                        onClick={() => onDelete(announcement)}
                      >
                        <Trash2 className="h-4 w-4" />
                      </Button>
                    </div>
                  )}
                </div>
                <h3 className="break-words text-sm font-semibold">{announcement.title}</h3>
                <p className="mt-1 whitespace-pre-line break-words text-sm">{announcement.body}</p>
                {canManage && announcement.expiresOn && !expired && (
                  <p className="mt-1.5 text-xs text-muted-foreground">
                    Visible hasta el {formatDateShort(announcement.expiresOn)}
                  </p>
                )}
              </li>
            );
          })}
        </ul>
      </PopoverContent>
    </Popover>
  );
}
