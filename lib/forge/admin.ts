// Forja: lo que comparten la pantalla del admin y sus acciones (límites, lectura de lo que llega
// del navegador, las reglas escritas con los números vigentes y los textos de los errores).
import type { ForgeItemMode, ForgeItemTarget, ForgeOdds, ForgeSettings } from "./types";

export const FORGE_LIMITS = {
  cards: { min: 1, max: 20 },
  keepCopies: { min: 0, max: 10 },
  weight: { min: 0, max: 100000 },
  coins: { min: 0, max: 10000 },
  simulationRuns: { min: 1, max: 20000 },
  simulationCards: 20,
} as const;

const isNum = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);
const inRange = (v: number, min: number, max: number) => v >= min && v <= max;

type Result<T> = { ok: true; value: T } | { ok: false; error: string };

function readPair(source: unknown, key: string, a: string, b: string): { [k: string]: number } | null {
  if (typeof source !== "object" || source === null) return null;
  const node = (source as Record<string, unknown>)[key];
  if (typeof node !== "object" || node === null) return null;
  const x = (node as Record<string, unknown>)[a];
  const y = (node as Record<string, unknown>)[b];
  return isNum(x) && isNum(y) ? { [a]: x, [b]: y } : null;
}

// Lee los ajustes que manda el formulario y devuelve los que sirven, o el primer error en español.
export function parseForgeSettings(values: unknown): Result<ForgeSettings> {
  if (typeof values !== "object" || values === null) return { ok: false, error: "Los ajustes no son válidos." };
  const v = values as Record<string, unknown>;
  const { cards, keepCopies, weight, coins } = FORGE_LIMITS;

  const minCards = v.minCards;
  const maxCards = v.maxCards;
  const keep = v.keepCopies;
  if (!isNum(minCards) || !Number.isInteger(minCards) || !inRange(minCards, cards.min, cards.max)) {
    return { ok: false, error: `El mínimo de cartas va de ${cards.min} a ${cards.max}.` };
  }
  if (!isNum(maxCards) || !Number.isInteger(maxCards) || !inRange(maxCards, cards.min, cards.max)) {
    return { ok: false, error: `El máximo de cartas va de ${cards.min} a ${cards.max}.` };
  }
  if (minCards > maxCards) return { ok: false, error: "El mínimo de cartas no puede ser mayor que el máximo." };
  if (!isNum(keep) || !Number.isInteger(keep) || !inRange(keep, keepCopies.min, keepCopies.max)) {
    return { ok: false, error: `Las copias que se conservan van de ${keepCopies.min} a ${keepCopies.max}.` };
  }

  const failFloor = v.failFloor;
  if (!isNum(failFloor) || !inRange(failFloor, 0, 100)) {
    return { ok: false, error: "El piso del fallo va de 0 a 100 puntos." };
  }

  const odds = v.odds as Record<string, unknown> | undefined;
  const weights = odds?.weights as Record<string, unknown> | undefined;
  const w = {
    fail: weights?.fail,
    variant: weights?.variant,
    rare: weights?.rare,
    epic: weights?.epic,
  };
  if (!isNum(w.fail) || !isNum(w.variant) || !isNum(w.rare) || !isNum(w.epic)) {
    return { ok: false, error: "Todos los pesos tienen que ser números." };
  }
  const perRare = readPair(odds, "per_extra_card", "rare", "epic");
  const caps = readPair(odds, "caps", "rare", "epic");
  const rareCard = readPair(odds?.per_copy, "rare_card", "rare", "epic");
  const epicCard = readPair(odds?.per_copy, "epic_card", "rare", "epic");
  const variantNoOther = readPair(odds?.per_copy, "variant_no_other", "rare", "epic");
  const levelsRare = readPair(odds?.levels, "rare", "medias", "altas");
  const levelsEpic = readPair(odds?.levels, "epic", "medias", "altas");
  if (!perRare || !caps || !rareCard || !epicCard || !variantNoOther || !levelsRare || !levelsEpic) {
    return { ok: false, error: "Todos los bonos, los topes y los umbrales tienen que ser números." };
  }

  const all = [
    w.fail, w.variant, w.rare, w.epic,
    perRare.rare, perRare.epic, caps.rare, caps.epic,
    rareCard.rare, rareCard.epic, epicCard.rare, epicCard.epic,
    variantNoOther.rare, variantNoOther.epic,
    levelsRare.medias, levelsRare.altas, levelsEpic.medias, levelsEpic.altas,
  ];
  if (all.some((n) => !inRange(n, weight.min, weight.max))) {
    return { ok: false, error: `Los pesos, bonos, topes y umbrales van de ${weight.min} a ${weight.max}.` };
  }
  if (levelsRare.medias > levelsRare.altas || levelsEpic.medias > levelsEpic.altas) {
    return { ok: false, error: "En cada medidor, el umbral de «medias» no puede ser mayor que el de «altas»." };
  }

  const c = v.consolation as Record<string, unknown> | undefined;
  const consolation = { comun: c?.comun, rara: c?.rara, epica: c?.epica, legendaria: c?.legendaria };
  for (const value of Object.values(consolation)) {
    if (!isNum(value) || !Number.isInteger(value) || !inRange(value, coins.min, coins.max)) {
      return { ok: false, error: `Las monedas de consuelo van de ${coins.min} a ${coins.max}, en números enteros.` };
    }
  }

  return {
    ok: true,
    value: {
      minCards,
      maxCards,
      keepCopies: keep,
      failFloor,
      odds: {
        weights: { fail: w.fail, variant: w.variant, rare: w.rare, epic: w.epic },
        per_copy: {
          rare_card: { rare: rareCard.rare, epic: rareCard.epic },
          epic_card: { rare: epicCard.rare, epic: epicCard.epic },
          variant_no_other: { rare: variantNoOther.rare, epic: variantNoOther.epic },
        },
        per_extra_card: { rare: perRare.rare, epic: perRare.epic },
        caps: { rare: caps.rare, epic: caps.epic },
        levels: {
          rare: { medias: levelsRare.medias, altas: levelsRare.altas },
          epic: { medias: levelsEpic.medias, altas: levelsEpic.altas },
        },
      } satisfies ForgeOdds,
      consolation: {
        comun: consolation.comun as number,
        rara: consolation.rara as number,
        epica: consolation.epica as number,
        legendaria: consolation.legendaria as number,
      },
    },
  };
}

