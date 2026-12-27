"use client";

import { useState, useTransition, type FormEvent } from "react";
import { fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { giveCosmetic } from "@/app/admin/mercado/estilos/cosmetics-actions";
import type { AdminCosmetic } from "@/lib/cosmetics/types";

// Dar un estilo (skin o dorso) como premio al jugador elegido. No se equipa solo.
export function GiveStyle({ userId, name, cosmetics }: { userId: string; name: string; cosmetics: AdminCosmetic[] }) {
  const [cosmeticId, setCosmeticId] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const give = (event: FormEvent) => {
    event.preventDefault();
    setError(null);
    setNotice(null);
    if (!cosmeticId) return setError("Elige un estilo.");
    startTransition(async () => {
      const result = await giveCosmetic(userId, cosmeticId);
      if (!result.ok) return setError(result.error);
      setNotice(result.delivered ? `Se lo diste a ${name}.` : `${name} ya lo tenía: no cambió nada.`);
      setCosmeticId("");
    });
  };

  if (cosmetics.length === 0) return <p className="text-sm text-muted">Todavía no hay estilos creados.</p>;

  return (
    <form onSubmit={give} className="flex max-w-lg flex-col gap-3">
      <p className="text-sm text-muted">Se lo das como premio. No se equipa solo: el jugador lo elige en Taller &gt; Estilos.</p>
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="text-sm font-semibold text-marca-violeta">
          {notice}
        </p>
      )}
      <select value={cosmeticId} onChange={(e) => setCosmeticId(e.target.value)} className={fieldInputClass} aria-label="Estilo">
        <option value="">Elige un estilo…</option>
        {cosmetics.map((c) => (
          <option key={c.id} value={c.id}>
            {c.kind === "skin" ? "Skin" : "Dorso"} · {c.name}
            {c.active ? "" : " (apagado)"}
          </option>
        ))}
      </select>
      <div>
        <SubmitButton pending={pending}>Dar estilo a {name}</SubmitButton>
      </div>
    </form>
  );
}
