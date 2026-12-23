// Reglas de las medallas automáticas (1.3). Un registro por tipo: el formulario de /admin/medallas se arma solo a partir
// de aquí (cada tipo declara sus campos) y la validación sale del mismo lugar. La base tiene su espejo en
// medal_rule_trigger, medal_rule_valid y medal_rule_met (migración 20261108000000_medals): sumar un tipo nuevo es una
// entrada aquí y una rama allá. La pieza 1.3.B suma forge_successes, streak_best y season_rank de esta misma forma.
//
// Las reglas viajan como jsonb en medals.auto_rule: {"type": "...", ...resto de campos}.

export type MedalRule = { type: string; [field: string]: unknown };

// Cuándo se revisa una regla: 'collection' = sola, cada vez que cambia la colección del jugador; 'on_demand' = solo con
// el botón «Volver a evaluar ahora» del admin (no depende de nada que pase en el juego).
export type RuleEvaluation = "collection" | "on_demand";

export type RuleField =
  | { key: string; label: string; kind: "integer"; required: boolean; min: number; max: number; help?: string }
  | { key: string; label: string; kind: "date"; required: boolean; help?: string }
  | { key: string; label: string; kind: "cards"; required: boolean; max: number; help?: string };

// Lo que escribe el formulario, campo por campo, antes de armar la regla.
export type RuleFieldValues = Record<string, string | string[] | undefined>;

export type RuleDef = {
  type: string;
  label: string;
  evaluation: RuleEvaluation;
  fields: RuleField[];
  // El campo que cambia de un nivel a otro de una familia. Sin él, la familia tiene un solo nivel. Su espejo en la base
  // es medal_rule_level_field.
  levelField?: string;
  // Validación entre campos (por ejemplo, que el inicio no sea después del fin). Devuelve el error o null.
  crossCheck?: (rule: MedalRule) => string | null;
  // Frase corta para el listado del admin («25 cartas distintas»).
  describe: (rule: MedalRule) => string;
};

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function isRealDate(value: string): boolean {
  if (!DATE_RE.test(value)) return false;
  const d = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === value;
}

function formatDate(value: unknown): string {
  if (typeof value !== "string" || !isRealDate(value)) return "";
  const [y, m, d] = value.split("-");
  return `${d}/${m}/${y}`;
}

export const RULE_DEFS: RuleDef[] = [
  {
    type: "card_count",
    label: "Cartas distintas conseguidas",
    evaluation: "collection",
    levelField: "threshold",
    fields: [
      {
        key: "threshold",
        label: "Cartas distintas necesarias",
        kind: "integer",
        required: true,
        min: 1,
        max: 100000,
        help: "Cuenta cartas distintas, no copias. Entran también las secretas, las variantes y las inactivas que el jugador tenga.",
      },
    ],
    describe: (rule) => `${rule.threshold} cartas distintas`,
  },
  {
    type: "time_window",
    label: "Evento por tiempo limitado",
    evaluation: "on_demand",
    fields: [
      { key: "start", label: "Inicio", kind: "date", required: false, help: "Vacío: sin límite por este lado." },
      { key: "end", label: "Fin", kind: "date", required: false, help: "Vacío: sin límite por este lado. El día final cuenta completo, hasta las 23:59:59 de Colombia." },
    ],
    crossCheck: (rule) =>
      typeof rule.start === "string" && typeof rule.end === "string" && rule.start > rule.end
        ? "El inicio no puede ser después del fin."
        : null,
    describe: (rule) => {
      const start = formatDate(rule.start);
      const end = formatDate(rule.end);
      if (start && end) return `Se registró entre el ${start} y el ${end}`;
      if (start) return `Se registró desde el ${start}`;
      if (end) return `Se registró hasta el ${end}`;
      return "Se registró en cualquier fecha";
    },
  },
  {
    type: "specific_cards",
    label: "Cartas específicas",
    evaluation: "collection",
    fields: [
      {
        key: "card_ids",
        label: "Cartas",
        kind: "cards",
        required: true,
        max: 200,
        help: "La medalla se cumple cuando el jugador tiene TODAS las de la lista, sea una o varias.",
      },
    ],
    describe: (rule) => {
      const n = Array.isArray(rule.card_ids) ? rule.card_ids.length : 0;
      return n === 1 ? "Tener 1 carta específica" : `Tener ${n} cartas específicas`;
    },
  },
];

export const RULE_TYPES = RULE_DEFS.map((def) => def.type);

export function ruleDef(type: unknown): RuleDef | null {
  return RULE_DEFS.find((def) => def.type === type) ?? null;
}

export function ruleEvaluation(rule: MedalRule | null | undefined): RuleEvaluation | null {
  return ruleDef(rule?.type)?.evaluation ?? null;
}

