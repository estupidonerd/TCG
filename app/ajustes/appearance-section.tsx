import { ThemeSwitch } from "@/components/theme/theme-switch";

export function AppearanceSection() {
  return (
    <section className="flex flex-col gap-3 rounded-lg border border-line bg-surface p-4" aria-labelledby="apariencia-titulo">
      <h2 id="apariencia-titulo" className="text-lg">
        Apariencia
      </h2>
      <ThemeSwitch />
      <p className="text-xs text-muted">Automático sigue el tema de tu dispositivo. La elección se guarda en este navegador.</p>
    </section>
  );
}
