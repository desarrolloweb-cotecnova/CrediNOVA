import type { Column, Content, ContentTable, TDocumentDefinitions } from 'pdfmake/interfaces';
import type { AmortizationRow, Application } from '@/types/application';
import { formatDateShort } from '@/lib/date';
import {
  ACTA_CONDICIONES,
  CARTA_CIERRE,
  CARTA_INTRO,
  CARTA_LITERALES,
  PAGARE_CLAUSULAS,
  PODER,
  TEMPLATE_DATE,
  TEMPLATE_VERSION,
  type Run,
} from './template';

export interface GuaranteeSigner {
  name: string;
  documentType: string;
  documentNumber: string;
  email: string;
  phone: string;
}

export interface GuaranteeData {
  pagareNumber: string;
  student: GuaranteeSigner;
  /** null cuando el Rector autorizó un solo deudor: solo firma el estudiante. */
  cosigner: GuaranteeSigner | null;
  installments: AmortizationRow[];
}

const GREEN = '#d5e3d8';
const GREY = '#d9d9d9';

const money = (value: number) => `$${Math.round(value).toLocaleString('es-CO')}`;
const bold = (text: string) => ({ text, bold: true });

/** Datos del documento a partir de la solicitud. */
export function buildGuaranteeData(app: Application, pagareNumber: string): GuaranteeData {
  return {
    pagareNumber,
    student: {
      name: app.studentFullName,
      documentType: app.studentDocumentType,
      documentNumber: app.studentDocumentNumber,
      email: app.studentEmail,
      phone: app.studentPhone,
    },
    cosigner: app.singleDebtorStatus === 'aprobado_rector' ? null : {
      name: app.cosignerFullName,
      documentType: app.cosignerDocumentType,
      documentNumber: app.cosignerDocumentNumber,
      email: app.cosignerEmail,
      phone: app.cosignerPhone,
    },
    installments: app.amortizationSchedule ?? [],
  };
}

function paragraph(runs: Run[], bottom = 9): Content {
  return { text: runs, alignment: 'justify', margin: [0, 0, 0, bottom] };
}

/** "Lugar y fecha: ______", para diligenciar después. */
function blankLine(label: string, width: number, bottom = 9): Content {
  return {
    columns: [
      { width: 'auto', text: bold(label) },
      { width, canvas: [{ type: 'line', x1: 0, y1: 10, x2: width, y2: 10, lineWidth: 0.8 }] },
    ],
    columnGap: 3,
    margin: [0, 0, 0, bottom],
  };
}

function signatureBlock(title: string, signer: GuaranteeSigner): Column {
  return {
    width: '50%',
    stack: [
      { text: title, bold: true, margin: [0, 0, 0, 56] },
      signer.name,
      `${signer.documentType} ${signer.documentNumber}`,
      signer.email,
      signer.phone,
    ],
  };
}

/** Firmas + nota de aceptación, siempre juntas en la misma página. */
function signatures(data: GuaranteeData): Content {
  return {
    unbreakable: true,
    margin: [0, 3, 0, 0],
    stack: [
      {
        columns: [
          signatureBlock('Firma Deudor / Estudiante', data.student),
          data.cosigner ? signatureBlock('Firma Deudor Solidario', data.cosigner) : { width: '50%', text: '' },
        ],
        margin: [0, 0, 0, 9],
      },
      {
        bold: true,
        alignment: 'justify',
        text: data.cosigner
          ? 'NOTA: AL ACEPTAR EL PRESENTE DOCUMENTO EL DEUDOR Y EL DEUDOR SOLIDARIO DECLARAN QUE AUTORIZAN LA FIRMA ELECTRONICA DE MANERA EXPRESA E INEQUIVOCA EN ESTE DOCUMENTO.'
          : 'NOTA: AL ACEPTAR EL PRESENTE DOCUMENTO EL DEUDOR DECLARA QUE AUTORIZA LA FIRMA ELECTRONICA DE MANERA EXPRESA E INEQUIVOCA EN ESTE DOCUMENTO.',
      },
    ],
  };
}

