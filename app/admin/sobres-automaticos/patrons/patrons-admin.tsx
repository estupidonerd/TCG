"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import { applyPatrons, reviewPatrons, type PatronMode, type PatronReview } from "../actions";
import { NotFoundList, primaryButton, secondaryButton } from "../fields";
import { HELP } from "../help";

const MODES: { mode: PatronMode; label: string }[] = [
  { mode: "add", label: "Marcar como Patreons" },
  { mode: "remove", label: "Quitar de Patreons" },
  { mode: "replace", label: "Reemplazar la lista de Patreons" },
];

export function PatronsAdmin({ patrons }: { patrons: number }) {
  const router = useRouter();
  const [text, setText] = useState("");
  // La revisión y con qué se hizo: si el cuadro cambia, hay que revisar otra vez.
  const [review, setReview] = useState<(PatronReview & { mode: PatronMode; text: string }) | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const stale = review !== null && review.text !== text;

  const check = (mode: PatronMode) => {
    setError(null);
    setNotice(null);
    setReview(null);
    startTransition(async () => {
      const result = await reviewPatrons(mode, text);
      if (!result.ok) return setError(result.error);
      setReview({ ...result, mode, text });
    });
  };

  const confirm = () => {
    if (!review || stale) return;
    setError(null);
    startTransition(async () => {
      const result = await applyPatrons(review.mode, review.text);
      if (!result.ok) return setError(result.error);
      setNotice(`Listo. Entraron: ${review.entering}. Salieron: ${review.leaving}.`);
      setReview(null);
      setText("");
      router.refresh();
    });
  };

  return (
    <div className="flex flex-col gap-4">
      <p className="text-lg">
        Patreons ahora: <span className="font-bold">{patrons}</span>
      </p>
      <FormField label="Correos" hint={HELP.patronEmails}>
        <textarea value={text} onChange={(e) => setText(e.target.value)} rows={8} className={fieldInputClass} />
      </FormField>
      <p className="max-w-2xl text-xs text-marca-noche/60">
        Cada botón primero muestra cuántos entran y cuántos salen; nada cambia hasta que confirmes. «Reemplazar» deja como
        Patreons solo a los pegados. Quitar a alguien pausa sus programaciones de reglas para Patreons sin borrar lo guardado.
      </p>
      <div className="flex flex-wrap gap-2">
        {MODES.map((m) => (
          <button key={m.mode} type="button" onClick={() => check(m.mode)} disabled={pending} className={secondaryButton}>
            {m.label}
          </button>
        ))}
      </div>
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm">
          {notice}
        </p>
      )}

      {review && (
        <section aria-live="polite" className="flex flex-col gap-3 rounded-lg border border-marca-noche/15 bg-white p-4">
          <h2 className="text-lg">Revisión: {MODES.find((m) => m.mode === review.mode)?.label}</h2>
          <ul className="text-sm">
            <li>
              Entran: <b>{review.entering}</b>
            </li>
            <li>
              Salen: <b>{review.leaving}</b>
            </li>
            <li>
              Sin cambio: <b>{review.unchanged}</b>
            </li>
            <li>
              Reglas activas para Patreons: <b>{review.activeRules}</b>
              {review.entering > 0 && review.activeRules > 0 && " (quienes entran reciben sus programaciones)"}
            </li>
          </ul>
          <NotFoundList emails={review.notFound} />
          {stale && (
            <p className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm font-semibold">
              Cambiaste los correos después de revisar. Vuelve a elegir la acción.
            </p>
          )}
          <div className="flex gap-3">
            <button type="button" onClick={confirm} disabled={pending || stale} className={primaryButton}>
              {pending ? "Aplicando…" : `Confirmar (entran: ${review.entering}, salen: ${review.leaving})`}
            </button>
            <button type="button" onClick={() => setReview(null)} disabled={pending} className={secondaryButton}>
              Cancelar
            </button>
          </div>
        </section>
      )}
    </div>
  );
}
