"use client";

import { useEffect, useMemo, useRef, useState, useTransition, type FormEvent } from "react";
import { CheckboxField, FormField, fieldInputClass } from "@/components/admin/form-field";
import { CardPickerField } from "@/components/admin/card-picker-field";
import { MultiCardPickerField } from "@/components/admin/multi-card-picker-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { TitlePreview } from "@/components/admin/medal-preview";
import { MEDAL_ICON_RECOMMENDED } from "@/lib/medals/icon-rules";
import { previewNames } from "@/lib/medals/naming";
import { RULE_DEFS, describeRule, fieldValuesFromRule, fixedFields, ruleDef, type RuleField } from "@/lib/medals/rules";
import type { AdminFamily, AdminLevel, AdminTitle } from "@/lib/medals/types";
import { reevaluateFamily, saveFamily } from "./actions";

export type CardOption = { id: string; name: string };

export function FamiliesAdmin({ families, titles, cards }: { families: AdminFamily[]; titles: AdminTitle[]; cards: CardOption[] }) {
  // "new" = formulario de una familia nueva; un id = editando esa; null = solo el listado.
  const [editing, setEditing] = useState<string | "new" | null>(null);

  return (
    <div className="flex flex-col gap-6">
      {editing === "new" ? (
        <FamilyForm family={null} titles={titles} cards={cards} onClose={() => setEditing(null)} />
      ) : (
        <button
          type="button"
          onClick={() => setEditing("new")}
          className="self-start rounded bg-marca-rojo px-4 py-2 text-sm font-semibold text-marca-claro hover:opacity-90"
        >
          Crear una familia
        </button>
      )}

      <section aria-label="Listado de familias" className="flex flex-col gap-3">
        <h2 className="text-lg">Familias ({families.length})</h2>
        <ul className="flex flex-col gap-3">
          {families.map((family) =>
            // Editar abre el formulario en el lugar de la fila (no arriba del todo, fuera de la vista).
            editing === family.id ? (
              <li key={family.id}>
                <FamilyForm family={family} titles={titles} cards={cards} onClose={() => setEditing(null)} />
              </li>
            ) : (
              <FamilyRow key={family.id} family={family} cards={cards} onEdit={() => setEditing(family.id)} />
            ),
          )}
        </ul>
      </section>
    </div>
  );
}

function ruleSummary(family: AdminFamily): string {
  if (!family.rule_type) return "Manual: se otorga a mano desde Usuarios.";
  const def = ruleDef(family.rule_type);
  if (!def) return "Regla desconocida.";
  if (def.levelField) return `Regla: ${def.label.toLowerCase()}.`;
  return `Regla: ${describeRule({ type: def.type, ...family.rule_params })}.`;
}

function FamilyRow({ family, cards, onEdit }: { family: AdminFamily; cards: CardOption[]; onEdit: () => void }) {
  const [pending, startTransition] = useTransition();
  const [confirming, setConfirming] = useState(false);
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const def = ruleDef(family.rule_type);

  const reevaluate = () => {
    setConfirming(false);
    setMessage(null);
    startTransition(async () => {
      const result = await reevaluateFamily(family.id);
      setMessage(
        result.ok
          ? {
              ok: true,
              text: `Se revisaron ${result.checked} ${result.checked === 1 ? "jugador" : "jugadores"} y se otorgaron ${result.awarded} ${
                result.awarded === 1 ? "medalla" : "medallas"
              }${result.failed > 0 ? `. Fallaron ${result.failed}` : ""}.`,
            }
          : { ok: false, text: result.error },
      );
    });
  };

  return (
    <li className={`flex flex-col gap-3 rounded border border-marca-noche/20 p-3 sm:flex-row sm:items-start ${family.is_active ? "bg-white" : "bg-marca-noche/5"}`}>
      <div className="flex h-16 w-16 shrink-0 items-center justify-center rounded border border-marca-noche/10 bg-marca-noche/5">
        {family.icon_url ? (
          // eslint-disable-next-line @next/next/no-img-element -- ícono que sube el admin, sin recorte
          <img src={family.icon_url} alt="" className="h-full w-full object-contain" />
        ) : (
          <span className="px-1 text-center text-[10px] text-marca-noche/40">Sin ícono</span>
        )}
      </div>
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="flex flex-wrap items-center gap-2">
          <p className="text-base font-bold text-marca-noche">{family.name}</p>
          {!family.is_active && <span className="rounded bg-marca-rojo px-2 py-0.5 text-xs font-bold uppercase text-marca-claro">Desactivada</span>}
        </div>
        <p className="text-xs text-marca-noche/60">{ruleSummary(family)}</p>
        <ul className="flex flex-col gap-0.5">
          {family.levels.map((level) => (
            <li key={level.id} className={`text-sm ${level.is_active ? "text-marca-noche" : "text-marca-noche/40 line-through"}`}>
              <span className="font-semibold">{level.name}</span>
              <span className="text-marca-noche/60">
                {def?.levelField && level.value !== null ? ` · ${level.value}` : ""} · {level.holders} {level.holders === 1 ? "jugador" : "jugadores"}
                {level.reward_card_id ? ` · carta: ${cards.find((c) => c.id === level.reward_card_id)?.name ?? "ya no existe"}` : ""}
                {level.is_active ? "" : " · desactivado"}
              </span>
            </li>
          ))}
        </ul>
        {message && (
          <p role="status" className={`text-sm ${message.ok ? "text-marca-violeta" : "text-marca-rojo"}`}>
            {message.text}
          </p>
        )}
      </div>
      <div className="flex shrink-0 flex-wrap gap-2 sm:flex-col">
        <button type="button" onClick={onEdit} className="rounded border border-marca-noche/30 px-3 py-1.5 text-sm font-semibold text-marca-noche hover:bg-marca-noche/5">
          Editar
        </button>
        {family.rule_type && family.is_active && (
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
          message={`Se revisará a TODOS los jugadores contra la regla de «${family.name}» y se otorgarán los niveles activos que ya cumplan y no tengan (con su carta, si la tienen). ¿Seguimos?`}
          confirmLabel="Volver a evaluar"
          onConfirm={reevaluate}
          onCancel={() => setConfirming(false)}
        />
      )}
    </li>
  );
}

