import { useEffect, useState } from 'react';
import { AlertTriangle, Loader2, Save, Sparkles } from 'lucide-react';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';
import { CurrencyInput } from '@/components/ui/currency-input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { formatCurrency } from '@/lib/utils';
import {
  MAX_INSTALLMENTS,
  creditPlanLabel,
  getFinancedAmount,
  suggestedInitialPayment,
} from '@/lib/creditPlan';
import type { Application, CreditPlan } from '@/types/application';

export interface PlanEditorValues {
  creditPlan: CreditPlan;
  semesterValue: number;
  initialPayment: number;
  numberOfInstallments: number;
  financedAmount: number;
  paymentDayOfMonth: number | null;
  justification: string;
}

interface PlanEditorDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  application: Application;
  /** true si el usuario es Rector (el Plan Especial queda aprobado de inmediato) */
  isRectorRole: boolean;
  onSave: (values: PlanEditorValues) => Promise<boolean>;
}

const PLAN_OPTIONS: { value: CreditPlan; hint: string }[] = [
  { value: '50/50', hint: 'Cuota inicial mínima 50 %, hasta 2 cuotas' },
  { value: '20/80', hint: 'Cuota inicial mínima 20 %, hasta 3 cuotas' },
  { value: 'especial', hint: 'Uso interno: cuota inicial y saldo configurables, hasta 3 cuotas' },
];

/**
 * Editor de la Sección D (plan de crédito) para Administrador y Rector.
 * Al guardar, la tabla de amortización se borra para diligenciarla de nuevo.
 */
