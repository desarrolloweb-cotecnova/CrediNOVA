import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { FileText, History, PlusCircle, Loader2 } from 'lucide-react';
import { toast } from 'sonner';
import { getDraftByCode } from '@/services/applications';
import PreviousCreditForm from '@/components/application/PreviousCreditForm';

interface StartApplicationDialogProps {
  open: boolean;
  onClose: () => void;
}

export default function StartApplicationDialog({
  open,
  onClose,
}: StartApplicationDialogProps) {
  const navigate = useNavigate();
  const [recoveryCode, setRecoveryCode] = useState('');
  const [isRecovering, setIsRecovering] = useState(false);
  const [showPreviousCredit, setShowPreviousCredit] = useState(false);

  const handleClose = () => {
    setShowPreviousCredit(false);
    onClose();
  };

  const handlePreviousCreditLoaded = (data: Record<string, unknown>) => {
    // Es una solicitud nueva: no debe quedar enlazada a un borrador abierto antes
    sessionStorage.removeItem('draftData');
    sessionStorage.removeItem('draftCode');
    sessionStorage.removeItem('draftCurrentStep');
    sessionStorage.setItem('previousCreditData', JSON.stringify(data));

    handleClose();
    navigate('/solicitud/nueva');
  };

  const handleNewApplication = () => {
    onClose();
    navigate('/solicitud/nueva');
  };

  const handleRecoverDraft = async () => {
    if (!recoveryCode.trim()) {
      toast.error('Por favor ingrese un código de recuperación');
      return;
    }

    setIsRecovering(true);
    
    try {
      const code = recoveryCode.trim().toUpperCase();
      
      // Obtener el borrador desde la base de datos
      const result = await getDraftByCode(code);
      
      if (!result.success || !result.draft) {
        toast.error('No se encontró un borrador con ese código');
        setIsRecovering(false);
        return;
      }

      // Verificar que no esté cancelado
      if (result.draft.status === 'cancelado') {
        toast.error('Este borrador ha sido cancelado y no puede ser recuperado');
        setIsRecovering(false);
        return;
      }

      // Guardar los datos del borrador en sessionStorage
      sessionStorage.setItem('draftData', JSON.stringify(result.draft));
      sessionStorage.setItem('draftCode', code);
      sessionStorage.setItem('draftCurrentStep', String(result.draft.draft_current_step || 1));

      toast.success('Borrador recuperado exitosamente');
      
      // Cerrar el diálogo y navegar al formulario
      onClose();
      navigate('/solicitud/nueva');
    } catch (error) {
      console.error('Error al recuperar borrador:', error);
      toast.error('Error al recuperar el borrador');
      setIsRecovering(false);
    }
  };

  return (
    <Dialog open={open} onOpenChange={handleClose}>
      <DialogContent className={`max-w-[calc(100%-2rem)] max-h-[90dvh] overflow-y-auto ${showPreviousCredit ? 'md:max-w-lg' : 'md:max-w-2xl'}`}>
        <DialogHeader>
          <DialogTitle className="text-balance">Solicitud de Crédito Educativo</DialogTitle>
          <DialogDescription className="text-pretty">
            {showPreviousCredit
              ? 'Ingrese los datos de los documentos tal como los registró en su crédito anterior'
              : 'Elija una opción para continuar con su solicitud'}
          </DialogDescription>
        </DialogHeader>

        {showPreviousCredit ? (
          <PreviousCreditForm
            onBack={() => setShowPreviousCredit(false)}
            onLoaded={handlePreviousCreditLoaded}
          />
        ) : (
          <div className="space-y-6 py-4">
            <div className="grid gap-6 md:grid-cols-2">
              {/* Opción 1: Nueva Solicitud */}
              <div className="flex flex-col gap-3">
                <h3 className="text-sm font-semibold">Nueva Solicitud</h3>
                <p className="text-sm text-muted-foreground text-pretty">
                  Inicie una nueva solicitud de crédito educativo desde cero
                </p>
                <Button onClick={handleNewApplication} className="w-full mt-auto" size="lg">
                  <PlusCircle className="mr-2 h-5 w-5" />
                  Iniciar Nueva Solicitud
                </Button>
              </div>

              {/* Opción 2: Retomar datos del crédito anterior */}
              <div className="flex flex-col gap-3 border-t pt-6 md:border-t-0 md:border-l md:pt-0 md:pl-6">
                <h3 className="text-sm font-semibold">Retomar Datos de mi Crédito Anterior</h3>
                <p className="text-sm text-muted-foreground text-pretty">
                  Si tuvo un crédito aprobado el semestre anterior, inicie una nueva solicitud con sus datos y los de su deudor solidario ya diligenciados
                </p>
                <Button
                  onClick={() => setShowPreviousCredit(true)}
                  variant="secondary"
                  className="w-full mt-auto"
                  size="lg"
                >
                  <History className="mr-2 h-5 w-5" />
                  Retomar Crédito Anterior
                </Button>
              </div>
            </div>

            {/* Opción 3: Recuperar Borrador */}
            <div className="space-y-3 border-t pt-6">
              <h3 className="text-sm font-semibold">Recuperar Borrador</h3>
              <p className="text-sm text-muted-foreground text-pretty">
                Si ya tiene un código de borrador, ingréselo para continuar su solicitud
              </p>
              <Label htmlFor="recovery-code" className="block pt-1">Código de Recuperación</Label>
              <div className="grid gap-3 md:grid-cols-2 md:gap-6">
                <Input
                  id="recovery-code"
                  placeholder="Ej: A3K7M9"
                  value={recoveryCode}
                  onChange={(e) => setRecoveryCode(e.target.value.toUpperCase())}
                  maxLength={6}
                  className="h-10 font-mono text-center text-lg tracking-wider"
                />
                <Button
                  onClick={handleRecoverDraft}
                  className="w-full bg-blue-700 text-white hover:bg-blue-800"
                  size="lg"
                  disabled={isRecovering}
                >
                  {isRecovering ? (
                    <>
                      <Loader2 className="mr-2 h-5 w-5 animate-spin" />
                      Recuperando...
                    </>
                  ) : (
                    <>
                      <FileText className="mr-2 h-5 w-5" />
                      Recuperar Borrador
                    </>
                  )}
                </Button>
              </div>
            </div>
          </div>
        )}
      </DialogContent>
    </Dialog>
  );
}
