import { useState } from 'react';
import { useForm } from 'react-hook-form';
import { zodResolver } from '@hookform/resolvers/zod';
import * as z from 'zod';
import { ArrowLeft, History, Loader2 } from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Form, FormControl, FormField, FormItem, FormLabel, FormMessage } from '@/components/ui/form';
import { Input } from '@/components/ui/input';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select';
import { getPreviousCreditData } from '@/services/applications';

const documentNumberSchema = z.string().regex(/[0-9A-Za-z]/, 'Campo requerido');

const previousCreditSchema = z.object({
  studentDocumentType: z.enum(['CC', 'TI']),
  studentDocumentNumber: documentNumberSchema,
  studentDocumentExpeditionDate: z.string().min(1, 'Campo requerido'),
  cosignerDocumentType: z.enum(['CC', 'CE']),
  cosignerDocumentNumber: documentNumberSchema,
  cosignerDocumentExpeditionDate: z.string().min(1, 'Campo requerido'),
});

type PreviousCreditFormData = z.infer<typeof previousCreditSchema>;

const PEOPLE = [
  {
    title: 'Estudiante',
    documentTypes: ['CC', 'TI'],
    typeField: 'studentDocumentType',
    numberField: 'studentDocumentNumber',
    dateField: 'studentDocumentExpeditionDate',
  },
  {
    title: 'Deudor Solidario',
    documentTypes: ['CC', 'CE'],
    typeField: 'cosignerDocumentType',
    numberField: 'cosignerDocumentNumber',
    dateField: 'cosignerDocumentExpeditionDate',
  },
] as const;

interface PreviousCreditFormProps {
  onBack: () => void;
  /** Recibe las secciones A y B del crédito anterior (columnas de la BD). */
  onLoaded: (data: Record<string, unknown>) => void;
}

/** Pide los documentos del estudiante y del deudor para retomar su último crédito aprobado. */
export default function PreviousCreditForm({ onBack, onLoaded }: PreviousCreditFormProps) {
  const [isLoading, setIsLoading] = useState(false);
  const form = useForm<PreviousCreditFormData>({
    resolver: zodResolver(previousCreditSchema),
    defaultValues: {
      studentDocumentType: 'CC',
      studentDocumentNumber: '',
      studentDocumentExpeditionDate: '',
      cosignerDocumentType: 'CC',
      cosignerDocumentNumber: '',
      cosignerDocumentExpeditionDate: '',
    },
  });

  const onSubmit = async (values: PreviousCreditFormData) => {
    setIsLoading(true);
    const result = await getPreviousCreditData(values);
    setIsLoading(false);

    if (!result.success || !result.data) {
      toast.error(result.error, { duration: 8000 });
      return;
    }
    onLoaded(result.data);
  };

  return (
    <Form {...form}>
      <form onSubmit={form.handleSubmit(onSubmit)} className="space-y-6 py-4">
        {PEOPLE.map((person) => (
          <fieldset key={person.title} className="space-y-3">
            <legend className="text-sm font-semibold">{person.title}</legend>
            <div className="grid grid-cols-[6rem_1fr] gap-3">
              <FormField
                control={form.control}
                name={person.typeField}
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Tipo Doc.</FormLabel>
                    <Select onValueChange={field.onChange} value={field.value}>
                      <FormControl>
                        <SelectTrigger>
                          <SelectValue />
                        </SelectTrigger>
                      </FormControl>
                      <SelectContent>
                        {person.documentTypes.map((type) => (
                          <SelectItem key={type} value={type}>{type}</SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                    <FormMessage />
                  </FormItem>
                )}
              />
              <FormField
                control={form.control}
                name={person.numberField}
                render={({ field }) => (
                  <FormItem>
                    <FormLabel>Número de documento</FormLabel>
                    <FormControl>
                      <Input {...field} inputMode="numeric" autoComplete="off" placeholder="Número" />
                    </FormControl>
                    <FormMessage />
                  </FormItem>
                )}
              />
            </div>
            <FormField
              control={form.control}
              name={person.dateField}
              render={({ field }) => (
                <FormItem>
                  <FormLabel>Fecha de expedición del documento</FormLabel>
                  <FormControl>
                    <Input {...field} type="date" />
                  </FormControl>
                  <FormMessage />
                </FormItem>
              )}
            />
          </fieldset>
        ))}

        <div className="flex flex-col-reverse sm:flex-row gap-3">
          <Button type="button" variant="outline" size="lg" onClick={onBack} disabled={isLoading}>
            <ArrowLeft className="mr-2 h-5 w-5" />
            Volver
          </Button>
          <Button type="submit" size="lg" className="sm:flex-1" disabled={isLoading}>
            {isLoading ? (
              <Loader2 className="mr-2 h-5 w-5 animate-spin" />
            ) : (
              <History className="mr-2 h-5 w-5" />
            )}
            {isLoading ? 'Buscando...' : 'Cargar mis datos'}
          </Button>
        </div>
      </form>
    </Form>
  );
}
