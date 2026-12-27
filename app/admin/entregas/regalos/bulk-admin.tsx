"use client";

import { useState, useTransition } from "react";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { EMPTY_SCHEDULE, cadenceData, describeCadence, firstData, scheduleData, unclaimedText, type Cadence } from "@/lib/packs/auto-admin";
import { applySchedules, removeSchedules, reviewEmails, updateSchedules, type BulkForm, type EmailReview, type SchedulePatch } from "@/app/admin/entregas/automaticos/actions";
import type { PackTypeOption } from "@/app/admin/entregas/automaticos/data";
import { CadenceSelect, FirstPackFields, NotFoundList, ScheduleFields, dangerButton, primaryButton, secondaryButton } from "@/app/admin/entregas/automaticos/fields";
import { HELP } from "@/app/admin/entregas/automaticos/help";

const EMPTY_BULK: BulkForm = { ...EMPTY_SCHEDULE, first: "schedule", firstDays: "" };

const players = (n: number) => (n === 1 ? "1 jugador" : `${n} jugadores`);
const schedulesText = (n: number) => (n === 1 ? "1 programación" : `${n} programaciones`);

type Confirm = { message: string; label: string; destructive?: boolean; run: () => void };

export function BulkAdmin({ packTypes }: { packTypes: PackTypeOption[] }) {
  const [text, setText] = useState("");
  const [review, setReview] = useState<(EmailReview & { text: string }) | null>(null);
  const [form, setForm] = useState<BulkForm>(EMPTY_BULK);
  const [existing, setExisting] = useState<"update" | "skip">("skip");
  const [scope, setScope] = useState("");
  const [cadence, setCadence] = useState<Cadence>("monthly");
  const [value, setValue] = useState("");
  const [confirm, setConfirm] = useState<Confirm | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const stale = review !== null && review.text !== text;

  // Quienes ya tienen una programación del tipo de sobre elegido abajo.
  const withType = review?.found.filter((f) => review.schedules.some((s) => s.userId === f.userId && s.packTypeId === form.packTypeId)) ?? [];
  const target = review ? review.found.length - (existing === "skip" ? withType.length : 0) : 0;
  // Sobre qué programaciones actúan las otras acciones.
  const scoped = review?.schedules.filter((s) => !scope || s.packTypeId === scope) ?? [];
  const scopedPlayers = new Set(scoped.map((s) => s.userId)).size;

  const clear = () => {
    setError(null);
    setNotice(null);
  };

  const load = async (source: string) => {
    const result = await reviewEmails(source);
    if (!result.ok) return setError(result.error);
    setReview({ ...result, text: source });
  };

  const check = () => {
    clear();
    setReview(null);
    startTransition(() => load(text));
  };

  const askApply = () => {
    if (!review || stale) return;
    clear();
    const schedule = scheduleData(form);
    if (!schedule.ok) return setError(schedule.error);
    const first = firstData(form);
    if (!first.ok) return setError(first.error);
    startTransition(async () => {
      const dry = await applySchedules(review.text, form, existing, true);
      if (!dry.ok) return setError(dry.error);
      const total = dry.created + dry.updated;
      if (total === 0) return setError("No hay a quién aplicar: todos ya tienen ese sobre y elegiste «Omitir».");
      const immediate = dry.immediate > 0 ? ` ${players(dry.immediate)} ${dry.immediate === 1 ? "recibe" : "reciben"} sobres en este momento.` : "";
      setConfirm({
        message: `¿Aplicar a ${players(total)}? Programaciones nuevas: ${dry.created}. Jugadores actualizados: ${dry.updated}. Omitidos: ${dry.skipped}.${immediate}`,
        label: `Aplicar a ${players(total)}`,
        run: () =>
          startTransition(async () => {
            const result = await applySchedules(review.text, form, existing, false);
            if (!result.ok) return setError(result.error);
            setNotice(`Listo. Programaciones nuevas: ${result.created}. Jugadores actualizados: ${result.updated}. Omitidos: ${result.skipped}.`);
            await load(review.text);
          }),
      });
    });
  };

  const patchAll = (patch: SchedulePatch, what: string) => {
    if (!review || stale) return;
    clear();
    const ids = scoped.map((s) => s.id);
    setConfirm({
      message: `¿${what}${patch.is_active === undefined ? " en" : ""} ${schedulesText(ids.length)} de ${players(scopedPlayers)}?`,
      label: "Aplicar",
      run: () =>
        startTransition(async () => {
          const result = await updateSchedules(ids, patch);
          if (!result.ok) return setError(result.error);
          setNotice(`Listo. Programaciones cambiadas: ${result.updated}.`);
          await load(review.text);
        }),
    });
  };

  const changeDays = () => {
    const c = cadenceData({ cadence, day: value, every: value });
    if (!c.ok) return setError(c.error);
    patchAll(c.data, `Cambiar la cadencia a «${describeCadence(c.data.cadence, c.data.day_of_month, c.data.every_days)}»`);
  };

  const askRemove = () => {
    if (!review || stale) return;
    clear();
    const ids = scoped.map((s) => s.id);
    startTransition(async () => {
      const dry = await removeSchedules(ids, true);
      if (!dry.ok) return setError(dry.error);
      setConfirm({
        message: `¿Quitar ${schedulesText(dry.removed)} de ${players(scopedPlayers)}? ${unclaimedText(dry.unclaimed)} No vuelven a crearse solas; las puedes devolver después, sin esos sobres.`,
        label: "Quitar",
        destructive: true,
        run: () =>
          startTransition(async () => {
            const result = await removeSchedules(ids, false);
            if (!result.ok) return setError(result.error);
            setNotice(`Listo. Programaciones quitadas: ${result.removed}.`);
            await load(review.text);
          }),
      });
    });
  };

  return (
    <div className="flex flex-col gap-4">
      <FormField label="Correos" hint={HELP.bulkEmails}>
        <textarea value={text} onChange={(e) => setText(e.target.value)} rows={8} className={fieldInputClass} />
      </FormField>
      <button type="button" onClick={check} disabled={pending} className={`${primaryButton} self-start`}>
        {pending && !review ? "Revisando…" : "Revisar"}
      </button>
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm">
          {notice}
        </p>
      )}
      {stale && (
        <p className="rounded bg-marca-amarillo/30 px-3 py-2 text-sm font-semibold">
          Cambiaste los correos después de revisar. Vuelve a pulsar «Revisar».
        </p>
      )}

      {review && (
        <>
          <section aria-live="polite" className="grid gap-4 rounded-lg border border-marca-noche/15 bg-white p-4 sm:grid-cols-3">
            <div className="flex flex-col gap-2">
              <h3 className="text-sm font-bold">Jugadores encontrados ({review.found.length})</h3>
              <ul className="max-h-48 overflow-auto text-sm">
                {review.found.map((f) => (
                  <li key={f.userId} className="break-all">
                    {f.name ?? "Sin nombre"} <span className="text-marca-noche/60">{f.email}</span>
                  </li>
                ))}
              </ul>
              {(review.duplicates > 0 || review.ignored > 0) && (
                <p className="text-xs text-marca-noche/60">
                  Repetidos quitados: {review.duplicates}.{review.ignored > 0 && ` Textos que no eran correos: ${review.ignored}.`}
                </p>
              )}
            </div>
            <NotFoundList emails={review.notFound} />
            <div className="flex flex-col gap-2">
              <h3 className="text-sm font-bold">Ya tienen ese tipo de sobre ({form.packTypeId ? withType.length : "elige el tipo"})</h3>
              <ul className="max-h-48 overflow-auto text-sm">
                {withType.map((f) => (
                  <li key={f.userId} className="break-all">
                    {f.name ?? "Sin nombre"} <span className="text-marca-noche/60">{f.email}</span>
                  </li>
                ))}
              </ul>
            </div>
          </section>

          <section className="flex flex-col gap-4 rounded-lg border border-marca-violeta/40 bg-white p-4">
            <h2 className="text-lg">Qué aplicar</h2>
            <ScheduleFields value={form} onChange={(patch) => setForm((f) => ({ ...f, ...patch }))} packTypes={packTypes} />
            <FirstPackFields value={form} onChange={(patch) => setForm((f) => ({ ...f, ...patch }))} options={["schedule", "now", "days"]} />
            <FormField label="Quien ya tiene ese tipo de sobre" hint={HELP.existing}>
              <select value={existing} onChange={(e) => setExisting(e.target.value as "update" | "skip")} className={fieldInputClass}>
                <option value="skip">Omitir</option>
                <option value="update">Actualizar</option>
              </select>
            </FormField>
            <button type="button" onClick={askApply} disabled={pending || stale || target === 0} className={`${primaryButton} self-start`}>
              Aplicar a {players(target)}
            </button>
          </section>

          <section className="flex flex-col gap-3 rounded-lg border border-marca-noche/15 bg-white p-4">
            <h2 className="text-lg">Otras acciones sobre estos correos</h2>
            <FormField label="Qué programaciones" hint={HELP.scope}>
              <select value={scope} onChange={(e) => setScope(e.target.value)} className={fieldInputClass}>
                <option value="">Todas</option>
                {packTypes
                  .filter((p) => review.schedules.some((s) => s.packTypeId === p.id))
                  .map((p) => (
                    <option key={p.id} value={p.id}>
                      Solo las de «{p.name}»
                    </option>
                  ))}
              </select>
            </FormField>
            <p className="text-sm text-marca-noche/70">
              Actúan sobre {schedulesText(scoped.length)} de {players(scopedPlayers)}.
            </p>
            <div className="flex flex-wrap items-end gap-2">
              <CadenceSelect value={cadence} onChange={setCadence} className={`${fieldInputClass} sm:w-64`} />
              <label className="flex flex-col gap-1 text-xs text-marca-noche/60">
                {cadence === "monthly" ? HELP.day : HELP.every}
                <input type="number" min={1} value={value} onChange={(e) => setValue(e.target.value)} className={`${fieldInputClass} sm:w-40`} />
              </label>
              <button type="button" onClick={changeDays} disabled={pending || stale || scoped.length === 0} className={secondaryButton}>
                Cambiar días
              </button>
            </div>
            <div className="flex flex-wrap gap-2">
              <button type="button" onClick={() => patchAll({ is_active: false }, "Pausar")} disabled={pending || stale || scoped.length === 0} className={secondaryButton}>
                Pausar
              </button>
              <button type="button" onClick={() => patchAll({ is_active: true }, "Reactivar")} disabled={pending || stale || scoped.length === 0} className={secondaryButton}>
                Reactivar
              </button>
              <button type="button" onClick={askRemove} disabled={pending || stale || scoped.length === 0} className={dangerButton}>
                Quitar
              </button>
            </div>
          </section>
        </>
      )}

      {confirm && (
        <ConfirmDialog
          message={confirm.message}
          confirmLabel={confirm.label}
          destructive={confirm.destructive}
          onConfirm={() => {
            const { run } = confirm;
            setConfirm(null);
            run();
          }}
          onCancel={() => setConfirm(null)}
        />
      )}
    </div>
  );
}
