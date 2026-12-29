import { COTECNOVA_LOGO_URL } from '@/lib/assets';
import type { Application } from '@/types/application';
import { buildGuaranteeData, buildGuaranteesDocument } from './document';

const cleanDocument = (value?: string | null) => (value ?? '').replace(/\W/g, '');

/** El estudiante repitió sus propios datos en la sección del deudor solidario. */
export function isSamePersonAsCosigner(app: Application): boolean {
  const student = cleanDocument(app.studentDocumentNumber);
  return student !== '' && student === cleanDocument(app.cosignerDocumentNumber);
}

/** ¿Firma solo el estudiante? (novedad autorizada por el Rector) */
export function hasSingleDebtor(app: Application): boolean {
  return app.singleDebtorStatus === 'aprobado_rector';
}

/** Falta que el Rector autorice que el estudiante sea el único deudor. */
export function needsSingleDebtorDecision(app: Application): boolean {
  return app.singleDebtorStatus === 'pendiente_rector'
    || (isSamePersonAsCosigner(app) && !hasSingleDebtor(app));
}

/** Motivo por el que aún no se pueden generar los documentos, o null si está todo listo. */
export function guaranteesBlocker(app: Application): string | null {
  if (app.singleDebtorStatus === 'pendiente_rector') {
    return 'La novedad de un solo deudor está pendiente de autorización del Rector.';
  }
  if (needsSingleDebtorDecision(app)) {
    return 'El deudor solidario es el mismo estudiante. Solicite la novedad de un solo deudor en la Sección B del Estudio.';
  }
  const rows = app.amortizationSchedule ?? [];
  if (rows.length === 0 || rows.some((row) => !row.dueDate || !(row.amount > 0))) {
    return 'Falta completar la tabla de amortización (Sección D).';
  }
  const required = [app.studentFullName, app.studentDocumentNumber, app.studentEmail];
  if (!hasSingleDebtor(app)) {
    required.push(app.cosignerFullName, app.cosignerDocumentNumber, app.cosignerEmail);
  }
  if (required.some((value) => !value?.trim())) {
    return 'Faltan datos de los firmantes (nombre, documento o correo).';
  }
  return null;
}

/** Genera y descarga el PDF de garantías listo para subir a ZapSign. */
export async function downloadGuaranteesPdf(
  app: Application,
  pagareNumber: string,
  fileName: string
): Promise<void> {
  // pdfmake pesa más de 1 MB: se carga solo al generar el documento
  const { default: pdfMake } = await import('pdfmake/build/pdfmake');
  const url = (path: string) => new URL(path, window.location.origin).href;

  const definition = buildGuaranteesDocument(buildGuaranteeData(app, pagareNumber), {
    membrete: url(COTECNOVA_LOGO_URL),
    credinova: url('/images/brand/credinova-pagare.png'),
  });
  const fonts = {
    LiberationSans: {
      normal: url('/fonts/LiberationSans-Regular.ttf'),
      bold: url('/fonts/LiberationSans-Bold.ttf'),
      italics: url('/fonts/LiberationSans-Italic.ttf'),
      bolditalics: url('/fonts/LiberationSans-Bold.ttf'),
    },
  };

  const blob = await new Promise<Blob>((resolve, reject) => {
    try {
      pdfMake.createPdf(definition, undefined, fonts).getBlob(resolve);
    } catch (err) {
      reject(err);
    }
  });

  const href = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = href;
  link.download = `${fileName}.pdf`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(href), 60_000);
}
