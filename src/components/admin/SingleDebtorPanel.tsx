import { useState } from 'react';
import { AlertCircle, CheckCircle, Loader2, Send, UserRound, XCircle } from 'lucide-react';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Label } from '@/components/ui/label';
import { Textarea } from '@/components/ui/textarea';
import { formatDateTime } from '@/lib/date';
import { isSamePersonAsCosigner } from '@/lib/guarantees';
import { cn } from '@/lib/utils';
import type { Application } from '@/types/application';

interface SingleDebtorPanelProps {
  application: Application;
  isRectorRole: boolean;
  /** Administrador o Rector: pueden retirar la novedad */
  canRemove: boolean;
  /** Cada acción devuelve true si se guardó */
  onRequest: (justification: string) => Promise<boolean>;
  onReview: (approve: boolean, notes: string) => Promise<boolean>;
  onRemove: () => Promise<boolean>;
}

const STATUS_BADGE = {
  pendiente_rector: { label: 'Pendiente autorización del Rector', className: 'border-amber-400 text-amber-700 dark:text-amber-300' },
  aprobado_rector: { label: 'Autorizado por el Rector', className: 'border-green-400 text-green-700 dark:text-green-300' },
  rechazado_rector: { label: 'No autorizado por el Rector', className: 'border-red-400 text-red-700 dark:text-red-300' },
} as const;

/**
 * Novedad "un solo deudor" (Sección B): el personal la solicita con una
 * justificación y el Rector decide. Autorizada, los documentos de garantía
 * salen solo con la firma del estudiante.
 */