function pageHeader(currentPage: number, pageCount: number): Content {
  const label = (text: string) => ({ text, bold: true, fillColor: GREEN, margin: [0, 4, 0, 4] as [number, number, number, number] });
  const value = (text: string) => ({ text, bold: true, margin: [0, 4, 0, 4] as [number, number, number, number] });
  return {
    margin: [72, 30, 72, 0],
    table: {
      widths: [62, 62, 70, 82, 70, '*'],
      body: [
        [
          { image: 'membrete', fit: [112, 38], colSpan: 2, rowSpan: 2, alignment: 'center', margin: [0, 2, 0, 0] },
          {},
          { text: 'FINANCIERA', bold: true, fillColor: GREEN, colSpan: 4 }, {}, {}, {},
        ],
        [{}, {}, { text: 'ACTA DE COMPROMISO ESTUDIANTE Y GARANTIAS', bold: true, colSpan: 4, margin: [0, 6, 0, 6] }, {}, {}, {}],
        [
          label('Versión:'), value(TEMPLATE_VERSION),
          label('Fecha:'), value(TEMPLATE_DATE),
          label('Página'), value(`${currentPage} de ${pageCount}`),
        ],
      ],
    },
    layout: { hLineColor: () => '#a9c3ae', vLineColor: () => '#a9c3ae', hLineWidth: () => 0.6, vLineWidth: () => 0.6 },
    alignment: 'center',
    fontSize: 10,
  };
}

function actaPage(data: GuaranteeData): Content[] {
  const { student, installments } = data;
  const total = installments.reduce((sum, row) => sum + (row.amount || 0), 0);
  const plan: ContentTable = {
    table: {
      widths: [90, 100, '*'],
      body: [
        [
          { text: 'Fecha', bold: true, fillColor: GREY },
          { text: 'TOTAL', bold: true, fillColor: GREY },
          {
            rowSpan: installments.length + 2,
            stack: [
              bold('PARA GENERAR EL RECIBO DE PAGO'),
              bold('INGRESE AL SIGUIENTE ENLACE:'),
              { text: 'recibo.cotecnova.edu.co', link: 'https://recibo.cotecnova.edu.co', bold: true, color: '#1f5f7a', decoration: 'underline', margin: [0, 6, 0, 6] },
              'o el botón de pago en:',
              { text: 'http://www.cotecnova.edu.co', link: 'http://www.cotecnova.edu.co', bold: true, color: '#1f5f7a', decoration: 'underline', margin: [0, 6, 0, 0] },
            ],
          },
        ],
        ...installments.map((row) => [formatDateShort(row.dueDate), money(row.amount), {}]),
        [{ text: 'TOTAL', bold: true, fillColor: GREY }, { text: money(total), bold: true, fillColor: GREY }, {}],
      ],
      heights: installments.length < 3 ? 22 : 15,
    },
    alignment: 'center',
    margin: [0, 4, 0, 18],
  };

  return [
    { text: 'ACTA DE COMPROMISO ESTUDIANTE', bold: true, alignment: 'center', margin: [0, 0, 0, 22] },
    paragraph([
      'Yo, ', bold(student.name), ' con número de identificación ',
      bold(`${student.documentType} ${student.documentNumber}`),
      ', en mi calidad de estudiante y/o Deudor Principal. Manifiesto libremente que conozco y me comprometo a dar cumplimiento a las condiciones establecidas por la ',
      bold('CORPORACIÓN DE ESTUDIOS TECNOLÓGICOS DEL NORTE DEL VALLE - COTECNOVA') as { text: string; bold: true },
      ', para la adquisición del crédito educativo:',
    ] as Run[]),
    {
      ol: [
        { text: `Plazo ${installments.length} ${installments.length === 1 ? 'cuota' : 'cuotas'}.`, margin: [0, 0, 0, 4] },
        ...ACTA_CONDICIONES.map((runs) => paragraph(runs, 4)),
      ],
      margin: [18, 0, 0, 6],
    },
    plan,
    paragraph(['A continuación, encontrara los documentos para firma electrónica:']),
    {
      ol: ['Pagare a la orden', 'Carta de instrucciones', 'Poder irrevocable para suscribir libranza, pagaré y carta de instrucciones'],
      margin: [18, 0, 0, 9],
    },
    paragraph([
      `Estos documentos deben ser firmados por el estudiante${data.cosigner ? ' y el deudor solidario' : ''}. Una vez firmados electrónicamente le llegara al correo una copia de los documentos para su archivo.`,
    ]),
  ];
}

