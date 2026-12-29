/**
 * Página del panel a la que se vuelve después de iniciar sesión.
 *
 * El login sale a Google y regresa a /auth/callback, así que el estado del router
 * se pierde. Se guarda en sessionStorage: sobrevive a ese viaje y solo vale para
 * la pestaña actual. Se borra al entrar a cualquier página del panel.
 */
const STORAGE_KEY = 'credinova.volver_a';
const DEFAULT_PATH = '/admin/dashboard';

/** Solo rutas internas del panel, nunca la propia pantalla de login. */
function isPanelPath(path: string | null | undefined): path is string {
  return !!path && path.startsWith('/admin/') && !path.startsWith('/admin/login');
}

export function saveReturnPath(path: string | null | undefined): void {
  if (!isPanelPath(path)) return;
  try {
    window.sessionStorage.setItem(STORAGE_KEY, path);
  } catch {
    /* almacenamiento bloqueado: se entrará al Panel */
  }
}

export function getReturnPath(): string {
  try {
    const path = window.sessionStorage.getItem(STORAGE_KEY);
    return isPanelPath(path) ? path : DEFAULT_PATH;
  } catch {
    return DEFAULT_PATH;
  }
}

export function clearReturnPath(): void {
  try {
    window.sessionStorage.removeItem(STORAGE_KEY);
  } catch {
    /* nada que limpiar */
  }
}
