"use client";

import { useState, useTransition, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { CheckboxField, FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import {
  AUDIENCE_LABELS,
  EMPTY_RULE,
  deleteRuleText,
  describeAudience,
  describeCadence,
  ruleData,
  ruleWarning,
  shortDay,
  type Audience,
  type Cadence,
  type RuleForm,
} from "@/lib/packs/auto-admin";
import { PATRON_TIERS, TIER_LABELS, type PatronTier } from "@/lib/patreon/shared";
import { deleteRule, saveRule, setExtra } from "../actions";
import type { PackTypeOption } from "../data";
import { ScheduleFields, dangerButton, primaryButton, secondaryButton } from "../fields";
import { HELP } from "../help";
import { RemovedList } from "../removed-list";

export type RuleRow = {
  id: string;
  name: string;
  pack_type_id: string;
  audience: Audience;
  patron_tier: PatronTier | null;
  cadence: Cadence;
  day_of_month: number | null;
  every_days: number | null;
  quantity: number;
  max_stored: number | null;
  first_immediately: boolean;
  apply_to_existing: boolean;
  starts_on: string | null;
  is_active: boolean;
  sort_order: number;
  pick_one_of_three: boolean;
  players: number;
  // Solo en las reglas mensuales de un nivel: la próxima fecha de reparto y su extra.
  extra: { due_day: string; quantity: number } | null;
};

const formFromRule = (r: RuleRow): RuleForm => ({
  name: r.name,
  packTypeId: r.pack_type_id,
  audience: r.audience,
  patronTier: r.patron_tier ?? "",
  emailsText: "",
  cadence: r.cadence,
  day: String(r.day_of_month ?? 1),
  every: String(r.every_days ?? 7),
  quantity: String(r.quantity),
  unlimited: r.max_stored === null,
  max: r.max_stored === null ? "" : String(r.max_stored),
  firstImmediately: r.first_immediately,
  applyToExisting: r.apply_to_existing,
  pickOneOfThree: r.pick_one_of_three,
  startsOn: r.starts_on ?? "",
  isActive: r.is_active,
  sortOrder: String(r.sort_order),
});

export function RulesAdmin({ rules, packTypes }: { rules: RuleRow[]; packTypes: PackTypeOption[] }) {
  // "new" = una regla nueva; un id = editando esa; null = solo el listado.
  const [editing, setEditing] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);
  const close = (message?: string) => {
    setEditing(null);
    setSaved(message ?? null);
  };
  const open = (id: string) => {
    setSaved(null);
    setEditing(id);
  };
  const packName = (id: string) => packTypes.find((p) => p.id === id)?.name ?? "Tipo de sobre";

  return (
    <div className="flex flex-col gap-6">
      {saved && (
        <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm">
          {saved}
        </p>
      )}
      {editing === "new" ? (
        <RuleEditor rule={null} packTypes={packTypes} onClose={close} />
      ) : (
        <button type="button" onClick={() => open("new")} className={`${primaryButton} self-start`}>
          Crear una regla
        </button>
      )}

      <section aria-label="Reglas" className="flex flex-col gap-3">
        <h2 className="text-lg">Reglas ({rules.length})</h2>
        {rules.length === 0 && <p className="text-sm text-marca-noche/70">Todavía no hay reglas.</p>}
        <ul className="flex flex-col gap-3">
          {rules.map((rule) =>
            editing === rule.id ? (
              <li key={rule.id}>
                <RuleEditor rule={rule} packTypes={packTypes} onClose={close} />
              </li>
            ) : (
              <li
                key={rule.id}
                className={`flex flex-col gap-2 rounded border border-marca-noche/20 p-3 sm:flex-row sm:items-start ${
                  rule.is_active ? "bg-white" : "bg-marca-noche/5"
                }`}
              >
                <div className="flex min-w-0 flex-1 flex-col gap-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <p className="text-base font-bold text-marca-noche">{rule.name}</p>
                    {!rule.is_active && (
                      <span className="rounded bg-marca-rojo px-2 py-0.5 text-xs font-bold uppercase text-marca-claro">Apagada</span>
                    )}
                  </div>
                  <p className="text-sm text-marca-noche/70">
                    {describeAudience(rule.audience, rule.patron_tier)}. {rule.quantity} × {packName(rule.pack_type_id)}.{" "}
                    {describeCadence(rule.cadence, rule.day_of_month, rule.every_days)}.
                  </p>
                  <p className="text-xs text-marca-noche/60">
                    {rule.max_stored === null ? "Sin límite de acumulados." : `Máximo ${rule.max_stored} acumulados.`}
                    {rule.first_immediately && " Primer sobre de inmediato."}
                    {rule.apply_to_existing && " Incluye cuentas que ya existían."}
                    {rule.pick_one_of_three && " Elegir 1 de 3."}
                    {rule.starts_on && ` Rige desde el ${shortDay(rule.starts_on)}.`} Tiene {rule.players}{" "}
                    {rule.players === 1 ? "jugador" : "jugadores"}.
                  </p>
                  {rule.extra && <ExtraField ruleId={rule.id} extra={rule.extra} />}
                </div>
                <div className="flex gap-2 self-start">
                  <button type="button" onClick={() => open(rule.id)} className={secondaryButton}>
                    Editar
                  </button>
                  <DeleteRule rule={rule} onDeleted={() => setSaved(`Regla «${rule.name}» eliminada.`)} />
                </div>
              </li>
            ),
          )}
        </ul>
      </section>
    </div>
  );
}

function RuleEditor({
  rule,
  packTypes,
  onClose,
}: {
  rule: RuleRow | null;
  packTypes: PackTypeOption[];
  onClose: (message?: string) => void;
}) {
  const router = useRouter();
  // El identificador se genera aquí: si se guarda dos veces, es la misma regla.
  const [ruleId] = useState(() => rule?.id ?? crypto.randomUUID());
  const [form, setForm] = useState<RuleForm>(() => (rule ? formFromRule(rule) : EMPTY_RULE));
  const [error, setError] = useState<string | null>(null);
  const [warning, setWarning] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const set = (patch: Partial<RuleForm>) => setForm((f) => ({ ...f, ...patch }));

  const save = () => {
    setWarning(null);
    startTransition(async () => {
      const result = await saveRule(ruleId, form, false);
      if (!result.ok) return setError(result.error);
      router.refresh();
      const missing = result.notFound.length > 0 ? ` Sin cuenta: ${result.notFound.join(", ")}.` : "";
      onClose(`Regla guardada. Jugadores nuevos: ${result.newPlayers}. En total tiene ${result.totalPlayers}.${missing}`);
    });
  };

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    setError(null);
    const parsed = ruleData(form);
    if (!parsed.ok) return setError(parsed.error);
    startTransition(async () => {
      // Primero un simulacro, para avisar con el número exacto.
      const review = await saveRule(ruleId, form, true);
      if (!review.ok) return setError(review.error);
      const text = ruleWarning(review);
      if (text) setWarning(text);
      else save();
    });
  };

  // Una sola caja para la regla y sus quitados. La lista va fuera del <form>: buscar en ella no debe guardar la regla.
  return (
    <div className="flex flex-col gap-4 rounded-lg border border-marca-violeta/40 bg-white p-4">
      <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-4">
        <h2 className="text-lg">{rule ? `Editar «${rule.name}»` : "Regla nueva"}</h2>
        {rule && <p className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm">{HELP.editRule}</p>}
        <FormField label="Nombre" hint={HELP.name}>
          <input value={form.name} onChange={(e) => set({ name: e.target.value })} maxLength={80} className={fieldInputClass} />
        </FormField>
        <FormField label="Para quién" hint={HELP.audience}>
          <select value={form.audience} onChange={(e) => set({ audience: e.target.value as Audience })} className={fieldInputClass}>
            {(Object.keys(AUDIENCE_LABELS) as Audience[]).map((a) => (
              <option key={a} value={a}>
                {AUDIENCE_LABELS[a]}
              </option>
            ))}
          </select>
        </FormField>
        {form.audience === "list" && (
          <FormField label={rule ? "Agregar correos a la lista" : "Correos de la lista"} hint={HELP.emails}>
            <textarea value={form.emailsText} onChange={(e) => set({ emailsText: e.target.value })} rows={5} className={fieldInputClass} />
          </FormField>
        )}
        {form.audience === "patrons" && (
          <FormField label="Nivel de Patreon" hint={HELP.patronTier}>
            <select value={form.patronTier} onChange={(e) => set({ patronTier: e.target.value as PatronTier | "" })} className={fieldInputClass}>
              <option value="">Elige un nivel</option>
              {PATRON_TIERS.map((t) => (
                <option key={t} value={t}>
                  {TIER_LABELS[t]}
                </option>
              ))}
            </select>
          </FormField>
        )}
        <ScheduleFields
          value={form}
          onChange={set}
          packTypes={packTypes}
          keep={rule?.pack_type_id}
          minQuantity={form.audience === "patrons" ? 0 : 1}
        />
        {form.audience !== "list" && (
          <CheckboxField
            label="El primer sobre llega al registrarse"
            name="first_immediately"
            checked={form.firstImmediately}
            onChange={(firstImmediately) => set({ firstImmediately })}
            hint={HELP.firstImmediately}
          />
        )}
        {form.audience === "everyone" && (
          <CheckboxField
            label="Aplicar también a jugadores existentes"
            name="apply_to_existing"
            checked={form.applyToExisting}
            onChange={(applyToExisting) => set({ applyToExisting })}
            hint={HELP.applyToExisting}
          />
        )}
        <div className="grid gap-4 sm:grid-cols-2">
          <FormField label="Fecha de inicio" hint={HELP.startsOn}>
            <input type="date" value={form.startsOn} onChange={(e) => set({ startsOn: e.target.value })} className={fieldInputClass} />
          </FormField>
          <FormField label="Orden" hint={HELP.sortOrder}>
            <input type="number" min={0} value={form.sortOrder} onChange={(e) => set({ sortOrder: e.target.value })} className={fieldInputClass} />
          </FormField>
        </div>
        <CheckboxField
          label="Elegir 1 de 3"
          name="pick_one_of_three"
          checked={form.pickOneOfThree}
          onChange={(pickOneOfThree) => set({ pickOneOfThree })}
          hint={HELP.pickOneOfThree}
        />
        <CheckboxField label="Activa" name="is_active" checked={form.isActive} onChange={(isActive) => set({ isActive })} hint={HELP.isActive} />
        <ErrorMessage message={error} />
        <div className="flex gap-3">
          <SubmitButton pending={pending}>Guardar regla</SubmitButton>
          <button type="button" onClick={() => onClose()} disabled={pending} className={secondaryButton}>
            Cancelar
          </button>
        </div>
        {warning && <ConfirmDialog message={warning} confirmLabel="Guardar regla" onConfirm={save} onCancel={() => setWarning(null)} />}
      </form>
    {rule && <RemovedList embedded ruleId={rule.id} title="Quitados de esta regla" ruleOff={!rule.is_active} />}
    </div>
  );
}

// «Eliminar»: primero cuenta en la base lo que se va a perder y siempre pide confirmación.
function DeleteRule({ rule, onDeleted }: { rule: RuleRow; onDeleted: () => void }) {
  const router = useRouter();
  const [confirm, setConfirm] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const review = () => {
    setError(null);
    startTransition(async () => {
      const result = await deleteRule(rule.id, true);
      if (!result.ok) return setError(result.error);
      setConfirm(deleteRuleText(result));
    });
  };

  const remove = () => {
    setConfirm(null);
    startTransition(async () => {
      const result = await deleteRule(rule.id, false);
      if (!result.ok) return setError(result.error);
      onDeleted();
      router.refresh();
    });
  };

  return (
    <div className="flex flex-col gap-1">
      <button type="button" onClick={review} disabled={pending} className={dangerButton}>
        {pending ? "Un momento…" : "Eliminar"}
      </button>
      <ErrorMessage message={error} />
      {confirm && <ConfirmDialog message={confirm} confirmLabel="Eliminar" destructive onConfirm={remove} onCancel={() => setConfirm(null)} />}
    </div>
  );
}

// «Extra este mes»: sobres de más para UNA fecha de reparto. Al pasar la fecha, la siguiente vuelve a 0.
function ExtraField({ ruleId, extra }: { ruleId: string; extra: { due_day: string; quantity: number } }) {
  const router = useRouter();
  const [value, setValue] = useState(String(extra.quantity));
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const changed = value.trim() !== String(extra.quantity);

  const submit = (event: FormEvent) => {
    event.preventDefault();
    setError(null);
    startTransition(async () => {
      const result = await setExtra(ruleId, value);
      if (!result.ok) return setError(result.error);
      router.refresh();
    });
  };

  return (
    <form onSubmit={submit} noValidate className="flex flex-col gap-1">
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <label className="flex items-center gap-2 font-semibold">
          Extra para el {shortDay(extra.due_day)}
          <span className="block w-24">
            <input type="number" min={0} max={1000} value={value} onChange={(e) => setValue(e.target.value)} className={fieldInputClass} />
          </span>
        </label>
        <button type="submit" disabled={pending || !changed} className={secondaryButton}>
          {pending ? "Guardando…" : "Guardar extra"}
        </button>
      </div>
      <p className="text-xs text-marca-noche/60">{HELP.extra}</p>
      <ErrorMessage message={error} />
    </form>
  );
}
