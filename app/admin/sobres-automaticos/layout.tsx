import { SobresTabs } from "./tabs";

export default function SobresAutomaticosLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex flex-col gap-6">
      <section className="flex flex-col gap-1">
        <h1 className="text-2xl">Sobres automáticos</h1>
        <p className="max-w-3xl text-sm text-marca-noche/70">
          Sobres que les llegan solos a los jugadores, sin código. Los códigos no cambian.
        </p>
      </section>
      <SobresTabs />
      {children}
    </div>
  );
}