// Lee lo que manda el simulador: una lista de cartas con cantidad y cuántas veces simular.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function parseSimulation(
  cards: unknown,
  runs: unknown,
): Result<{ inputs: { card_id: string; quantity: number }[]; runs: number }> {
  if (!Array.isArray(cards) || cards.length === 0) return { ok: false, error: "Elige al menos una carta." };
  if (cards.length > FORGE_LIMITS.simulationCards) {
    return { ok: false, error: `Elige como máximo ${FORGE_LIMITS.simulationCards} cartas distintas.` };
  }
  const inputs: { card_id: string; quantity: number }[] = [];
  for (const item of cards) {
    const id = (item as { card_id?: unknown })?.card_id;
    const quantity = (item as { quantity?: unknown })?.quantity;
    if (typeof id !== "string" || !UUID.test(id) || !isNum(quantity) || !Number.isInteger(quantity) || quantity < 1 || quantity > 100) {
      return { ok: false, error: "Alguna carta o su cantidad no es válida." };
    }
    inputs.push({ card_id: id, quantity });
  }
  const { min, max } = FORGE_LIMITS.simulationRuns;
  if (!isNum(runs) || !Number.isInteger(runs) || runs < min || runs > max) {
    return { ok: false, error: `Las simulaciones van de ${min} a ${max}.` };
  }
  return { ok: true, value: { inputs, runs } };
}

// 0.3 -> «30 %», 0.0714 -> «7,1 %».
export function percentText(p: number): string {
  const n = Math.round(p * 1000) / 10;
  return `${String(n).replace(".", ",")} %`;
}

// Un número de peso sin ceros de más y con coma decimal: 6.5 -> «6,5».
export function numText(n: number): string {
  return String(Math.round(n * 100) / 100).replace(".", ",");
}

// La regla de la variante, escrita con los números vigentes, para que el admin la pueda verificar.
export function variantRuleText(odds: ForgeOdds): string {
  const { rare, epic } = odds.per_copy.variant_no_other;
  return `Cada copia de variante puesta suma ${numText(rare)} a rara y ${numText(epic)} a épica, solo si no hay otra variante posible en la mezcla.`;
}

// Las reglas completas de los pesos, con los números vigentes (la ayuda del admin).
export function forgeRulesLines(settings: Pick<ForgeSettings, "minCards" | "odds">): string[] {
  const o = settings.odds;
  return [
    `Se parte de los pesos base: falla ${numText(o.weights.fail)}, variante ${numText(o.weights.variant)}, rara ${numText(o.weights.rare)} y épica ${numText(o.weights.epic)}.`,
    `Cada copia de una carta rara puesta suma ${numText(o.per_copy.rare_card.rare)} a rara y ${numText(o.per_copy.rare_card.epic)} a épica.`,
    `Cada copia de una carta épica puesta suma ${numText(o.per_copy.epic_card.rare)} a rara y ${numText(o.per_copy.epic_card.epic)} a épica.`,
    variantRuleText(o),
    "Una variante puesta no suma el bono de su propia rareza: solo el de variante, y solo en ese caso.",
    `Por cada carta puesta por encima de ${settings.minCards} se suma ${numText(o.per_extra_card.rare)} a rara y ${numText(o.per_extra_card.epic)} a épica.`,
    `El peso de rara no pasa de ${numText(o.caps.rare)} ni el de épica de ${numText(o.caps.epic)}.`,
    "El peso de variante solo existe si hay una variante activa cuya carta base esté entre las cartas puestas; si no, vale 0. La variante que sale se elige entre esas, ponderando por las copias puestas de su base.",
    "Una rareza sin ninguna carta visible (activa, de una expansión activa, sin variantes) pesa 0. Si no queda ningún resultado posible, sale falla.",
    "Un objeto se aplica encima de estos pesos sin cambiar el total: lo que gana un resultado sale del peso de fallar. La forja segura convierte todo el fallo en «común»; un boost multiplica su resultado (el de legendaria suma puntos de probabilidad) sin bajar el fallo del piso.",
    "La común y la legendaria salen de la expansión de la que más cartas se pusieron (si hay empate, al azar). Si esa no tiene una común que dar, se pasa a la siguiente. La legendaria del ciclo de la tienda que está en curso nunca sale de la forja; las de ciclos futuros, terminados o apagados sí pueden salir.",
    `Los medidores del jugador: rara «medias» desde ${numText(o.levels.rare.medias)} y «altas» desde ${numText(o.levels.rare.altas)}; épica «medias» desde ${numText(o.levels.epic.medias)} y «altas» desde ${numText(o.levels.epic.altas)}.`,
  ];
}

