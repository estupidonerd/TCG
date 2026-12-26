// Lo que devuelven beta_reward_preview y beta_reward_run.
export type PreviewAccount = {
  user_id: string;
  name: string | null;
  code: string | null;
  cards_before: number;
  packs: number;
  leftover: number;
  had_legendary: boolean;
  coins: number;
};

export type Preview = {
  accounts: PreviewAccount[];
  totals: Record<"accounts" | "cards" | "packs" | "coins" | "legendary" | "gifts" | "shields", number>;
  reset: Record<string, number>;
  keep: Record<string, number>;
  blockers: string[];
};

export type Summary = Record<
  "accounts" | "packs" | "coins" | "legendary" | "cards_removed" | "gifts" | "decks" | "trades" | "listings" | "shields",
  number
>;

export type LogRow = {
  name: string | null;
  code: string | null;
  cards_before: number;
  packs_granted: number;
  leftover_cards: number;
  coins_granted: number;
  had_legendary: boolean;
  executed_at: string;
};