export function SingleDebtorPanel({
  application, isRectorRole, canRemove, onRequest, onReview, onRemove,
}: SingleDebtorPanelProps) {
  const [showForm, setShowForm] = useState(false);
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [text, setText] = useState('');
  const [isBusy, setIsBusy] = useState(false);

  const status = application.singleDebtorStatus ?? null;
  const isPending = status === 'pendiente_rector';
  const isApproved = status === 'aprobado_rector';
  const samePerson = isSamePersonAsCosigner(application);
  // Después de enviar los documentos a firma la novedad ya no se puede cambiar
  const canChange = ['en_revision', 'requiere_ajustes', 'aprobado'].includes(application.status);

  if (!status && !canChange) return null;

  async function run(action: () => Promise<boolean>) {
    setIsBusy(true);
    try {
      if (await action()) {
        setText('');
        setShowForm(false);
        setConfirmRemove(false);
      }
    } finally {
      setIsBusy(false);
    }
  }

  const tone = isApproved
    ? 'border-green-300 bg-green-50 dark:bg-green-950/30'
    : isPending || samePerson
      ? 'border-amber-300 bg-amber-50 dark:bg-amber-950/30'
      : 'border-border bg-muted/30';

  return (
    <div className={cn('rounded-lg border p-4 space-y-3', tone)}>
      <div className="flex items-center gap-2 flex-wrap">
        <UserRound className="h-4 w-4" />
        <p className="font-medium">Novedad: un solo deudor</p>
        {status && (
          <Badge variant="outline" className={STATUS_BADGE[status].className}>
            {STATUS_BADGE[status].label}
          </Badge>
        )}
      </div>

      {/* Explicación según el caso */}
      {isApproved && (
        <p className="text-sm">
          Esta solicitud no requiere deudor solidario. Los documentos de garantía se generan solo con la
          firma del estudiante; los datos de esta sección quedan únicamente como referencia.
        </p>
      )}
      {!isApproved && !isPending && samePerson && (
        <p className="text-sm flex items-start gap-2 text-amber-900 dark:text-amber-200">
          <AlertCircle className="h-4 w-4 shrink-0 mt-0.5" />
          El documento del deudor solidario es el mismo del estudiante. Para aprobar la solicitud, solicite
          esta novedad al Rector o registre los datos de un deudor solidario.
        </p>
      )}
      {!status && !samePerson && (
        <p className="text-sm text-muted-foreground">
          Úsela cuando rectoría permita que el estudiante sea el único deudor.
        </p>
      )}

      {/* Trazabilidad */}
      {status && (
        <div className="text-sm space-y-1">
          {application.singleDebtorJustification && (
            <p><span className="text-muted-foreground">Justificación:</span> {application.singleDebtorJustification}</p>
          )}
          {application.singleDebtorRequestedBy && (
            <p className="text-muted-foreground">
              Solicitado por {application.singleDebtorRequestedBy}
              {application.singleDebtorRequestedAt && ` · ${formatDateTime(application.singleDebtorRequestedAt)}`}
            </p>
          )}
          {application.singleDebtorReviewedBy && !isPending && (
            <p className="text-muted-foreground">
              {isApproved ? 'Autorizado' : 'Rechazado'} por {application.singleDebtorReviewedBy}
              {application.singleDebtorReviewedAt && ` · ${formatDateTime(application.singleDebtorReviewedAt)}`}
              {application.singleDebtorReviewNotes && ` — ${application.singleDebtorReviewNotes}`}
            </p>
          )}
        </div>
      )}

      {/* Decisión: solo el Rector */}
      {isPending && canChange && isRectorRole && (
        <div className="space-y-2">
          <Label htmlFor="single-debtor-notes" className="text-sm">Observaciones del Rector</Label>
          <Textarea
            id="single-debtor-notes"
            value={text}
            onChange={(e) => setText(e.target.value)}
            placeholder="Opcional al autorizar; obligatorio al rechazar"
            rows={2}
          />
          <div className="flex gap-2 flex-wrap">
            <Button
              size="sm"
              disabled={isBusy}
              onClick={() => run(() => onReview(true, text.trim()))}
              className="bg-green-600 hover:bg-green-700 text-white"
            >
              {isBusy ? <Loader2 className="h-3.5 w-3.5 mr-2 animate-spin" /> : <CheckCircle className="h-3.5 w-3.5 mr-2" />}
              Autorizar un solo deudor
            </Button>
            <Button
              size="sm"
              variant="outline"
              disabled={isBusy || !text.trim()}
              onClick={() => run(() => onReview(false, text.trim()))}
              className="text-destructive border-destructive/40 hover:bg-destructive/10"
            >
              <XCircle className="h-3.5 w-3.5 mr-2" />
              Rechazar y exigir deudor solidario
            </Button>
          </div>
        </div>
      )}
      {isPending && !isRectorRole && (
        <p className="text-xs text-amber-800 dark:text-amber-300">
          La solicitud no avanzará ni se generarán documentos hasta que el Rector decida.
        </p>
      )}

      {/* Solicitar la novedad */}
      {canChange && !isPending && !isApproved && (
        showForm ? (
          <div className="space-y-2">
            <Label htmlFor="single-debtor-reason" className="text-sm">Justificación</Label>
            <Textarea
              id="single-debtor-reason"
              value={text}
              onChange={(e) => setText(e.target.value)}
              placeholder="¿Por qué esta solicitud se tramita solo con el deudor principal?"
              rows={2}
            />
            <p className="text-xs text-muted-foreground">
              {isRectorRole
                ? 'Como Rector, la novedad quedará autorizada de inmediato.'
                : 'Quedará pendiente de autorización y se le enviará un correo al Rector.'}
            </p>
            <div className="flex gap-2 flex-wrap">
              <Button size="sm" disabled={isBusy || !text.trim()} onClick={() => run(() => onRequest(text.trim()))}>
                {isBusy ? <Loader2 className="h-3.5 w-3.5 mr-2 animate-spin" /> : <Send className="h-3.5 w-3.5 mr-2" />}
                {isRectorRole ? 'Autorizar un solo deudor' : 'Enviar al Rector'}
              </Button>
              <Button size="sm" variant="ghost" disabled={isBusy} onClick={() => { setShowForm(false); setText(''); }}>
                Cancelar
              </Button>
            </div>
          </div>
        ) : (
          <Button size="sm" variant="outline" onClick={() => setShowForm(true)}>
            {isRectorRole ? 'Autorizar un solo deudor' : 'Solicitar autorización al Rector'}
          </Button>
        )
      )}

      {/* Retirar la novedad */}
      {canChange && canRemove && (isPending || isApproved) && (
        confirmRemove ? (
          <div className="flex items-center gap-2 flex-wrap">
            <p className="text-sm">
              ¿Retirar la novedad? La Sección B deberá verificarse de nuevo
              {application.status === 'aprobado' && ' y la solicitud volverá a revisión'}.
            </p>
            <Button size="sm" variant="destructive" disabled={isBusy} onClick={() => run(onRemove)}>Retirar novedad</Button>
            <Button size="sm" variant="ghost" disabled={isBusy} onClick={() => setConfirmRemove(false)}>Cancelar</Button>
          </div>
        ) : (
          <Button size="sm" variant="ghost" className="text-muted-foreground" onClick={() => setConfirmRemove(true)}>
            Retirar novedad
          </Button>
        )
      )}
    </div>
  );
}
