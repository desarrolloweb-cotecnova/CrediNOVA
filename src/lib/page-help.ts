/**
 * Textos del botón de ayuda de la cabecera del panel, uno por página.
 * Al cambiar lo que hace una página, actualizar aquí su texto.
 */
export interface PageHelp {
  /** Qué contiene la página */
  description: string;
  /** Qué se puede hacer en ella */
  actions: string[];
  /** Aclaraciones para usarla bien */
  tips?: string[];
}

const PAGE_HELP: Record<string, PageHelp> = {
  '/admin/dashboard': {
    description:
      'Es la pantalla de inicio. Resume cómo van las solicitudes de crédito y muestra las 10 más recientes.',
    actions: [
      'Ver cuántas solicitudes hay en total, en borrador, en revisión, aprobadas y pendientes del Rector.',
      'Consultar el valor aprobado.',
      'Abrir una solicitud reciente con un clic en su código.',
    ],
    tips: [
      '«Aprobadas» y «Valor Aprobado» también incluyen las que están pendientes de firma y las de matrícula autorizada.',
      '«Valor Aprobado» suma el valor completo del semestre, no solo lo financiado.',
    ],
  },
  '/admin/solicitudes': {
    description:
      'Contiene todas las solicitudes de crédito, incluidos los borradores, con su estudiante, programa, valor, estado y fecha.',
    actions: [
      'Buscar por código, nombre del estudiante o número de cédula.',
      'Filtrar por estado con las pestañas; el número indica cuántas hay en cada una.',
      'Encontrar en «Requiere Rector» las que esperan una decisión del Rector.',
      'Abrir una solicitud con «Ver» para revisarla y gestionarla.',
    ],
    tips: [
      'La columna «Alerta» señala las que requieren al Rector o tienen una eliminación pendiente.',
      'Si no encuentra una solicitud, pulse «Limpiar» para quitar la búsqueda y los filtros.',
    ],
  },
  '/admin/solicitudes/:id': {
    description:
      'Muestra toda la información de una solicitud. Aquí se revisa, se aprueba, se envía a firma y se autoriza la matrícula.',
    actions: [
      'Verificar las secciones A a E: «Cumple», «No cumple» o «Requiere aprobación del Rector», con una nota.',
      'Diligenciar la tabla de amortización (fecha y valor de cada cuota) en la Sección D.',
      'En la pestaña «Firmas», generar el PDF y registrar los enlaces de ZapSign.',
      'En «Matrícula Financiera», imprimir la autorización cuando las firmas estén completas.',
      'Rechazar la solicitud, solicitar su eliminación y consultar los historiales de cambios.',
    ],
    tips: [
      'El estado cambia solo: pasa a «Aprobado» cuando todas las secciones cumplen y la amortización está completa, y a «Requiere ajustes» si alguna no cumple.',
      'Los datos solo los editan el administrador y el Rector, mientras esté en revisión o requiera ajustes.',
      'Las pestañas «Firmas» y «Matrícula Financiera» aparecen cuando la solicitud llega a esa etapa.',
    ],
  },
  '/admin/reportes': {
    description:
      'Permite generar un listado de solicitudes con sus totales, para analizarlo, imprimirlo o llevarlo a Excel.',
    actions: [
      'Filtrar por estado, plan de crédito y rango de fechas.',
      'Pulsar «Generar Reporte» para ver los totales y la tabla.',
      'Descargar el resultado con «Exportar Excel» o imprimirlo con «Imprimir».',
    ],
    tips: [
      'Después de cambiar un filtro, genere el reporte otra vez.',
      'Los borradores no se incluyen en los reportes.',
    ],
  },
  '/admin/costos-estudio': {
    description: 'Contiene el valor del estudio de crédito que paga el estudiante, registrado por año.',
    actions: [
      'Agregar el valor de un año nuevo.',
      'Editar con el lápiz el valor de un año registrado.',
      'Eliminar un registro con la papelera.',
    ],
    tips: [
      'La página de inicio muestra el valor del año más reciente: al agregar el del año siguiente, se publica de inmediato.',
    ],
  },
  '/admin/programas': {
    description: 'Contiene los programas académicos y el valor de su matrícula.',
    actions: [
      'Agregar un programa con su valor de matrícula.',
      'Editar con el lápiz el nombre o el valor.',
      'Activar o desactivar un programa con el interruptor.',
      'Eliminar un programa con la papelera.',
    ],
    tips: [
      'El valor de la matrícula llena automáticamente el valor del semestre en el formulario del estudiante.',
      'Los programas inactivos no aparecen en el formulario. Si un programa deja de ofrecerse, es mejor desactivarlo que eliminarlo.',
    ],
  },
  '/admin/configuracion-correo': {
    description:
      'Permite comprobar que el sistema envía correos y consultar a quién se notifica en cada evento.',
    actions: [
      'Enviar un correo de prueba a la dirección que indique.',
      'Ver el resultado del envío y, si falla, las posibles causas.',
      'Consultar qué correos automáticos recibe cada destinatario.',
    ],
    tips: ['Si el correo de prueba falla, informe al administrador del sistema el error que aparece.'],
  },
  '/admin/usuarios': {
    description:
      'Contiene las personas con acceso al panel, con su rol y estado. Solo está disponible para el administrador y el Rector.',
    actions: [
      'Crear un usuario con «Nuevo usuario».',
      'Editar los datos, el rol o el estado de un usuario.',
      'Eliminar un usuario que ya no deba tener acceso.',
    ],
    tips: [
      'Quien entra por primera vez con su cuenta de Google institucional queda «Inactivo»: debe activarlo aquí para que pueda ingresar.',
    ],
  },
  '/admin/monitoreo-supabase': {
    description:
      'Muestra el uso de los recursos técnicos de la plataforma (base de datos, almacenamiento, usuarios y conexiones) frente a los límites del plan.',
    actions: ['Pulsar «Refrescar datos» para consultar el uso actual.'],
    tips: ['Es una página de consulta. Si algún recurso se acerca a su límite, informe al administrador del sistema.'],
  },
};

export function getPageHelp(pathname: string): PageHelp | undefined {
  const path = pathname.replace(/\/+$/, '');
  if (path.startsWith('/admin/solicitudes/')) return PAGE_HELP['/admin/solicitudes/:id'];
  return PAGE_HELP[path];
}