// Un nivel en el formulario. key identifica la fila; id solo lo tienen los que ya existen.
type Draft = {
  key: string;
  id: string | null;
  value: string;
  starts_title_id: string;
  manual_name: string;
  description: string;
  reward_card_id: string;
  is_active: boolean;
  holders: number;
};

const draftOf = (level: AdminLevel): Draft => ({
  key: level.id,
  id: level.id,
  value: level.value === null ? "" : String(level.value),
  starts_title_id: level.starts_title_id ?? "",
  manual_name: level.manual_name ?? "",
  description: level.description ?? "",
  reward_card_id: level.reward_card_id ?? "",
  is_active: level.is_active,
  holders: level.holders,
});

function FamilyForm({ family, titles, cards, onClose }: { family: AdminFamily | null; titles: AdminTitle[]; cards: CardOption[]; onClose: () => void }) {
  const nextKey = useRef(0);
  const emptyDraft = (): Draft => {
    nextKey.current += 1;
    return { key: `nuevo-${nextKey.current}`, id: null, value: "", starts_title_id: "", manual_name: "", description: "", reward_card_id: "", is_active: true, holders: 0 };
  };

  const [pending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [name, setName] = useState(family?.name ?? "");
  const [ruleType, setRuleType] = useState(family ? (family.rule_type ?? "") : "card_count");
  const [ruleValues, setRuleValues] = useState<Record<string, string | string[] | undefined>>(() =>
    family?.rule_type ? fieldValuesFromRule({ type: family.rule_type, ...family.rule_params }) : {},
  );
  const [levels, setLevels] = useState<Draft[]>(() => (family ? family.levels.map(draftOf) : [emptyDraft()]));
  const [iconPreview, setIconPreview] = useState<string | null>(family?.icon_url ?? null);
  const [removeIcon, setRemoveIcon] = useState(false);
  const def = ruleDef(ruleType);
  const levelField = def?.levelField ? def.fields.find((f) => f.key === def.levelField) : undefined;
  const icon = removeIcon ? null : iconPreview;

  // Al abrirse, la vista se mueve hasta el formulario (instantáneo, sin animación).
  const formRef = useRef<HTMLFormElement>(null);
  useEffect(() => {
    formRef.current?.scrollIntoView({ block: "start" });
  }, []);
  // Cuando se crean niveles, la página vuelve a leer la base: aquí reciben su id y no se vuelven a crear al guardar otra
  // vez. Solo cuando cambia la lista de niveles, para no descartar lo que se esté escribiendo.
  const levelIds = family?.levels.map((l) => l.id).join() ?? "";
  useEffect(() => {
    if (family) setLevels(family.levels.map(draftOf));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [levelIds]);

  const named = useMemo(
    () =>
      previewNames(
        name,
        Boolean(levelField),
        levels.map((l) => ({
          key: l.key,
          value: /^\d+$/.test(l.value) ? Number(l.value) : null,
          starts_title_id: l.starts_title_id || null,
          manual_name: l.manual_name,
        })),
        titles,
      ),
    [name, levelField, levels, titles],
  );
  const nameOf = new Map(named.map((n) => [n.key, n.name]));
  const startingTitles = titles.filter((t) => !t.is_base);

  const change = (key: string, patch: Partial<Draft>) => setLevels((prev) => prev.map((l) => (l.key === key ? { ...l, ...patch } : l)));

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setSaved(false);
    const formData = new FormData(event.currentTarget);
    const file = event.currentTarget.elements.namedItem("icon") as HTMLInputElement | null;
    if (family) formData.set("id", family.id);
    formData.set("rule_type", ruleType);
    if (def) {
      for (const field of fixedFields(def)) {
        const v = ruleValues[field.key];
        formData.set(`rule_${field.key}`, field.kind === "cards" ? JSON.stringify(Array.isArray(v) ? v : []) : typeof v === "string" ? v : "");
      }
    }
    formData.set(
      "levels",
      JSON.stringify(
        levels.map(({ id, value, starts_title_id, manual_name, description, reward_card_id, is_active }) => ({
          id,
          value: levelField ? value : "",
          starts_title_id,
          manual_name,
          description,
          reward_card_id,
          is_active,
        })),
      ),
    );
    startTransition(async () => {
      const result = await saveFamily(formData);
      if (result.ok) {
        setSaved(true);
        // Ya se subió: guardar otra vez no vuelve a subirlo.
        if (file) file.value = "";
        if (!family) onClose();
      } else {
        setError(result.error);
      }
    });
  };

  return (
    <form ref={formRef} onSubmit={handleSubmit} className="flex max-w-3xl scroll-mt-4 flex-col gap-4 rounded border border-marca-noche/20 bg-white p-4">
      <h2 className="text-lg">{family ? `Editar «${family.name}»` : "Nueva familia"}</h2>

      <FormField label="Nombre de la familia">
        <input name="name" type="text" required maxLength={60} value={name} onChange={(e) => setName(e.target.value)} className={fieldInputClass} />
      </FormField>

      <div className="flex flex-col gap-2">
        <span className="text-sm font-semibold text-marca-noche">Ícono base</span>
        <div className="flex flex-col gap-1">
          <input
            type="file"
            name="icon"
            aria-label="Archivo del ícono base"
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
            Un solo archivo para toda la familia. PNG, JPG o WebP de hasta 3 MB. Recomendado: {MEDAL_ICON_RECOMMENDED}.
          </span>
        </div>
        {family?.icon_url && <CheckboxField label="Quitar el ícono" name="remove_icon" checked={removeIcon} onChange={setRemoveIcon} />}
        <TitlePreview icon={icon} titles={titles} />
      </div>

      <FormField label="Tipo de regla">
        <select
          value={ruleType}
          onChange={(e) => {
            setRuleType(e.target.value);
            setRuleValues({});
          }}
          className={fieldInputClass}
        >
          <option value="">Manual (la das tú desde Usuarios)</option>
          {RULE_DEFS.map((d) => (
            <option key={d.type} value={d.type}>
              {d.label}
            </option>
          ))}
        </select>
      </FormField>
      {def &&
        fixedFields(def).map((field) => (
          <RuleFieldInput
            key={`${def.type}-${field.key}`}
            field={field}
            value={ruleValues[field.key]}
            cards={cards}
            onChange={(v) => setRuleValues((prev) => ({ ...prev, [field.key]: v }))}
          />
        ))}
      {def?.evaluation === "on_demand" && (
        <p className="text-xs text-marca-noche/70">Esta regla no se revisa sola: solo cuando tocas «Volver a evaluar ahora» en el listado.</p>
      )}

      <fieldset className="flex flex-col gap-3">
        <legend className="mb-2 text-sm font-bold uppercase text-marca-noche/60">{levelField ? "Niveles" : "La medalla"}</legend>
        {!levelField && levels.length > 1 && (
          <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
            Con ese tipo de regla la familia tiene un solo nivel, y esta ya tiene {levels.length}. Vuelve a la regla anterior.
          </p>
        )}
        {levels.map((level, index) => (
          <div key={level.key} className="flex flex-col gap-3 rounded border border-marca-noche/15 bg-marca-noche/5 p-3">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <p className="text-base font-black uppercase text-marca-noche">{nameOf.get(level.key) || "Sin nombre todavía"}</p>
              <p className="text-xs text-marca-noche/60">
                {level.id ? `${level.holders} ${level.holders === 1 ? "jugador la tiene" : "jugadores la tienen"}` : "Nivel nuevo"}
              </p>
            </div>
            <div className="grid gap-3 sm:grid-cols-2">
              {levelField && (
                <FormField label={levelField.label}>
                  <input type="number" inputMode="numeric" min={1} max={999999} step={1} required value={level.value} onChange={(e) => change(level.key, { value: e.target.value })} className={fieldInputClass} />
                </FormField>
              )}
              <FormField label="Empieza título">
                <select value={level.starts_title_id} onChange={(e) => change(level.key, { starts_title_id: e.target.value })} className={fieldInputClass}>
                  <option value="">No: sigue el título anterior</option>
                  {startingTitles.map((t) => (
                    <option key={t.id} value={t.id} disabled={levels.some((l) => l.key !== level.key && l.starts_title_id === t.id)}>
                      {t.name}
                    </option>
                  ))}
                </select>
              </FormField>
              <FormField label="Nombre manual (opcional)" hint="Reemplaza solo el texto.">
                <input type="text" maxLength={60} value={level.manual_name} onChange={(e) => change(level.key, { manual_name: e.target.value })} className={fieldInputClass} />
              </FormField>
              <FormField label="Descripción (opcional)">
                <input type="text" maxLength={300} value={level.description} onChange={(e) => change(level.key, { description: e.target.value })} className={fieldInputClass} />
              </FormField>
            </div>
            <div className="flex flex-col gap-1">
              <span className="text-sm font-semibold text-marca-noche">Carta de recompensa (opcional)</span>
              <CardPickerField cards={cards} value={level.reward_card_id} onChange={(v) => change(level.key, { reward_card_id: v })} placeholder="Buscar la carta de recompensa…" />
            </div>
            <div className="flex flex-wrap items-center justify-between gap-2">
              <CheckboxField label="Nivel activo" name={`activo-${index}`} checked={level.is_active} onChange={(v) => change(level.key, { is_active: v })} />
              {!level.id && levels.length > 1 && (
                <button type="button" onClick={() => setLevels((prev) => prev.filter((l) => l.key !== level.key))} className="text-sm font-semibold text-marca-rojo underline underline-offset-4">
                  Quitar este nivel nuevo
                </button>
              )}
            </div>
          </div>
        ))}
        {levelField && (
          <button type="button" onClick={() => setLevels((prev) => [...prev, emptyDraft()])} className="self-start rounded border border-marca-violeta px-3 py-1.5 text-sm font-semibold text-marca-violeta">
            Agregar nivel
          </button>
        )}
        <p className="text-xs text-marca-noche/60">
          Los niveles guardados no se borran: se desactivan, y conservan su número. Insertar uno corre los números de los siguientes.
          La carta de recompensa queda marcada como carta de medalla (no sale en sobres ni de premio por defecto).
        </p>
      </fieldset>

      {levels.length > 1 && (
        <div className="rounded border border-marca-noche/15 p-3">
          <p className="text-sm font-bold text-marca-noche">Así quedan los nombres, en orden</p>
          <ol className="mt-1 list-decimal pl-5 text-sm text-marca-noche">
            {named.map((n) => (
              <li key={n.key}>{n.name || "Sin nombre todavía"}</li>
            ))}
          </ol>
        </div>
      )}

      <div className="grid gap-3 sm:grid-cols-2">
        <FormField label="Orden" hint="De menor a mayor en el listado.">
          <input name="sort_order" type="number" min={0} max={10000} step={1} defaultValue={family?.sort_order ?? 0} className={`${fieldInputClass} max-w-32`} />
        </FormField>
        <CheckboxField label="Familia activa" name="is_active" defaultChecked={family?.is_active ?? true} hint="Apagada, no se otorga ningún nivel." />
      </div>

      <ErrorMessage message={error} />
      {saved && <p className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">Familia guardada.</p>}
      <div className="flex gap-2">
        <SubmitButton pending={pending}>{family ? "Guardar cambios" : "Crear familia"}</SubmitButton>
        <button type="button" onClick={onClose} className="rounded border border-marca-noche/30 px-4 py-2 text-sm font-semibold text-marca-noche hover:bg-marca-noche/5">
          {saved ? "Cerrar" : "Cancelar"}
        </button>
      </div>
    </form>
  );
}

function RuleFieldInput({ field, value, cards, onChange }: { field: RuleField; value: string | string[] | undefined; cards: CardOption[]; onChange: (value: string | string[]) => void }) {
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
        value={typeof value === "string" ? value : ""}
        onChange={(e) => onChange(e.target.value)}
        className={`${fieldInputClass} max-w-48`}
      />
    </FormField>
  );
}