/** Más compacta que las demás para que el pagaré y sus firmas queden en una sola página. */
function pagarePage(data: GuaranteeData): Content[] {
  return [
    { image: 'credinova', width: 82, alignment: 'center', pageBreak: 'before', margin: [0, -8, 0, 0] },
    { text: 'PAGARE A LA ORDEN', bold: true, alignment: 'center' },
    { text: `No. ${data.pagareNumber}`, bold: true, alignment: 'center', margin: [0, 0, 0, 5] },
    blankLine('Lugar y fecha:', 240, 5),
    blankLine('Fecha de Vencimiento:', 205, 5),
    blankLine('Valor $', 165, 7),
    { fontSize: 8.7, stack: PAGARE_CLAUSULAS.map((runs) => paragraph(runs, 5)) },
    signatures(data),
  ];
}

function cartaPage(data: GuaranteeData): Content[] {
  return [
    { text: 'CARTA DE INSTRUCCIONES', bold: true, alignment: 'center', pageBreak: 'before', margin: [0, 0, 0, 12] },
    blankLine('Lugar y fecha:', 240),
    blankLine('Señores:', 268),
    paragraph([
      { text: `Asunto: AUTORIZACION E INSTRUCCIONES PARA EL DILIGENCIAMIENTO DEL PAGARÉ No ${data.pagareNumber}`, bold: true },
    ]),
    paragraph(CARTA_INTRO),
    ...CARTA_LITERALES.map((runs, i) => paragraph([{ text: `${'abcde'[i]}) `, bold: true }, ...runs], 2)),
    { text: '', margin: [0, 0, 0, 7] },
    ...CARTA_CIERRE.map((runs) => paragraph(runs)),
    signatures(data),
  ];
}

function poderPage(data: GuaranteeData): Content[] {
  return [
    {
      text: 'PODER IRREVOCABLE PARA SUSCRIBIR LIBRANZA, PAGARÉ Y CARTA DE INSTRUCCIONES',
      bold: true, alignment: 'center', pageBreak: 'before', margin: [0, 0, 0, 12],
    },
    ...PODER.map((runs) => paragraph(runs)),
    signatures(data),
  ];
}

function controlPage(): Content[] {
  const head = (text: string) => ({ text, bold: true });
  return [
    { text: 'Fecha de Revisión: Diciembre, 29 de 2026', italics: true, fontSize: 10, pageBreak: 'before', margin: [0, 0, 0, 24] },
    { text: 'ELABORACIÓN Y APROBACIÓN', bold: true, fontSize: 10, alignment: 'center', margin: [0, 0, 0, 10] },
    {
      table: {
        widths: ['*', '*', '*'],
        body: [
          [head('ELABORADO POR'), head('REVISADO POR'), head('APROBADO POR')],
          ['Crédito y Cartera', 'Contador', 'Contador'],
        ],
      },
      alignment: 'center', fontSize: 10, margin: [0, 0, 0, 12],
    },
    { text: 'CONTROL DE CAMBIOS', bold: true, fontSize: 10, alignment: 'center', margin: [0, 0, 0, 10] },
    {
      table: {
        widths: ['*', '*', '*', '*'],
        body: [
          [head('VERSIÓN ACTUAL'), head('DETALLE DEL CAMBIO'), head('NUEVA VERSIÓN'), head('FECHA DE APROBACIÓN')],
          ['4', 'Actualización de contenido', '5', '2026-06-16'],
          ['5', 'Plazo de cinco (5) días hábiles para aplicar la sanción por mora', TEMPLATE_VERSION, TEMPLATE_DATE],
        ],
      },
      alignment: 'center', fontSize: 10,
    },
  ];
}

/** Definición pdfmake del formato completo. `images` se resuelve en quien la dibuja. */
export function buildGuaranteesDocument(
  data: GuaranteeData,
  images: { membrete: string; credinova: string }
): TDocumentDefinitions {
  return {
    pageSize: 'LETTER',
    pageMargins: [72, 112, 72, 24],
    info: { title: `Pagaré ${data.pagareNumber}`, author: 'COTECNOVA' },
    defaultStyle: { font: 'LiberationSans', fontSize: 9 },
    images,
    header: pageHeader,
    content: [
      ...actaPage(data),
      ...pagarePage(data),
      ...cartaPage(data),
      ...poderPage(data),
      ...controlPage(),
    ],
  };
}
