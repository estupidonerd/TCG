"use client";

import { useEffect, useRef, useState, useTransition, type FormEvent } from "react";
import { CheckboxField, FormField, fieldInputClass } from "@/components/admin/form-field";
import { CardPickerField } from "@/components/admin/card-picker-field";
import { MultiCardPickerField } from "@/components/admin/multi-card-picker-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { MEDAL_ICON_RECOMMENDED } from "@/lib/medals/icon-rules";
import {
  RULE_DEFS,
  describeRule,
  fieldValuesFromRule,
  ruleDef,
  ruleEvaluation,
  type RuleField,
} from "@/lib/medals/rules";
import type { AdminMedal } from "@/lib/medals/types";
import { reevaluateMedal, saveMedal } from "./actions";

export type CardOption = { id: string; name: string };

export function MedalsAdmin({ medals, cards }: { medals: AdminMedal[]; cards: CardOption[] }) {
  // "new" = formulario de una medalla nueva; un id = editando esa; null = solo el listado.
  const [editing, setEditing] = useState<string | "new" | null>(null);
  const current = editing && editing !== "new" ? (medals.find((m) => m.id === editing) ?? null) : null;

  return (
    <div className="flex flex-col gap-6">
      {editing === "new" ? (
        <MedalForm key="new" medal={null} cards={cards} onClose={() => setEditing(null)} />
      ) : (
        <button
          type="button"
          onClick={() => setEditing("new")}
          className="self-start rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro hover:opacity-90"
        >
          Crear una medalla
        </button>
      )}

      <section aria-label="Listado de medallas" className="flex flex-col gap-3">
        <h2 className="text-lg">Medallas del juego ({medals.length})</h2>
        <ul className="flex flex-col gap-3">
          {medals.map((medal) =>
            // Editar abre el formulario en el lugar de la fila (no arriba del todo, fuera de la vista).
            current && current.id === medal.id ? (
              <li key={medal.id}>
                <MedalForm medal={current} cards={cards} onClose={() => setEditing(null)} />
              </li>
            ) : (
              <MedalRow key={medal.id} medal={medal} onEdit={() => setEditing(medal.id)} />
            ),
          )}
        </ul>
      </section>
    </div>
  );
}

function MedalRow({ medal, onEdit }: { medal: AdminMedal; onEdit: () => void }) {
  const [pending, startTransition] = useTransition();
  const [confirming, setConfirming] = useState(false);
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const onDemand = medal.is_automatic && ruleEvaluation(medal.auto_rule) === "on_demand";

  const reevaluate = () => {
    setConfirming(false);
    setMessage(null);
    startTransition(async () => {
      const result = await reevaluateMedal(medal.id);
      setMessage(
        result.ok
          ? {
              ok: true,
              text: `Se revisaron ${result.checked} ${result.checked === 1 ? "jugador" : "jugadores"} y se otorgó a ${result.awarded}${
                result.failed > 0 ? `. No se pudo revisar a ${result.failed}` : ""
              }.`,
            }
          : { ok: false, text: result.error },
      );
    });
  };

  return (
    <li
      className={`flex flex-col gap-3 rounded border p-3 sm:flex-row sm:items-start ${
        medal.is_active ? "border-marca-noche/20 bg-white" : "border-marca-noche/20 bg-marca-noche/5"
      }`}
    >
      <div className="flex h-16 w-16 shrink-0 items-center justify-center rounded border border-marca-noche/10 bg-marca-noche/5">
        {medal.icon_url ? (
          // eslint-disable-next-line @next/next/no-img-element -- ícono que sube el admin, sin recorte
          <img src={medal.icon_url} alt="" className="h-full w-full object-contain" />
        ) : (
          <span className="px-1 text-center text-[10px] text-marca-noche/40">Sin ícono</span>
        )}
      </div>
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="flex flex-wrap items-center gap-2">
          <p className="text-base font-bold text-marca-noche">{medal.name}</p>
          {!medal.is_active && (
            <span className="rounded bg-marca-rojo px-2 py-0.5 text-xs font-bold uppercase text-marca-claro">Desactivada</span>
          )}
          <span className="rounded border border-marca-noche/20 px-2 py-0.5 text-xs font-semibold text-marca-noche/70">
            {medal.is_automatic ? "Automática" : "Manual"}
          </span>
        </div>
        {medal.description && <p className="text-sm text-marca-noche/70">{medal.description}</p>}
        <p className="text-xs text-marca-noche/60">
          {medal.is_automatic ? `Regla: ${describeRule(medal.auto_rule)}. ` : "Se otorga a mano desde Usuarios. "}
          {medal.reward_card_name ? `Carta de recompensa: ${medal.reward_card_name}. ` : "Sin carta de recompensa. "}
          La tienen {medal.holders} {medal.holders === 1 ? "jugador" : "jugadores"}.
        </p>
        {message && (
          <p role="status" className={`text-sm ${message.ok ? "text-marca-violeta" : "text-marca-rojo"}`}>
            {message.text}
          </p>
        )}
      </div>
      <div className="flex shrink-0 flex-wrap gap-2 sm:flex-col">
        <button
          type="button"
          onClick={onEdit}
          className="rounded border border-marca-noche/30 px-3 py-1.5 text-sm font-semibold text-marca-noche hover:bg-marca-noche/5"
        >
          Editar
        </button>
        {onDemand && medal.is_active && (
          <button
            type="button"
            onClick={() => setConfirming(true)}
            disabled={pending}
            className="rounded bg-marca-violeta px-3 py-1.5 text-sm font-semibold text-white hover:opacity-90 disabled:opacity-60"
          >
            {pending ? "Revisando…" : "Volver a evaluar ahora"}
          </button>
        )}
      </div>
      {confirming && (
        <ConfirmDialog
          message={`Se revisará a TODOS los jugadores contra la regla de «${medal.name}» y se otorgará la medalla (con su carta, si tiene) a quien la cumpla y todavía no la tenga. ¿Seguimos?`}
          confirmLabel="Volver a evaluar"
          onConfirm={reevaluate}
          onCancel={() => setConfirming(false)}
        />
      )}
    </li>
  );
}

