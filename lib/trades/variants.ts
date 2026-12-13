// Variantes secretas (2.7.C). Una carta variante (cards.variant_of no nulo):
//  - NUNCA se puede pedir en un intercambio: solo se puede ofrecer (create_trade lo valida en la
//    base; aquí se evita siquiera mostrarla en el selector «pido»);
//  - solo la ve quien la tiene, o quien la recibe en una oferta de otro jugador.

export type MaybeVariant = { variant_of: string | null };

export function isVariant(card: MaybeVariant): boolean {
  return card.variant_of !== null && card.variant_of !== undefined;
}

// El catálogo que se manda al navegador en «nuevo intercambio» (lo que se puede PEDIR y mostrar
// en la revisión): sin ninguna variante, tenga o no el jugador esa carta. Lo que el jugador
// ofrece sale de sus propias cartas (que sí pueden ser variantes).
export function catalogWithoutVariants<T extends MaybeVariant>(cards: T[]): T[] {
  return cards.filter((card) => !isVariant(card));
}

// Las cartas que se muestran en «pido»: las que la otra persona tiene como públicas Y están en
// el catálogo. Si tiene una variante pública, no está en el catálogo y simplemente no se muestra
// (sin error).
export function buildRequestCards<T extends { id: string }>(
  theirAvailable: Map<string, number>,
  catalogById: Map<string, T>,
): T[] {
  const cards: T[] = [];
  for (const id of theirAvailable.keys()) {
    const card = catalogById.get(id);
    if (card) cards.push(card);
  }
  return cards;
}

// ¿Se puede abrir la ficha de esta carta? Una variante que el jugador no tiene muestra la
// ficha secreta genérica (SecretCardDetail); si la tiene (cantidad mayor que 0), se ve como siempre.
export function canViewCardDetail(card: MaybeVariant, ownedQuantity: number | null | undefined): boolean {
  return !isVariant(card) || (ownedQuantity ?? 0) > 0;
}