// La regla de una medalla en una frase para el listado (o «Regla desconocida» si el tipo no está en el registro).
export function describeRule(rule: MedalRule | null | undefined): string {
  if (!rule) return "";
  const def = ruleDef(rule.type);
  return def ? def.describe(rule) : "Regla desconocida";
}

type Parsed = { ok: true; rule: MedalRule } | { ok: false; error: string };

function parseFields(def: RuleDef, fields: RuleField[], values: RuleFieldValues): Parsed {
  const rule: MedalRule = { type: def.type };

  for (const field of fields) {
    const raw = values[field.key];
    if (field.kind === "integer") {
      const text = (typeof raw === "string" ? raw : "").trim();
      if (text === "") {
        if (field.required) return { ok: false, error: `${field.label}: escribe un número.` };
        continue;
      }
      if (!/^\d{1,9}$/.test(text)) return { ok: false, error: `${field.label}: tiene que ser un número entero.` };
      const n = Number(text);
      if (n < field.min || n > field.max) {
        return { ok: false, error: `${field.label}: tiene que estar entre ${field.min} y ${field.max}.` };
      }
      rule[field.key] = n;
    } else if (field.kind === "date") {
      const text = (typeof raw === "string" ? raw : "").trim();
      if (text === "") {
        if (field.required) return { ok: false, error: `${field.label}: elige una fecha.` };
        rule[field.key] = null;
        continue;
      }
      if (!isRealDate(text)) return { ok: false, error: `${field.label}: la fecha no es válida.` };
      rule[field.key] = text;
    } else {
      const ids = Array.isArray(raw) ? raw.map((x) => String(x).trim()).filter((x) => x !== "") : [];
      if (ids.length === 0) {
        if (field.required) return { ok: false, error: "Agrega al menos una carta." };
        continue;
      }
      if (ids.some((id) => !UUID_RE.test(id))) return { ok: false, error: "Una de las cartas no es válida." };
      const unique = Array.from(new Set(ids.map((id) => id.toLowerCase())));
      if (unique.length > field.max) return { ok: false, error: `Puedes agregar hasta ${field.max} cartas.` };
      rule[field.key] = unique;
    }
  }

  const cross = def.crossCheck?.(rule) ?? null;
  if (cross) return { ok: false, error: cross };
  return { ok: true, rule };
}

// Arma la regla desde lo que escribió el formulario. Devuelve la regla o el error en español.
export function ruleFromFields(type: string, values: RuleFieldValues): Parsed {
  const def = ruleDef(type);
  if (!def) return { ok: false, error: "Elige el tipo de regla." };
  return parseFields(def, def.fields, values);
}

// Los campos fijos de una familia: todos menos el que cambia por nivel.
export function fixedFields(def: RuleDef): RuleField[] {
  return def.fields.filter((field) => field.key !== def.levelField);
}

// Los parámetros fijos de la regla de una familia (sin «type» y sin el campo del nivel).
export function paramsFromFields(type: string, values: RuleFieldValues): { ok: true; params: Record<string, unknown> } | { ok: false; error: string } {
  const def = ruleDef(type);
  if (!def) return { ok: false, error: "Elige el tipo de regla." };
  const parsed = parseFields(def, fixedFields(def), values);
  if (!parsed.ok) return parsed;
  const params: Record<string, unknown> = { ...parsed.rule };
  delete params.type;
  return { ok: true, params };
}

// Valida una regla ya armada (por ejemplo, la que viene guardada). Devuelve el error o null.
export function validateRule(rule: unknown): string | null {
  if (!rule || typeof rule !== "object" || Array.isArray(rule)) return "La regla no es válida.";
  const r = rule as MedalRule;
  const def = ruleDef(r.type);
  if (!def) return "Ese tipo de regla no existe.";
  const values: RuleFieldValues = {};
  for (const field of def.fields) {
    const v = r[field.key];
    values[field.key] = field.kind === "cards" ? (Array.isArray(v) ? v.map(String) : []) : v === null || v === undefined ? "" : String(v);
  }
  const result = ruleFromFields(def.type, values);
  return result.ok ? null : result.error;
}

// Los valores de los campos de una regla guardada, para llenar el formulario al editar.
export function fieldValuesFromRule(rule: MedalRule | null | undefined): RuleFieldValues {
  const def = ruleDef(rule?.type);
  if (!rule || !def) return {};
  const values: RuleFieldValues = {};
  for (const field of def.fields) {
    const v = rule[field.key];
    values[field.key] = field.kind === "cards" ? (Array.isArray(v) ? v.map(String) : []) : v === null || v === undefined ? "" : String(v);
  }
  return values;
}