export function PlanEditorDialog({
  open,
  onOpenChange,
  application,
  isRectorRole,
  onSave,
}: PlanEditorDialogProps) {
  const [plan, setPlan] = useState<CreditPlan>(application.creditPlan);
  const [semesterValue, setSemesterValue] = useState(0);
  const [initialPayment, setInitialPayment] = useState(0);
  const [installments, setInstallments] = useState(1);
  const [financedAmount, setFinancedAmount] = useState(0);
  const [paymentDay, setPaymentDay] = useState<number | null>(null);
  const [justification, setJustification] = useState('');
  const [saving, setSaving] = useState(false);

  // Reiniciar el formulario con los datos actuales cada vez que se abre
  useEffect(() => {
    if (!open) return;
    setPlan(application.creditPlan);
    setSemesterValue(Number(application.semesterValue) || 0);
    setInitialPayment(Number(application.initialPayment) || 0);
    setInstallments(application.numberOfInstallments || 1);
    setFinancedAmount(getFinancedAmount(application) ?? 0);
    setPaymentDay(application.paymentDayOfMonth ?? null);
    setJustification(application.creditPlan === 'especial' ? application.specialPlanJustification ?? '' : '');
  }, [open, application]);

  const isSpecial = plan === 'especial';
  const maxInstallments = MAX_INSTALLMENTS[plan];
  const minInitial = suggestedInitialPayment(plan, semesterValue);
  const computedFinanced = isSpecial ? financedAmount : semesterValue - initialPayment;
  const hasAmortization = (application.amortizationSchedule?.length ?? 0) > 0;

  function handlePlanChange(next: CreditPlan) {
    setPlan(next);
    // Ajustar cuotas al máximo del nuevo plan
    setInstallments((n) => Math.min(n, MAX_INSTALLMENTS[next]));
    if (next === 'especial') {
      // Por defecto: sin cuota inicial y 100 % financiado (configurable)
      setInitialPayment(0);
      setFinancedAmount(semesterValue);
    } else {
      setInitialPayment(suggestedInitialPayment(next, semesterValue));
    }
  }

  const errors: string[] = [];
  if (semesterValue <= 0) errors.push('El valor del semestre debe ser mayor que cero.');
  if (initialPayment < 0) errors.push('La cuota inicial no puede ser negativa.');
  if (initialPayment > semesterValue) errors.push('La cuota inicial no puede superar el valor del semestre.');
  if (!isSpecial && initialPayment < minInitial) {
    errors.push(`La cuota inicial del ${creditPlanLabel(plan)} debe ser de al menos ${formatCurrency(minInitial)}.`);
  }
  if (isSpecial && financedAmount <= 0) errors.push('El saldo financiado debe ser mayor que cero.');
  if (isSpecial && initialPayment + financedAmount > semesterValue) {
    errors.push('La cuota inicial más el saldo financiado no puede superar el valor del semestre.');
  }
  if (installments < 1 || installments > maxInstallments) {
    errors.push(`El ${creditPlanLabel(plan)} admite entre 1 y ${maxInstallments} cuotas.`);
  }
  if (isSpecial && justification.trim().length === 0) {
    errors.push('La justificación es obligatoria para el Plan Especial.');
  }

  async function handleSave() {
    if (errors.length > 0) return;
    setSaving(true);
    try {
      const ok = await onSave({
        creditPlan: plan,
        semesterValue,
        initialPayment,
        numberOfInstallments: installments,
        financedAmount: computedFinanced,
        paymentDayOfMonth: paymentDay,
        justification: justification.trim(),
      });
      if (ok) onOpenChange(false);
    } finally {
      setSaving(false);
    }
  }

  return (
    <Dialog open={open} onOpenChange={(o) => !saving && onOpenChange(o)}>
      <DialogContent className="sm:max-w-lg max-h-[90vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Editar plan de crédito</DialogTitle>
          <DialogDescription>
            Sección D – Selección Plan Crédito Educativo
          </DialogDescription>
        </DialogHeader>

        <div className="space-y-5">
          {/* Plan */}
          <div className="space-y-2">
            <Label>Plan</Label>
            <div className="grid gap-2">
              {PLAN_OPTIONS.map((opt) => (
                <button
                  key={opt.value}
                  type="button"
                  onClick={() => handlePlanChange(opt.value)}
                  className={`text-left rounded-md border px-3 py-2 transition-colors ${
                    plan === opt.value
                      ? opt.value === 'especial'
                        ? 'border-violet-500 bg-violet-50 dark:bg-violet-950/30'
                        : 'border-primary bg-primary/5'
                      : 'border-border hover:bg-muted/50'
                  }`}
                >
                  <span className="flex items-center gap-1.5 text-sm font-medium">
                    {opt.value === 'especial' && <Sparkles className="h-3.5 w-3.5 text-violet-600" />}
                    {creditPlanLabel(opt.value)}
                  </span>
                  <span className="block text-xs text-muted-foreground">{opt.hint}</span>
                </button>
              ))}
            </div>
          </div>

          <div className="grid sm:grid-cols-2 gap-4">
            <div className="space-y-1.5">
              <Label>Valor del semestre</Label>
              <CurrencyInput value={semesterValue} onChange={setSemesterValue} />
            </div>
            <div className="space-y-1.5">
              <Label>Cuota inicial</Label>
              <CurrencyInput value={initialPayment} onChange={setInitialPayment} />
              {!isSpecial && (
                <p className="text-xs text-muted-foreground">Mínimo {formatCurrency(minInitial)}</p>
              )}
            </div>
            <div className="space-y-1.5">
              <Label>Saldo financiado</Label>
              {isSpecial ? (
                <CurrencyInput value={financedAmount} onChange={setFinancedAmount} />
              ) : (
                <p className="h-10 flex items-center text-sm font-medium">{formatCurrency(Math.max(computedFinanced, 0))}</p>
              )}
              {isSpecial && (
                <p className="text-xs text-muted-foreground">
                  Puede ser menor que el valor del semestre menos la cuota inicial.
                </p>
              )}
            </div>
            <div className="space-y-1.5">
              <Label>Número de cuotas</Label>
              <Select value={String(installments)} onValueChange={(v) => setInstallments(Number(v))}>
                <SelectTrigger><SelectValue /></SelectTrigger>
                <SelectContent>
                  {Array.from({ length: maxInstallments }, (_, i) => i + 1).map((n) => (
                    <SelectItem key={n} value={String(n)}>{n} {n === 1 ? 'cuota' : 'cuotas'}</SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="space-y-1.5">
              <Label>Día de pago</Label>
              <Select
                value={paymentDay ? String(paymentDay) : undefined}
                onValueChange={(v) => setPaymentDay(Number(v))}
              >
                <SelectTrigger><SelectValue placeholder="Seleccionar…" /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="1">Día 1 de cada mes</SelectItem>
                  <SelectItem value="15">Día 15 de cada mes</SelectItem>
                </SelectContent>
              </Select>
            </div>
          </div>

          {isSpecial && (
            <div className="space-y-1.5">
              <Label htmlFor="special-plan-justification">Justificación *</Label>
              <Textarea
                id="special-plan-justification"
                value={justification}
                onChange={(e) => setJustification(e.target.value)}
                placeholder="Motivo por el que se asigna el Plan Especial"
                rows={3}
              />
              <p className="text-xs text-muted-foreground">
                {isRectorRole
                  ? 'Como Rector, el Plan Especial quedará aprobado de inmediato.'
                  : 'El cambio quedará pendiente de aprobación del Rector y se le enviará un correo.'}
              </p>
            </div>
          )}

          {hasAmortization && (
            <div className="flex gap-2 rounded-md border border-amber-300 bg-amber-50 dark:bg-amber-950/30 p-3 text-sm text-amber-800 dark:text-amber-300">
              <AlertTriangle className="h-4 w-4 shrink-0 mt-0.5" />
              <span>Al guardar se borrará la tabla de amortización actual y deberá diligenciarse de nuevo.</span>
            </div>
          )}

          {errors.length > 0 && (
            <ul className="list-disc pl-5 text-sm text-destructive space-y-0.5">
              {errors.map((e) => <li key={e}>{e}</li>)}
            </ul>
          )}
        </div>

        <DialogFooter>
          <Button variant="outline" onClick={() => onOpenChange(false)} disabled={saving}>
            Cancelar
          </Button>
          <Button onClick={handleSave} disabled={saving || errors.length > 0}>
            {saving
              ? <><Loader2 className="h-4 w-4 mr-2 animate-spin" />Guardando…</>
              : <><Save className="h-4 w-4 mr-2" />Guardar plan</>}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
