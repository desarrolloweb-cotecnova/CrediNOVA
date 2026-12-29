import { CircleHelp, Lightbulb } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover';
import { getPageHelp } from '@/lib/page-help';

interface PageHelpButtonProps {
  pathname: string;
  title: string;
}

/** Botón de ayuda: explica qué contiene la página actual y qué se puede hacer en ella. */
export function PageHelpButton({ pathname, title }: PageHelpButtonProps) {
  const help = getPageHelp(pathname);
  if (!help) return null;

  return (
    <Popover>
      <PopoverTrigger asChild>
        <Button variant="outline" size="icon" className="h-9 w-9" aria-label="Ayuda de esta página" title="Ayuda">
          <CircleHelp className="h-4 w-4" />
        </Button>
      </PopoverTrigger>
      <PopoverContent
        align="end"
        collisionPadding={8}
        aria-label={`Ayuda: ${title}`}
        className="w-[26rem] max-w-[calc(100vw-1rem)] max-h-[min(36rem,var(--radix-popover-content-available-height))] overflow-y-auto p-0"
      >
        <div className="border-b border-border px-4 py-3">
          <p className="text-xs text-muted-foreground">Ayuda de esta página</p>
          <h2 className="text-base font-semibold">{title}</h2>
        </div>
        <div className="space-y-4 p-4 text-sm">
          <p className="text-pretty">{help.description}</p>
          <div>
            <h3 className="mb-2 text-sm font-semibold">¿Qué puede hacer aquí?</h3>
            <ul className="list-disc space-y-1.5 pl-5 marker:text-primary">
              {help.actions.map(action => (
                <li key={action}>{action}</li>
              ))}
            </ul>
          </div>
          {help.tips && (
            <div className="rounded-md bg-muted p-3">
              <h3 className="mb-2 flex items-center gap-2 text-sm font-semibold">
                <Lightbulb className="h-4 w-4 text-primary" />
                Tenga en cuenta
              </h3>
              <ul className="space-y-1.5">
                {help.tips.map(tip => (
                  <li key={tip}>{tip}</li>
                ))}
              </ul>
            </div>
          )}
        </div>
      </PopoverContent>
    </Popover>
  );
}