export function adminForgeError(message: string | undefined | null): string {
  const text = message ?? "";
  const known = [
    "Elige al menos una carta.",
    "Una de las cartas no existe.",
    "Las cartas legendarias no se pueden forjar.",
    "Ese objeto no existe.",
  ].find((k) => text.includes(k));
  return known ?? "No se pudo completar. Intenta de nuevo.";
}

// --- Objetos de forja -------------------------------------------------------

export const FORGE_ITEM_MODES: { value: ForgeItemMode; label: string }[] = [
  { value: "safe", label: "Forja segura (quita el fallo)" },
  { value: "boost", label: "Boost (sube un resultado)" },
];
export const FORGE_ITEM_TARGETS: { value: ForgeItemTarget; label: string }[] = [
  { value: "rare", label: "Rara" },
  { value: "epic", label: "Épica" },
  { value: "variant", label: "Variante" },
  { value: "legendary", label: "Legendaria" },
];

export type ForgeItemInput = {
  id: string | null;
  name: string;
  mode: ForgeItemMode;
  target: ForgeItemTarget | null;
  multiplier: number | null;
  points: number | null;
  maxQuantity: number | null;
  active: boolean;
};

// Lee el formulario de un objeto. La base vuelve a revisar todo.
export function parseForgeItemForm(formData: FormData): Result<ForgeItemInput> {
  const text = (name: string) => String(formData.get(name) ?? "").trim();
  const number = (name: string) => (text(name) === "" ? Number.NaN : Number(text(name).replace(",", ".")));

  const id = text("id");
  if (id !== "" && !UUID.test(id)) return { ok: false, error: "El objeto no es válido." };
  const name = text("name");
  if (name === "" || name.length > 60) return { ok: false, error: "El nombre es obligatorio (hasta 60 letras)." };

  const mode = text("mode") as ForgeItemMode;
  if (!FORGE_ITEM_MODES.some((m) => m.value === mode)) return { ok: false, error: "Elige el tipo de objeto." };

  let target: ForgeItemTarget | null = null;
  let multiplier: number | null = null;
  let points: number | null = null;
  if (mode === "boost") {
    target = text("target") as ForgeItemTarget;
    if (!FORGE_ITEM_TARGETS.some((t) => t.value === target)) {
      return { ok: false, error: "Elige a qué resultado apunta el boost." };
    }
    if (target === "legendary") {
      points = number("points");
      if (!(points > 0 && points <= 100)) return { ok: false, error: "Los puntos van de más de 0 a 100." };
    } else {
      multiplier = number("multiplier");
      if (!(multiplier > 1 && multiplier <= 100)) return { ok: false, error: "El multiplicador tiene que ser mayor que 1 (hasta 100)." };
    }
  }

  let maxQuantity: number | null = null;
  if (text("max_quantity") !== "") {
    maxQuantity = number("max_quantity");
    if (!Number.isInteger(maxQuantity) || maxQuantity < 1 || maxQuantity > 1000) {
      return { ok: false, error: "El máximo por jugador va de 1 a 1000 (o vacío = sin máximo)." };
    }
  }

  return {
    ok: true,
    value: { id: id === "" ? null : id, name, mode, target, multiplier, points, maxQuantity, active: formData.get("active") === "on" },
  };
}

export function adminForgeItemError(message: string | undefined | null): string {
  const text = message ?? "";
  const known = [
    "El nombre es obligatorio y puede tener hasta 60 letras.",
    "El máximo por jugador va de 1 a 1000 (o vacío = sin máximo).",
    "Elige el tipo de objeto.",
    "Elige a qué resultado apunta el boost.",
    "Los puntos de probabilidad de la legendaria van de más de 0 a 100.",
    "El multiplicador tiene que ser mayor que 1 (hasta 100).",
    "Ese objeto no existe.",
    "El tipo de un objeto no se puede cambiar: crea uno nuevo.",
  ].find((k) => text.includes(k));
  return known ?? "No se pudo guardar. Intenta de nuevo.";
}
