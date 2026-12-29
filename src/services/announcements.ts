import { supabase } from '@/lib/supabase';

/** Servicio de anuncios del sistema (campana de la cabecera del panel) */

export type AnnouncementType = 'informativo' | 'novedad' | 'importante';

export interface AnnouncementInput {
  title: string;
  body: string;
  type: AnnouncementType;
  /** Último día en que se muestra (YYYY-MM-DD); null = sin vencimiento */
  expiresOn: string | null;
}

export interface Announcement extends AnnouncementInput {
  id: string;
  createdBy: string | null;
  createdAt: string;
}

const toRow = (input: AnnouncementInput) => ({
  title: input.title.trim(),
  body: input.body.trim(),
  type: input.type,
  expires_on: input.expiresOn,
});

/** La base de datos oculta los vencidos a quien no es administrador o rector. */
export async function getAnnouncements(): Promise<Announcement[]> {
  const { data, error } = await supabase
    .from('system_announcements')
    .select('id, title, body, type, expires_on, created_by, created_at')
    .order('created_at', { ascending: false })
    .limit(50);

  if (error) throw error;

  return (data || []).map(item => ({
    id: item.id,
    title: item.title,
    body: item.body,
    type: item.type as AnnouncementType,
    expiresOn: item.expires_on,
    createdBy: item.created_by,
    createdAt: item.created_at,
  }));
}

export async function createAnnouncement(input: AnnouncementInput) {
  const { error } = await supabase.from('system_announcements').insert(toRow(input));
  if (error) throw error;
}

export async function updateAnnouncement(id: string, input: AnnouncementInput) {
  // .single() hace fallar la edición si RLS no la permitió (0 filas)
  const { error } = await supabase
    .from('system_announcements')
    .update({ ...toRow(input), updated_at: new Date().toISOString() })
    .eq('id', id)
    .select('id')
    .single();
  if (error) throw error;
}

export async function deleteAnnouncement(id: string) {
  const { error } = await supabase
    .from('system_announcements')
    .delete()
    .eq('id', id)
    .select('id')
    .single();
  if (error) throw error;
}
