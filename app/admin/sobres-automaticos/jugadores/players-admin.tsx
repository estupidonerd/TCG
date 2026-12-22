"use client";

import { useEffect, useMemo, useState, useTransition, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import {
  CUSTOM_RULE,
  EMPTY_SCHEDULE,
  NO_FILTERS,
  cadenceData,
  describeCadence,
  filterSchedules,
  firstData,
  maxData,
  quantityData,
  scheduleData,
  shortDay,
  stoppedReason,
  unclaimedText,
  type Cadence,
  type ScheduleFilters,
  type ScheduleForm,
  type ScheduleRow,
} from "@/lib/packs/auto-admin";
import {
  createSchedule,
  removeSchedules,
  searchPlayers,
  updateSchedules,
  type CustomForm,
  type PlayerOption,
  type SchedulePatch,
} from "../actions";
import type { PackTypeOption } from "../data";
import { CadenceSelect, FirstPackFields, ScheduleFields, dangerButton, primaryButton, secondaryButton } from "../fields";
import { HELP } from "../help";
import { RemovedList } from "../removed-list";

const removeText = (rows: number, unclaimed: number) =>
  `¿Quitar ${rows === 1 ? "esta programación" : `${rows} programaciones`}? ${unclaimedText(unclaimed)} No vuelven a crearse solas; las puedes devolver después, sin esos sobres.`;

type Confirm = { message: string; label: string; run: () => void };

export function PlayersAdmin({
  rows,
  rules,
  packTypes,
}: {
  rows: ScheduleRow[];
  rules: { id: string; name: string }[];
  packTypes: PackTypeOption[];
}) {
  const router = useRouter();
  const [filters, setFilters] = useState<ScheduleFilters>(NO_FILTERS);
  // «Quitadas» no es un filtro de la tabla: cambia a la lista de las personalizadas quitadas.
  const [showRemoved, setShowRemoved] = useState(false);
  const [selected, setSelected] = useState<ReadonlySet<string>>(new Set());
  const [creating, setCreating] = useState(false);
  const [editing, setEditing] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<Confirm | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const shown = useMemo(() => filterSchedules(rows, filters), [rows, filters]);
  // La selección solo guarda lo que sigue existiendo.
  const selectedIds = useMemo(() => rows.filter((r) => selected.has(r.id)).map((r) => r.id), [rows, selected]);
  const hidden = selectedIds.length - shown.filter((r) => selected.has(r.id)).length;
  const allShown = shown.length > 0 && shown.every((r) => selected.has(r.id));

  const toggle = (ids: string[], on: boolean) =>
    setSelected((current) => {
      const next = new Set(current);
      for (const id of ids) {
        if (on) next.add(id);
        else next.delete(id);
      }
      return next;
    });

  const update = (ids: string[], patch: SchedulePatch, after?: () => void) => {
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const result = await updateSchedules(ids, patch);
      if (!result.ok) return setError(result.error);
      setNotice(result.updated === 1 ? "Se cambió 1 programación." : `Se cambiaron ${result.updated} programaciones.`);
      after?.();
      router.refresh();
    });
  };

  const askRemove = (ids: string[]) => {
    setError(null);
    setNotice(null);
    startTransition(async () => {
      const review = await removeSchedules(ids, true);
      if (!review.ok) return setError(review.error);
      setConfirm({
        message: removeText(review.removed, review.unclaimed),
        label: "Quitar",
        run: () =>
          startTransition(async () => {
            const result = await removeSchedules(ids, false);
            if (!result.ok) return setError(result.error);
            setNotice(result.removed === 1 ? "Se quitó 1 programación." : `Se quitaron ${result.removed} programaciones.`);
            toggle(ids, false);
            router.refresh();
          }),
      });
    });
  };

  return (
    <div className="flex flex-col gap-4">
      {creating ? (
        <CustomSchedule
          packTypes={packTypes}
          onClose={(done) => {
            setCreating(false);
            if (done) setNotice("Programación creada.");
          }}
        />
      ) : (
        <button type="button" onClick={() => setCreating(true)} className={`${primaryButton} self-start`}>
          Crear programación para un jugador
        </button>
      )}

      <div className="grid gap-3 sm:grid-cols-4">
        <input
          type="search"
          value={filters.search}
          onChange={(e) => setFilters({ ...filters, search: e.target.value })}
          placeholder="Nombre, código o correo"
          aria-label="Buscar jugador"
          className={fieldInputClass}
        />
        <select value={filters.ruleId} onChange={(e) => setFilters({ ...filters, ruleId: e.target.value })} aria-label="Filtrar por regla" className={fieldInputClass}>
          <option value="">Todas las reglas</option>
          <option value={CUSTOM_RULE}>Personalizadas</option>
          {rules.map((r) => (
            <option key={r.id} value={r.id}>
              {r.name}
            </option>
          ))}
        </select>
        <select value={filters.packTypeId} onChange={(e) => setFilters({ ...filters, packTypeId: e.target.value })} aria-label="Filtrar por tipo de sobre" className={fieldInputClass}>
          <option value="">Todos los tipos de sobre</option>
          {packTypes
            .filter((p) => rows.some((r) => r.pack_type_id === p.id))
            .map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
        </select>
        <select
          value={showRemoved ? "removed" : filters.status}
          onChange={(e) => {
            setShowRemoved(e.target.value === "removed");
            setSelected(new Set());
            if (e.target.value !== "removed") setFilters({ ...filters, status: e.target.value as ScheduleFilters["status"] });
          }}
          aria-label="Filtrar por estado"
          className={fieldInputClass}
        >
          <option value="">Activas y pausadas</option>
          <option value="active">Solo activas</option>
          <option value="paused">Solo pausadas o con regla apagada</option>
          <option value="removed">Quitadas (personalizadas)</option>
        </select>
      </div>

      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm">
          {notice}
        </p>
      )}

      {showRemoved && (
        <>
          <p className="text-sm text-marca-noche/70">Las quitadas que vienen de una regla se devuelven al editar esa regla, en la pestaña Reglas.</p>
          <RemovedList ruleId={null} title="Personalizadas quitadas" />
        </>
      )}
      <p className={`text-sm text-marca-noche/70 ${showRemoved ? "hidden" : ""}`}>
        {shown.length} de {rows.length} programaciones.
      </p>
      <div className={`overflow-x-auto rounded border border-marca-noche/15 bg-white ${showRemoved ? "hidden" : ""}`}>
        <table className="w-full min-w-[56rem] text-left text-sm">
          <thead className="border-b border-marca-noche/15 text-xs uppercase text-marca-noche/60">
            <tr>
              <th className="p-2">
                <input
                  type="checkbox"
                  checked={allShown}
                  onChange={(e) => toggle(shown.map((r) => r.id), e.target.checked)}
                  aria-label="Seleccionar todas las que se ven"
                  className="h-4 w-4"
                />
              </th>
              <th className="p-2">Jugador</th>
              <th className="p-2">Regla</th>
              <th className="p-2">Tipo de sobre</th>
              <th className="p-2">Cadencia</th>
              <th className="p-2">Sobres por vez</th>
              <th className="p-2">Máximo</th>
              <th className="p-2">Disponibles ahora</th>
              <th className="p-2">Próximo sobre</th>
              <th className="p-2">Nota</th>
              <th className="p-2">
                <span className="sr-only">Acciones</span>
              </th>
            </tr>
          </thead>
          <tbody>
            {shown.map((row) => (
              <Row
                key={row.id}
                row={row}
                packTypes={packTypes}
                checked={selected.has(row.id)}
                onCheck={(on) => toggle([row.id], on)}
                editing={editing === row.id}
                pending={pending}
                onEdit={() => {
                  setError(null);
                  setEditing(row.id);
                }}
                onCancel={() => setEditing(null)}
                onSave={(patch) => update([row.id], patch, () => setEditing(null))}
                onInvalid={setError}
                onPause={() => update([row.id], { is_active: !row.is_active })}
                onRemove={() => askRemove([row.id])}
              />
            ))}
          </tbody>
        </table>
        {shown.length === 0 && <p className="p-4 text-sm text-marca-noche/70">No hay programaciones con esos filtros.</p>}
      </div>

      {selectedIds.length > 0 && (
        <BulkBar
          count={selectedIds.length}
          hidden={hidden}
          pending={pending}
          onClear={() => setSelected(new Set())}
          onPatch={(patch, what) =>
            setConfirm({
              // «¿Pausar 3 programaciones?», pero «¿Cambiar… en 3 programaciones?».
              message: `¿${what}${patch.is_active === undefined ? " en" : ""} ${selectedIds.length === 1 ? "1 programación" : `${selectedIds.length} programaciones`}?`,
              label: "Aplicar",
              run: () => update(selectedIds, patch),
            })
          }
          onRemove={() => askRemove(selectedIds)}
          onInvalid={setError}
        />
      )}

      {confirm && (
        <ConfirmDialog
          message={confirm.message}
          confirmLabel={confirm.label}
          destructive={confirm.label === "Quitar"}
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

function Row({
  row,
  packTypes,
  checked,
  onCheck,
  editing,
  pending,
  onEdit,
  onCancel,
  onSave,
  onInvalid,
  onPause,
  onRemove,
}: {
  row: ScheduleRow;
  packTypes: PackTypeOption[];
  checked: boolean;
  onCheck: (on: boolean) => void;
  editing: boolean;
  pending: boolean;
  onEdit: () => void;
  onCancel: () => void;
  onSave: (patch: SchedulePatch) => void;
  onInvalid: (message: string) => void;
  onPause: () => void;
  onRemove: () => void;
}) {
  const stopped = stoppedReason(row);

  if (editing) {
    return <EditRow row={row} packTypes={packTypes} pending={pending} onSave={onSave} onCancel={onCancel} onInvalid={onInvalid} />;
  }

  return (
    <tr className="border-b border-marca-noche/10 align-top">
      <td className="p-2">
        <input type="checkbox" checked={checked} onChange={(e) => onCheck(e.target.checked)} aria-label={`Seleccionar a ${row.name ?? row.email}`} className="h-4 w-4" />
      </td>
      <td className="p-2">
        <span className="font-semibold">{row.name ?? "Sin nombre"}</span>
        <span className="block text-xs text-marca-noche/60">
          {row.player_code} · {row.email}
        </span>
      </td>
      <td className="p-2">{row.rule_name ?? "Personalizada"}</td>
      <td className="p-2">{row.pack_type_name}</td>
      <td className="p-2">{describeCadence(row.cadence, row.day_of_month, row.every_days)}</td>
      <td className="p-2">{row.quantity}</td>
      <td className="p-2">{row.max_stored ?? "Sin límite"}</td>
      <td className="p-2 font-bold">{row.stored_count}</td>
      <td className="p-2">
        {stopped ? <span className="rounded bg-marca-amarillo/40 px-1.5 py-0.5 text-xs font-semibold">{stopped}</span> : shortDay(row.next_due_day)}
      </td>
      <td className="max-w-40 break-words p-2 text-xs">{row.note}</td>
      <td className="p-2">
        <div className="flex flex-col gap-1">
          <button type="button" onClick={onEdit} disabled={pending} className={secondaryButton}>
            Editar
          </button>
          <button type="button" onClick={onPause} disabled={pending} className={secondaryButton}>
            {row.is_active ? "Pausar" : "Activar"}
          </button>
          <button type="button" onClick={onRemove} disabled={pending} className={dangerButton}>
            Quitar
          </button>
        </div>
      </td>
    </tr>
  );
}

// La fila abierta a todo lo ancho, con cada campo rotulado. Solo se envía lo que cambió.
function EditRow({
  row,
  packTypes,
  pending,
  onSave,
  onCancel,
  onInvalid,
}: {
  row: ScheduleRow;
  packTypes: PackTypeOption[];
  pending: boolean;
  onSave: (patch: SchedulePatch) => void;
  onCancel: () => void;
  onInvalid: (message: string) => void;
}) {
  const [form, setForm] = useState<ScheduleForm>(() => ({
    packTypeId: row.pack_type_id,
    cadence: row.cadence,
    day: String(row.day_of_month ?? 1),
    every: String(row.every_days ?? 7),
    quantity: String(row.quantity),
    unlimited: row.max_stored === null,
    max: row.max_stored === null ? "" : String(row.max_stored),
  }));
  const [note, setNote] = useState(row.note ?? "");

  const submit = (event: FormEvent) => {
    event.preventDefault();
    const parsed = scheduleData(form);
    if (!parsed.ok) return onInvalid(parsed.error);
    const d = parsed.data;
    const patch: SchedulePatch = {};
    if (d.pack_type_id !== row.pack_type_id) patch.pack_type_id = d.pack_type_id;
    if (d.cadence !== row.cadence || d.day_of_month !== row.day_of_month || d.every_days !== row.every_days) {
      Object.assign(patch, { cadence: d.cadence, day_of_month: d.day_of_month, every_days: d.every_days });
    }
    if (d.quantity !== row.quantity) patch.quantity = d.quantity;
    if (d.max_stored !== row.max_stored) patch.max_stored = d.max_stored;
    if (note.trim() !== (row.note ?? "")) patch.note = note;
    if (Object.keys(patch).length === 0) return onCancel();
    onSave(patch);
  };

  return (
    <tr className="border-b border-marca-noche/10 bg-marca-violeta/5">
      <td colSpan={11} className="p-4">
        <form onSubmit={submit} noValidate className="flex max-w-4xl flex-col gap-4">
          <p className="text-sm">
            Editando a <b>{row.name ?? "Sin nombre"}</b>{" "}
            <span className="text-marca-noche/60">
              {row.email} · {row.rule_name ?? "Personalizada"} · Disponibles ahora: {row.stored_count}
            </span>
          </p>
          <ScheduleFields value={form} onChange={(patch) => setForm((f) => ({ ...f, ...patch }))} packTypes={packTypes} keep={row.pack_type_id} />
          <FormField label="Nota" hint={HELP.note}>
            <textarea value={note} onChange={(e) => setNote(e.target.value)} maxLength={300} rows={2} className={fieldInputClass} />
          </FormField>
          <div className="flex gap-3">
            <SubmitButton pending={pending}>Guardar cambios</SubmitButton>
            <button type="button" onClick={onCancel} disabled={pending} className={secondaryButton}>
              Cancelar
            </button>
          </div>
        </form>
      </td>
    </tr>
  );
}

// El contador fijo de seleccionadas y las acciones masivas.
function BulkBar({
  count,
  hidden,
  pending,
  onClear,
  onPatch,
  onRemove,
  onInvalid,
}: {
  count: number;
  hidden: number;
  pending: boolean;
  onClear: () => void;
  onPatch: (patch: SchedulePatch, what: string) => void;
  onRemove: () => void;
  onInvalid: (message: string) => void;
}) {
  const [field, setField] = useState<"cadence" | "quantity" | "max" | null>(null);
  const [cadence, setCadence] = useState<Cadence>("monthly");
  const [value, setValue] = useState("");

  const open = (next: "cadence" | "quantity" | "max") => {
    setField(next);
    setValue("");
  };

  const apply = () => {
    if (field === "cadence") {
      const c = cadenceData({ cadence, day: value, every: value });
      if (!c.ok) return onInvalid(c.error);
      onPatch(c.data, `Cambiar la cadencia a «${describeCadence(c.data.cadence, c.data.day_of_month, c.data.every_days)}»`);
    } else if (field === "quantity") {
      if (value.trim() === "") return onInvalid("Escribe la cantidad de sobres por vez.");
      const q = quantityData(value);
      if (!q.ok) return onInvalid(q.error);
      onPatch({ quantity: q.data }, `Poner ${q.data} sobres por vez`);
    } else if (field === "max") {
      const m = maxData(value.trim() === "", value);
      if (!m.ok) return onInvalid(m.error);
      onPatch({ max_stored: m.data }, m.data === null ? "Quitar el máximo (sin límite)" : `Poner un máximo de ${m.data}`);
    }
    setField(null);
  };

  return (
    <div className="sticky bottom-0 z-10 flex flex-col gap-2 rounded-t-lg border border-marca-violeta bg-white p-3 shadow-lg">
      <div className="flex flex-wrap items-center gap-2">
        <p className="mr-2 text-sm font-bold">
          {count === 1 ? "1 seleccionada" : `${count} seleccionadas`}
          {hidden > 0 && <span className="font-normal text-marca-rojo"> ({hidden} {hidden === 1 ? "oculta" : "ocultas"} por el filtro)</span>}
        </p>
        <button type="button" onClick={() => open("cadence")} disabled={pending} className={secondaryButton}>
          Cambiar días
        </button>
        <button type="button" onClick={() => open("quantity")} disabled={pending} className={secondaryButton}>
          Cambiar cantidad
        </button>
        <button type="button" onClick={() => open("max")} disabled={pending} className={secondaryButton}>
          Cambiar máximo
        </button>
        <button type="button" onClick={() => onPatch({ is_active: false }, "Pausar")} disabled={pending} className={secondaryButton}>
          Pausar
        </button>
        <button type="button" onClick={() => onPatch({ is_active: true }, "Reactivar")} disabled={pending} className={secondaryButton}>
          Reactivar
        </button>
        <button type="button" onClick={onRemove} disabled={pending} className={dangerButton}>
          Quitar
        </button>
        <button type="button" onClick={onClear} className="ml-auto text-sm font-semibold text-marca-noche/60 underline">
          Deseleccionar
        </button>
      </div>
      {field && (
        <div className="flex flex-wrap items-end gap-2">
          {field === "cadence" && <CadenceSelect value={cadence} onChange={setCadence} className={`${fieldInputClass} sm:w-64`} />}
          <label className="flex flex-col gap-1 text-xs text-marca-noche/60">
            {field === "cadence" ? (cadence === "monthly" ? HELP.day : HELP.every) : field === "quantity" ? "Sobres por vez, de 1 a 1000." : "Máximo de sobres sin abrir. Si lo dejas vacío, queda sin límite."}
            <input type="number" min={1} value={value} onChange={(e) => setValue(e.target.value)} className={`${fieldInputClass} sm:w-40`} />
          </label>
          <button type="button" onClick={apply} disabled={pending} className={primaryButton}>
            Aplicar
          </button>
          <button type="button" onClick={() => setField(null)} className={secondaryButton}>
            Cancelar
          </button>
        </div>
      )}
    </div>
  );
}

const EMPTY_CUSTOM: CustomForm = { ...EMPTY_SCHEDULE, first: "now", firstDays: "", note: "" };

function CustomSchedule({ packTypes, onClose }: { packTypes: PackTypeOption[]; onClose: (done: boolean) => void }) {
  const router = useRouter();
  // El identificador se genera aquí: guardar dos veces no duplica.
  const [rowId] = useState(() => crypto.randomUUID());
  const [form, setForm] = useState<CustomForm>(EMPTY_CUSTOM);
  const [term, setTerm] = useState("");
  const [options, setOptions] = useState<PlayerOption[]>([]);
  const [player, setPlayer] = useState<PlayerOption | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const set = (patch: Partial<CustomForm>) => setForm((f) => ({ ...f, ...patch }));

  // Busca mientras se escribe, con una pausa corta.
  useEffect(() => {
    if (player || term.trim().length < 2) {
      setOptions([]);
      return;
    }
    let cancelled = false;
    const id = window.setTimeout(async () => {
      const result = await searchPlayers(term);
      if (cancelled) return;
      if (result.ok) setOptions(result.players);
      else setError(result.error);
    }, 300);
    return () => {
      cancelled = true;
      window.clearTimeout(id);
    };
  }, [term, player]);

  const submit = (event: FormEvent) => {
    event.preventDefault();
    setError(null);
    if (!player) return setError("Elige un jugador de la lista.");
    const schedule = scheduleData(form);
    if (!schedule.ok) return setError(schedule.error);
    const first = firstData(form);
    if (!first.ok) return setError(first.error);
    startTransition(async () => {
      const result = await createSchedule(rowId, player.id, form);
      if (!result.ok) return setError(result.error);
      router.refresh();
      onClose(true);
    });
  };

  return (
    <form onSubmit={submit} noValidate className="flex flex-col gap-4 rounded-lg border border-marca-violeta/40 bg-white p-4">
      <h2 className="text-lg">Programación para un jugador</h2>
      {player ? (
        <p className="flex flex-wrap items-center gap-3 text-sm">
          <span className="font-semibold">{player.name ?? "Sin nombre"}</span>
          <span className="text-marca-noche/60">
            {player.code} · {player.email}
          </span>
          <button type="button" onClick={() => setPlayer(null)} className={secondaryButton}>
            Cambiar jugador
          </button>
        </p>
      ) : (
        <div className="flex flex-col gap-2">
          <FormField label="Jugador" hint={HELP.player}>
            <input type="search" value={term} onChange={(e) => setTerm(e.target.value)} className={fieldInputClass} />
          </FormField>
          {options.length > 0 && (
            <ul className="flex flex-col divide-y divide-marca-noche/10 rounded border border-marca-noche/15">
              {options.map((o) => (
                <li key={o.id}>
                  <button type="button" onClick={() => setPlayer(o)} className="w-full px-3 py-2 text-left text-sm hover:bg-marca-violeta/10">
                    <span className="font-semibold">{o.name ?? "Sin nombre"}</span>{" "}
                    <span className="text-marca-noche/60">
                      {o.code} · {o.email}
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
      <ScheduleFields value={form} onChange={set} packTypes={packTypes} />
      <FirstPackFields value={form} onChange={set} options={["now", "days"]} />
      <FormField label="Nota (opcional)" hint={HELP.note}>
        <textarea value={form.note} onChange={(e) => set({ note: e.target.value })} maxLength={300} rows={2} className={fieldInputClass} />
      </FormField>
      <ErrorMessage message={error} />
      <div className="flex gap-3">
        <SubmitButton pending={pending}>Crear programación</SubmitButton>
        <button type="button" onClick={() => onClose(false)} disabled={pending} className={secondaryButton}>
          Cancelar
        </button>
      </div>
    </form>
  );
}
