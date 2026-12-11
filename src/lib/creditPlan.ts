import type { CreditPlan, SpecialPlanStatus } from '@/types/application';

/**
 * Reglas de los planes de crédito.
 *
 * - 50/50 y 20/80: los elige el estudiante en el formulario público.
 * - especial: solo de uso interno. Lo asigna el Administrador (requiere
 *   aprobación del Rector) o el Rector (queda aprobado) desde el detalle de la
 *   solicitud. Cuota inicial y saldo financiado se configuran en el momento.
 */

export const MAX_INSTALLMENTS: Record<CreditPlan, number> = {
  '50/50': 2,
  '20/80': 3,
  especial: 3,
};

/** Porcentaje de cuota inicial mínima de cada plan (el especial no tiene mínimo). */
export const INITIAL_PAYMENT_RATE: Record<CreditPlan, number> = {
  '50/50': 0.5,
  '20/80': 0.2,
  especial: 0,
};

/** Nombre visible del plan: "Plan 50/50", "Plan 20/80", "Plan Especial". */
export function creditPlanLabel(plan?: string | null): string {
  if (!plan) return 'N/A';
  if (plan === 'especial') return 'Plan Especial';
  return `Plan ${plan}`;
}

/** Cuota inicial mínima sugerida (entera) para un plan y valor de semestre. */
export function suggestedInitialPayment(plan: CreditPlan, semesterValue: number): number {
  return Math.trunc((semesterValue || 0) * INITIAL_PAYMENT_RATE[plan]);
}

/**
 * Saldo financiado. En los planes 50/50 y 20/80 es el valor del semestre menos
 * la cuota inicial; en el Plan Especial es el valor configurado internamente.
 */
export function getFinancedAmount(app: {
  creditPlan?: string | null;
  semesterValue?: number | null;
  initialPayment?: number | null;
  financedAmount?: number | null;
}): number | undefined {
  if (app.creditPlan === 'especial' && app.financedAmount != null) {
    return Number(app.financedAmount);
  }
  if (app.semesterValue != null && app.initialPayment != null) {
    return Number(app.semesterValue) - Number(app.initialPayment);
  }
  return app.financedAmount != null ? Number(app.financedAmount) : undefined;
}

export const SPECIAL_PLAN_STATUS_LABELS: Record<SpecialPlanStatus, string> = {
  pendiente_rector: 'Pendiente aprobación Rector',
  aprobado_rector: 'Aprobado por el Rector',
  rechazado_rector: 'Rechazado por el Rector',
};
