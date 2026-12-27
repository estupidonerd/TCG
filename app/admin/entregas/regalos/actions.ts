"use server";

import { ADMIN } from "@/lib/admin/routes";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/admin/require-admin";
import { createAdminClient } from "@/lib/supabase/admin";
import { UUID_RE } from "@/lib/medals/admin";
import type {
  GiftBatchDetail,
  GiftBatchRow,
  GiftError,
  GiftFormInput,
  GiftPendingPlayer,
  GiftReview,
  GiftSendResult,
} from "./types";

const MAX_LISTED_PENDING = 200;
const MAX_BATCHES = 30;

// Separa por espacios, comas, punto y coma o saltos de línea. La función de
// Postgres vuelve a recortar, pasar a minúsculas y quitar duplicados.
function parseEmails(text: string): string[] {
  return text
    .split(/[\s,;]+/)
    .map((e) => e.trim())
    .filter(Boolean);
}

function rpcArgs(adminId: string, input: GiftFormInput, dryRun: boolean) {
  const userIds = input.audience === "emails" ? input.userIds.filter((id) => UUID_RE.test(id)) : [];
  return {
    // Solo si hay jugadores elegidos: sin ellos la llamada es la de siempre.
    ...(userIds.length > 0 ? { p_user_ids: userIds } : {}),
    p_admin_id: adminId,
    p_title: input.title,
    p_message: input.message,
    p_pack_type_id: input.packTypeId || null,
    p_cards: input.cards,
    p_packs: input.packs,
    p_audience: input.audience,
    p_emails: input.audience === "emails" ? parseEmails(input.emailsText) : null,
    p_dry_run: dryRun,
  };
}

// Los mensajes que lanza la base (P0001) se muestran tal cual; se devuelven como dato porque en producción Next oculta
// el mensaje de lo que se lanza.
const giftError = (error: { message: string; code?: string }): GiftError => ({
  error: error.code === "P0001" ? error.message : "No se pudo completar. Intenta de nuevo.",
});

// "Revisar": simulacro, no escribe nada.
export async function reviewGift(input: GiftFormInput): Promise<GiftReview | GiftError> {
  const { user } = await requireAdmin();
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("create_gift_batch", rpcArgs(user.id, input, true));
  if (error) return giftError(error);
  return data as GiftReview;
}

// "Enviar regalo": crea el lote y un regalo por destinatario. Para "todos"
// exige la palabra TODOS también acá, no solo en el navegador.
export async function sendGift(
  input: GiftFormInput,
  confirmWord: string,
): Promise<GiftSendResult | GiftError> {
  const { user } = await requireAdmin();
  if (input.audience === "all" && confirmWord.trim() !== "TODOS") {
    return { error: "Para enviar a todos los jugadores escribe la palabra TODOS." };
  }
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("create_gift_batch", rpcArgs(user.id, input, false));
  if (error) return giftError(error);
  revalidatePath(ADMIN.regalos);
  return data as GiftSendResult;
}

export async function listGiftBatches(): Promise<GiftBatchRow[]> {
  await requireAdmin();
  const admin = createAdminClient();

  const { data: batches, error } = await admin
    .from("gift_batches")
    .select(
      "id, title, message, audience, recipients_count, created_at, gift_batch_cards(quantity, cards(name)), gift_batch_packs(quantity, pack_types(name))",
    )
    .order("created_at", { ascending: false })
    .limit(MAX_BATCHES);
  if (error) throw new Error(error.message);

  const count = async (batchId: string, status: "opened" | "cancelled") => {
    const { count: n, error: countError } = await admin
      .from("gifts")
      .select("id", { count: "exact", head: true })
      .eq("batch_id", batchId)
      .eq("status", status);
    if (countError) throw new Error(countError.message);
    return n ?? 0;
  };

  return Promise.all(
    (batches ?? []).map(async (b) => {
      const [opened, cancelled] = await Promise.all([count(b.id, "opened"), count(b.id, "cancelled")]);
      const cards = ((b.gift_batch_cards ?? []) as unknown as {
        quantity: number;
        cards: { name: string } | null;
      }[])
        .map((c) => ({ name: c.cards?.name ?? "—", quantity: c.quantity }))
        .sort((x, y) => x.name.localeCompare(y.name, "es"));
      const packs = ((b.gift_batch_packs ?? []) as unknown as {
        quantity: number;
        pack_types: { name: string } | null;
      }[])
        .map((c) => ({ name: c.pack_types?.name ?? "—", quantity: c.quantity }))
        .sort((x, y) => x.name.localeCompare(y.name, "es"));
      return {
        id: b.id as string,
        title: b.title as string,
        message: (b.message as string | null) ?? null,
        audience: b.audience as "all" | "emails",
        recipients_count: b.recipients_count as number,
        created_at: b.created_at as string,
        cards,
        packs,
        opened,
        cancelled,
        pending: Math.max(0, (b.recipients_count as number) - opened - cancelled),
      };
    }),
  );
}

// Quiénes todavía no abrieron el regalo (los primeros MAX_LISTED_PENDING).
export async function getGiftBatchDetail(batchId: string): Promise<GiftBatchDetail> {
  await requireAdmin();
  const admin = createAdminClient();

  const { data: gifts, error } = await admin
    .from("gifts")
    .select("user_id")
    .eq("batch_id", batchId)
    .eq("status", "pending")
    .order("created_at", { ascending: true })
    .limit(MAX_LISTED_PENDING + 1);
  if (error) throw new Error(error.message);

  const rows = gifts ?? [];
  const truncated = rows.length > MAX_LISTED_PENDING;
  const ids = rows.slice(0, MAX_LISTED_PENDING).map((g) => g.user_id as string);
  if (ids.length === 0) return { pending_players: [], truncated: false };

  const { data: profiles } = await admin
    .from("profiles")
    .select("id, display_name, player_code")
    .in("id", ids);
  const byId = new Map((profiles ?? []).map((p) => [p.id as string, p]));

  const pending_players: GiftPendingPlayer[] = await Promise.all(
    ids.map(async (id) => {
      const { data } = await admin.auth.admin.getUserById(id);
      const p = byId.get(id);
      return {
        user_id: id,
        display_name: (p?.display_name as string | null) ?? null,
        player_code: (p?.player_code as string | null) ?? null,
        email: data?.user?.email ?? null,
      };
    }),
  );
  return { pending_players, truncated };
}

export async function cancelGiftBatch(batchId: string): Promise<number> {
  const { user } = await requireAdmin();
  const admin = createAdminClient();
  const { data, error } = await admin.rpc("cancel_gift_batch", {
    p_admin_id: user.id,
    p_batch_id: batchId,
  });
  if (error) throw new Error(error.message);
  revalidatePath(ADMIN.regalos);
  return (data as number) ?? 0;
}