function MedalForm({ medal, cards, onClose }: { medal: AdminMedal | null; cards: CardOption[]; onClose: () => void }) {
  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [isAutomatic, setIsAutomatic] = useState(medal?.is_automatic ?? false);
  const [ruleType, setRuleType] = useState(medal?.auto_rule?.type ?? RULE_DEFS[0].type);
  // Los valores de los campos de la regla (un solo estado para cualquier tipo).
  const [ruleValues, setRuleValues] = useState<Record<string, string | string[] | undefined>>(
    () => (medal?.auto_rule && ruleDef(medal.auto_rule.type) ? fieldValuesFromRule(medal.auto_rule) : {}),
  );
  const [rewardCardId, setRewardCardId] = useState(medal?.reward_card_id ?? "");
  const [iconPreview, setIconPreview] = useState<string | null>(medal?.icon_url ?? null);
  const [removeIcon, setRemoveIcon] = useState(false);
  const def = ruleDef(ruleType);

  // Al abrirse, la vista se mueve hasta el formulario (instantáneo, sin animación).
  const formRef = useRef<HTMLFormElement>(null);
  useEffect(() => {
    formRef.current?.scrollIntoView({ block: "start" });
  }, []);

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setSaved(false);
    const formData = new FormData(event.currentTarget);
    if (medal) formData.set("id", medal.id);
    if (isAutomatic && def) {
      formData.set("rule_type", def.type);
      for (const field of def.fields) {
        const v = ruleValues[field.key];
        formData.set(`rule_${field.key}`, field.kind === "cards" ? JSON.stringify(Array.isArray(v) ? v : []) : typeof v === "string" ? v : "");
      }
    }
    formData.set("reward_card_id", rewardCardId);
    startTransition(async () => {
      const result = await saveMedal(formData);
      if (result.ok) {
        setSaved(true);
        if (!medal) onClose();
      } else {
        setError(result.error);
      }
    });
  };

  return (
    <form ref={formRef} onSubmit={handleSubmit} className="flex max-w-xl scroll-mt-4 flex-col gap-4 rounded border border-marca-noche/20 bg-white p-4">
      <h2 className="text-lg">{medal ? `Editar «${medal.name}»` : "Nueva medalla"}</h2>
      <ErrorMessage message={error} />
      {saved && (
        <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
          Medalla guardada.
        </p>
      )}

      <FormField label="Nombre">
        <input name="name" type="text" required maxLength={60} defaultValue={medal?.name ?? ""} className={fieldInputClass} />
      </FormField>

      <FormField label="Descripción" hint="Opcional. Sale en la pantalla de Medallas y en la animación de entrega (hasta 300 letras).">
        <textarea name="description" rows={2} maxLength={300} defaultValue={medal?.description ?? ""} className={fieldInputClass} />
      </FormField>

      <div className="flex flex-col gap-2">
        <span className="text-sm font-semibold text-marca-noche">Ícono</span>
        <div className="flex items-center gap-3">
          {/* Se muestra tal cual es: sin recorte circular ni bordes redondeados que lo deformen. */}
          <div className="flex h-20 w-20 shrink-0 items-center justify-center rounded border border-marca-noche/20 bg-marca-noche/5">
            {iconPreview && !removeIcon ? (
              // eslint-disable-next-line @next/next/no-img-element -- vista previa de un archivo local o del ícono guardado
              <img src={iconPreview} alt="" className="h-full w-full object-contain" />
            ) : (
              <span className="px-1 text-center text-[10px] text-marca-noche/40">Sin ícono</span>
            )}
          </div>
          <div className="flex flex-col gap-1">
            <input
              type="file"
              name="icon"
              accept="image/png,image/jpeg,image/webp"
              onChange={(e) => {
                const file = e.target.files?.[0];
                if (file) {
                  setIconPreview(URL.createObjectURL(file));
                  setRemoveIcon(false);
                }
              }}
              className="text-sm text-marca-noche file:mr-2 file:rounded file:border-0 file:bg-marca-violeta file:px-3 file:py-1.5 file:text-sm file:font-semibold file:text-white"
            />
            <span className="text-xs text-marca-noche/60">
              PNG, JPG o WebP de hasta 3 MB. Recomendado: {MEDAL_ICON_RECOMMENDED}. Se muestra tal cual es, sin recortarlo en círculo.
            </span>
          </div>
        </div>
        {medal?.icon_url && (
          <CheckboxField label="Quitar el ícono" name="remove_icon" checked={removeIcon} onChange={setRemoveIcon} />
        )}
      </div>

      <CheckboxField
        label="¿Es automática?"
        name="is_automatic"
        checked={isAutomatic}
        onChange={setIsAutomatic}
        hint="Una automática se otorga sola cuando el jugador cumple su regla. Una manual la das tú desde Usuarios."
      />

      {isAutomatic && (
        <div className="flex flex-col gap-3 rounded border border-marca-noche/15 bg-marca-noche/5 p-3">
          <FormField label="Tipo de regla">
            <select
              value={ruleType}
              onChange={(e) => {
                setRuleType(e.target.value);
                setRuleValues({});
              }}
              className={fieldInputClass}
            >
              {RULE_DEFS.map((d) => (
                <option key={d.type} value={d.type}>
                  {d.label}
                </option>
              ))}
            </select>
          </FormField>
          {def?.evaluation === "on_demand" && (
            <p className="text-xs text-marca-noche/70">
              Esta regla no se revisa sola: solo cuando tocas «Volver a evaluar ahora» en el listado.
            </p>
          )}
          {def?.fields.map((field) => (
            <RuleFieldInput
              key={`${def.type}-${field.key}`}
              field={field}
              value={ruleValues[field.key]}
              cards={cards}
              onChange={(v) => setRuleValues((prev) => ({ ...prev, [field.key]: v }))}
            />
          ))}
        </div>
      )}

      <FormField label="Carta de recompensa" hint="Opcional. Se entrega 1 copia junto con la medalla (también si la carta está inactiva). La carta queda marcada como carta de medalla: no sale en sobres ni de premio por defecto.">
        <CardPickerField cards={cards} value={rewardCardId} onChange={setRewardCardId} placeholder="Buscar la carta de recompensa…" />
      </FormField>

      <FormField label="Orden" hint="De menor a mayor en el listado.">
        <input name="sort_order" type="number" min={0} max={10000} step={1} defaultValue={medal?.sort_order ?? 0} className={`${fieldInputClass} max-w-32`} />
      </FormField>

      <CheckboxField
        label="Medalla activa"
        name="is_active"
        defaultChecked={medal?.is_active ?? true}
        hint="Una medalla desactivada no se otorga por ningún camino (ni sola, ni con el botón, ni a mano). Quien ya la tiene la conserva con su carta."
      />

      <div className="flex gap-2">
        <SubmitButton pending={pending}>{medal ? "Guardar cambios" : "Crear medalla"}</SubmitButton>
        <button
          type="button"
          onClick={onClose}
          className="rounded border border-marca-noche/30 px-4 py-2 text-sm font-semibold text-marca-noche hover:bg-marca-noche/5"
        >
          {saved ? "Cerrar" : "Cancelar"}
        </button>
      </div>
    </form>
  );
}

function RuleFieldInput({
  field,
  value,
  cards,
  onChange,
}: {
  field: RuleField;
  value: string | string[] | undefined;
  cards: CardOption[];
  onChange: (value: string | string[]) => void;
}) {
  if (field.kind === "cards") {
    return (
      <div className="flex flex-col gap-1">
        <span className="text-sm font-semibold text-marca-noche">{field.label}</span>
        <MultiCardPickerField cards={cards} value={Array.isArray(value) ? value : []} onChange={onChange} max={field.max} />
        {field.help && <span className="text-xs text-marca-noche/60">{field.help}</span>}
      </div>
    );
  }
  return (
    <FormField label={field.label} hint={field.help}>
      <input
        type={field.kind === "date" ? "date" : "number"}
        inputMode={field.kind === "integer" ? "numeric" : undefined}
        min={field.kind === "integer" ? field.min : undefined}
        max={field.kind === "integer" ? field.max : undefined}
        step={field.kind === "integer" ? 1 : undefined}
        value={typeof value === "string" ? value : ""}
        onChange={(e) => onChange(e.target.value)}
        className={`${fieldInputClass} max-w-48`}
      />
    </FormField>
  );
}
