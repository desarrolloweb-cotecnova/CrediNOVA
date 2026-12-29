import { useCallback, useEffect, useMemo, useState } from 'react';
import { getAnnouncements, type Announcement } from '@/services/announcements';

// AdminLayout se monta de nuevo en cada página: conservar la última lista evita
// que el contador de la campana parpadee al navegar.
let cachedAnnouncements: Announcement[] = [];

const seenKey = (userId: string) => `credinova_anuncios_vistos_${userId}`;

/** Fecha de hoy en Colombia (YYYY-MM-DD) */
export function todayInColombia(): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Bogota' }).format(new Date());
}

export function isExpired(announcement: Announcement): boolean {
  return !!announcement.expiresOn && announcement.expiresOn < todayInColombia();
}

/**
 * Anuncios del sistema y cuáles no ha visto el usuario.
 * Lo ya visto se recuerda por usuario en este navegador.
 */
export function useAnnouncements(userId: string) {
  const [announcements, setAnnouncements] = useState(cachedAnnouncements);
  const [failed, setFailed] = useState(false);
  const [seenAt, setSeenAt] = useState(() => localStorage.getItem(seenKey(userId)) ?? '');

  const reload = useCallback(async () => {
    try {
      cachedAnnouncements = await getAnnouncements();
      setAnnouncements(cachedAnnouncements);
      setFailed(false);
    } catch (error) {
      console.error('Error al cargar los anuncios:', error);
      setFailed(true);
    }
  }, []);

  useEffect(() => {
    void reload();
  }, [reload]);

  const unreadIds = useMemo(
    () =>
      new Set(
        announcements
          .filter(a => a.createdAt > seenAt && a.createdBy !== userId && !isExpired(a))
          .map(a => a.id),
      ),
    [announcements, seenAt, userId],
  );

  const markAllSeen = useCallback(() => {
    const latest = announcements[0]?.createdAt; // vienen del más reciente al más antiguo
    if (!latest || latest <= seenAt) return;
    localStorage.setItem(seenKey(userId), latest);
    setSeenAt(latest);
  }, [announcements, seenAt, userId]);

  return { announcements, failed, unreadIds, reload, markAllSeen };
}
