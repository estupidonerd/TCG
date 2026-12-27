// Los grupos de campos van en columnas en pantalla ancha y uno debajo de otro en angosta.
export function FieldGroups({ children }: { children: React.ReactNode }) {
  return <div className="grid grid-cols-1 items-start gap-4 lg:grid-cols-2">{children}</div>;
}

// Un recuadro con título y la nota de ayuda una sola vez. Sus campos van en cuadrícula; un grupo nunca comparte fila
// interna con otro.
export function FieldGroup({ title, note, children }: { title: string; note?: string; children: React.ReactNode }) {
  return (
    <fieldset className="flex min-w-0 flex-col gap-3 rounded-lg border border-line p-4">
      <legend className="px-1 text-sm font-bold text-fg">{title}</legend>
      {note && <p className="text-xs text-muted">{note}</p>}
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">{children}</div>
    </fieldset>
  );
}
