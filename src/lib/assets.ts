/**
 * Recursos de marca de CrediNOVA (logos e íconos).
 *
 * Se sirven desde `public/` (independientes de Medo.dev). Al estar centralizados
 * aquí, reemplazar un archivo en `public/images/brand/` actualiza toda la app.
 *
 * NOTA: Los archivos actuales son *placeholders* generados durante la migración
 * (el logo original vivía en el CDN de Medo, inaccesible). Para usar la marca
 * definitiva, reemplaza los archivos en `public/images/brand/` conservando el
 * mismo nombre/ruta y no habrá que tocar el código.
 */

/** Logo horizontal a color — para fondos claros (login, encabezados, tarjetas). */
export const LOGO_URL = '/images/brand/credinova-logo.svg';

/** Ícono cuadrado a color — para fondos claros (avatares, marcas compactas). */
export const LOGO_ICON_URL = '/favicon.svg';

/** Ícono en versión clara — para fondos verdes/oscuros (footer del landing). */
export const LOGO_ICON_LIGHT_URL = '/images/brand/credinova-icon-light.svg';

/** Logo institucional de COTECNOVA — usado en membretes de reportes, documentos y el PDF de garantías. */
export const COTECNOVA_LOGO_URL = '/images/brand/cotecnova-membrete.png';
