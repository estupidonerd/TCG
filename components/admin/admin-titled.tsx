// El título de una pantalla del admin sobre su contenido.
export function AdminTitled({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div className="flex flex-col gap-6">
      <h1 className="text-2xl">{title}</h1>
      {children}
    </div>
  );
}
