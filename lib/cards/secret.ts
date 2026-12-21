// Carta secreta (2.19). La misma regla central que public.is_card_secret en la base: una carta es secreta si es una
// variante (variant_of no nulo), si está marcada a mano (is_secret) o si es la recompensa de una medalla (is_medal_reward, 1.3).
//
// Una carta secreta se comporta como una variante: oculta hasta que el jugador la consigue, fuera de los totales,
// no se puede pedir en un intercambio (se puede ofrecer) y nunca sale en la carta misteriosa.
export type MaybeSecret = { variant_of?: string | null; is_secret?: boolean | null; is_medal_reward?: boolean | null };

export function isSecretCard(card: MaybeSecret): boolean {
  return (card.variant_of !== null && card.variant_of !== undefined) || card.is_secret === true || card.is_medal_reward === true;
}

// Las cartas que se mandan a la Colección: las normales (conseguidas o no) y las secretas SOLO si el jugador ya las
// tiene. Una secreta que no tiene no viaja al navegador (ni su nombre ni su arte).
export function visibleInCollection<T extends MaybeSecret & { quantity: number }>(cards: T[]): T[] {
  return cards.filter((card) => !isSecretCard(card) || card.quantity > 0);
}
