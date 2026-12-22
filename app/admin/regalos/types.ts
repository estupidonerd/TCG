import type { Rarity } from "@/lib/supabase/types";

// Tipos compartidos entre las acciones de servidor y la pantalla. Van en un
// archivo aparte porque un archivo "use server" solo puede exportar funciones.
export type GiftCardInput = { card_id: string; quantity: number };

export type GiftPackInput = { pack_type_id: string; quantity: number };

export type GiftAudience = "emails" | "all";

export type GiftFormInput = {
  title: string;
  message: string;
  packTypeId: string | null;
  cards: GiftCardInput[];
  // Sobres que se sortean al abrir (cada uno de 1 a 5).
  packs: GiftPackInput[];
  audience: GiftAudience;
  // Texto tal como lo pegó el admin; el servidor lo separa en correos.
  emailsText: string;
  // Jugadores elegidos uno a uno (se pueden combinar con los correos).
  userIds: string[];
};

export type GiftError = { error: string };

export type GiftReview = {
  recipients_count: number;
  not_found: string[];
  // Jugadores elegidos cuya cuenta ya no existe.
  missing_players?: number;
  cards: { card_id: string; name: string; rarity: Rarity; quantity: number }[];
  total_copies: number;
  packs: { pack_type_id: string; name: string; cards_count: number; quantity: number }[];
  total_packs: number;
};

export type GiftSendResult = {
  batch_id: string;
  recipients_count: number;
  not_found: string[];
};

export type GiftBatchRow = {
  id: string;
  title: string;
  message: string | null;
  audience: GiftAudience;
  recipients_count: number;
  created_at: string;
  cards: { name: string; quantity: number }[];
  packs: { name: string; quantity: number }[];
  opened: number;
  cancelled: number;
  pending: number;
};

export type GiftPendingPlayer = {
  user_id: string;
  display_name: string | null;
  player_code: string | null;
  email: string | null;
};

export type GiftBatchDetail = {
  pending_players: GiftPendingPlayer[];
  // true si hay más pendientes de los que se listan (se muestran los primeros).
  truncated: boolean;
};
