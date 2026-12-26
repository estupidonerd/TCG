import type { FrameMode } from "@/lib/cards/frame";

export type TradeDefault = "publicas" | "privadas";

export type Profile = {
  id: string;
  display_name: string | null;
  player_code: string;
  avatar_url: string | null;
  created_at: string;
  is_admin: boolean;
  trade_default: TradeDefault;
  has_seen_welcome: boolean;
  banned_until: string | null;
};

export type Rarity = "comun" | "rara" | "epica" | "legendaria";

export const RARITIES: Rarity[] = ["comun", "rara", "epica", "legendaria"];

export const RARITY_LABELS: Record<Rarity, string> = {
  comun: "Común",
  rara: "Rara",
  epica: "Épica",
  legendaria: "Legendaria",
};

export type CardSet = {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  released_at: string | null;
  is_active: boolean;
  // Grupo especial (2.19): su anillo de progreso no se muestra hasta que el jugador tenga una carta de él.
  hide_progress_until_owned?: boolean;
  // Marco de las cartas de la expansión (ver lib/cards/frame.ts). Solo vienen en las lecturas con select("*").
  frame_mode?: FrameMode;
  frame_color_hex?: string | null;
  frame_url?: string | null;
  icon_color_hex?: string | null;
};

export type Genre = {
  id: string;
  slug: string;
  name: string;
  sort_order: number;
  base_ability_name: string;
  base_ability_text: string;
  fandom_ability_name: string;
  fandom_ability_text: string;
  color_hex: string | null;
  icon_url: string | null;
  // Color propio del marco para las cartas de este género (ver lib/cards/frame.ts).
  frame_recolor: boolean;
  frame_color_hex: string | null;
};

export type Trait = {
  id: string;
  slug: string;
  name: string;
  sort_order: number;
  ability_name: string;
  ability_text: string;
  color_hex: string | null;
  icon_url: string | null;
};

// Plantilla general de composición del arte de carta (game_settings.card_template).
// Todo valor espacial es porcentaje relativo al tamaño de la carta, nunca
// píxeles fijos, para que escale igual en pantalla e impresión. El tamaño de
// los íconos va compartido de a par (un tamaño para los dos); Poder y
// Puntaje tienen cada uno su propio tamaño (no siempre se leen igual de
// bien al mismo tamaño). Cada uno de los 4 elementos (íconos de Género y
// Rasgo, Poder, Puntaje) se ubica por su CENTRO: x e y de -100 a 100, donde
// 0,0 es el centro de la carta, x positivo es a la derecha, y positivo hacia
// arriba y +-100 son los bordes (la escala es por eje). Una plantilla guardada
// con el formato viejo (offset_x/offset_y desde una esquina) se convierte al
// leerla: ver lib/cards/template.ts.
export type CardTemplateCenter = { x: number; y: number };

export type CardTemplate = {
  marco_url: string | null;
  // El tamaño y el interlineado del nombre viven por carta (cards.name_font_size
  // / cards.name_line_height), no acá: nombres de largo distinto necesitan
  // ajustes distintos. Esta zona solo define dónde y con qué rotación va.
  zona_nombre: {
    x: number;
    y: number;
    ancho: number;
    alto: number;
    angulo: number;
  };
  "tamaño_iconos": number;
  "tamaño_poder": number;
  "tamaño_score": number;
  // Estiramiento vertical de Poder/Puntaje, en % (100 = normal), sin tocar
  // el ancho -- solo la altura de esos dos números, nunca del nombre.
  "altura_poder_score": number;
  icono_genero: CardTemplateCenter;
  icono_rasgo: CardTemplateCenter;
  poder: CardTemplateCenter;
  score: CardTemplateCenter;
  // Línea de crédito de impresión/postal: siempre centrada en X, solo
  // necesita desplazamiento vertical y tamaño.
  credito: { offset_y: number; "tamaño": number };
};

export type GameSettings = {
  id: true;
  card_back_screen_url: string | null;
  card_back_print_url: string | null;
  postal_back_print_url: string | null;
  pack_image_url: string | null;
  card_template: CardTemplate | null;
  card_name_font_url: string | null;
  max_decks_per_user?: number;
  // Pesos dentro de la rareza en el sorteo de sobres (open_pack_for_user).
  variant_draw_weight?: number;
  weekly_featured_multiplier?: number;
  // Desde cuándo cuenta el historial para las medallas (1.3.B). Nulo: cuenta todo.
  medals_count_since?: string | null;
  // Ayuda (2.17).
  contact_email?: string | null;
  guide_pdf_url?: string | null;
  // Ícono de reserva de /medallas (1.3.E). Nulo: el dibujo de la app.
  medal_generic_icon_url?: string | null;
  // Botón externo de la Tienda: van juntos (los dos nulos = sin botón).
  shop_link_label?: string | null;
  shop_link_url?: string | null;
};

export type Card = {
  id: string;
  set_id: string;
  slug: string;
  name: string;
  description: string | null;
  rarity: Rarity;
  image_front_url: string | null;
  print_front_url: string | null;
  artist: string | null;
  is_active: boolean;
  released_at: string | null;
  sort_order: number;
  genre_id: string | null;
  trait_id: string | null;
  power: number | null;
  score: number | null;
  is_fandom: boolean;
  use_card_name_as_display: boolean;
  display_line_1: string | null;
  display_line_2: string | null;
  display_line_3: string | null;
  chapter_info: string | null;
  apply_art_template: boolean;
  name_shadow_intensity: number;
  name_font_size: number;
  name_line_height: number;
  // Si no es null, esta carta es una variante de otra (id de la carta
  // base). En /coleccion, una variante que el jugador no tiene no aparece
  // en absoluto hasta que consigue al menos 1 copia.
  variant_of: string | null;
  // Carta secreta marcada a mano (2.19): se comporta como una variante (ver lib/cards/secret.ts).
  is_secret?: boolean;
  // Recompensa de una medalla (1.3): cuenta como secreta (ver lib/cards/secret.ts).
  is_medal_reward?: boolean;
};

// Datos de la carta base que se usan para prellenar el formulario al crear
// una variante -- deliberadamente NO incluye rarity, image_front_url ni
// print_front_url (eso es justo lo que cambia en la variante).
export type BaseCardOption = {
  id: string;
  name: string;
  description: string | null;
  chapter_info: string | null;
  genre_id: string | null;
  trait_id: string | null;
  power: number | null;
  score: number | null;
  set_id: string;
  sort_order: number;
  released_at: string | null;
};

// Límite de chapter_info: calculado (no inventado) midiendo con Titillium Web
// real cuánto texto entra en 57mm de ancho (63mm de carta - 3mm de margen de
// seguridad a cada lado, el mismo ART_W_MM de components/imprimir/print-block.tsx)
// a 8pt (el extremo más exigente del rango de 7-8pt) en 2 líneas.
export const CHAPTER_INFO_MAX_LENGTH = 90;

// Una carta activa del juego combinada con cuántas copias tiene el jugador
// (0 si no la tiene). Usado en /coleccion.
export type CollectionCard = Card & { quantity: number };

// Piel puramente cosmética del sobre CERRADO en /canjear -- no afecta
// pesos de rareza ni cantidad de cartas, solo cómo se ve antes de abrirlo.
export const PACK_SKINS = ["normal", "dorado", "tornasolado"] as const;
export type PackSkin = (typeof PACK_SKINS)[number];

export type PackType = {
  id: string;
  name: string;
  cards_count: number;
  rarity_weights: Record<Rarity, number>;
  allowed_set_ids: string[];
  guaranteed_rarity: Rarity | null;
  image_url: string | null;
  skin: PackSkin;
  // Null = activo. Con fecha = archivado (oculto de la lista y de los
  // selectores; sus códigos y regalos existentes siguen funcionando).
  archived_at?: string | null;
};

export type RedeemedCard = {
  card_id: string;
  slug: string;
  name: string;
  rarity: Rarity;
  image_front_url: string | null;
  is_new: boolean;
  // «Elegir 1 de 3»: la carta de más del sobre bueno (va al final).
  is_bonus?: boolean;
  // Cantidad total (no solo la de este sobre) que el jugador tiene de esta
  // carta después del canje -- la necesita el interruptor "Disponible
  // para intercambio" para calcular a qué valor de public_quantity
  // corresponde "todo público" (quantity - 1).
  quantity: number;
  // Lo que necesita la plantilla de arte para que la carta se vea igual acá
  // que en la colección, apenas se revela.
  genre_id: string | null;
  trait_id: string | null;
  power: number | null;
  score: number | null;
  use_card_name_as_display: boolean;
  display_line_1: string | null;
  display_line_2: string | null;
  display_line_3: string | null;
  apply_art_template: boolean;
  name_shadow_intensity: number;
  name_font_size: number;
  name_line_height: number;
  // Para el brillo de foil: variante siempre tornasolado, sin importar rareza.
  variant_of: string | null;
};

export type RedeemResult = {
  redemption_id: string;
  pack_type_name: string;
  pack_image_url: string | null;
  skin: PackSkin;
  // Preferencia del jugador al momento del canje: determina si las cartas
  // repetidas de este sobre ya quedaron públicas o privadas por defecto.
  trade_default: TradeDefault;
  cards: RedeemedCard[];
};

// Regalos de cartas (supabase/migrations/20260928000000_gifts.sql).
export type GiftPending = {
  id: string;
  message: string | null;
  created_at: string;
  pack_type_name: string;
  pack_image_url: string | null;
  skin: PackSkin;
};

export type GiftOpenedCard = {
  card_id: string;
  slug: string;
  name: string;
  rarity: Rarity;
  image_front_url: string | null;
  quantity: number;
};

export type GiftOpenedPack = {
  pack_type_id: string;
  name: string;
  quantity: number;
};

export type GiftOpened = {
  id: string;
  message: string | null;
  opened_at: string;
  cards: GiftOpenedCard[];
  // Sobres que se sortearon al abrirlo (vacío en regalos solo de cartas).
  packs: GiftOpenedPack[];
};

export type MyGifts = {
  pending_count: number;
  pending: GiftPending[];
  opened: GiftOpened[];
};

// Una revelación de un regalo: la forma del sobre normal (sin redemption_id).
// "pack" = un sobre sorteado al abrir; "fixed" = las cartas fijas del regalo.
export type GiftReveal = Omit<RedeemResult, "redemption_id"> & {
  kind: "pack" | "fixed";
};

// Lo que devuelve open_gift: el mensaje y la lista de revelaciones, que se
// reproducen una tras otra. (El resultado también trae en el nivel superior
// los campos de la primera revelación, solo por compatibilidad.)
export type OpenGiftResult = {
  gift_id: string;
  message: string | null;
  reveals: GiftReveal[];
};

export type CodeBatchStats = {
  batch_label: string;
  pack_type_id: string;
  pack_type_name: string;
  total_codes: number;
  total_max_uses: number;
  total_uses_count: number;
  fully_redeemed_codes: number;
  active_codes: number;
  expires_at: string | null;
  created_at: string;
};

export type TradeStatus = "pendiente" | "aceptado" | "rechazado" | "cancelado" | "expirado";

export type Trade = {
  id: string;
  // null = esa cuenta fue eliminada (el intercambio sigue en el historial del
  // otro jugador; se muestra como «Cuenta eliminada»).
  sender_id: string | null;
  receiver_id: string | null;
  status: TradeStatus;
  message: string | null;
  created_at: string;
  resolved_at: string | null;
  expires_at: string | null;
};

export type TradeItem = {
  id: string;
  trade_id: string;
  user_id: string | null; // null = la cuenta dueña de la carta fue eliminada
  card_id: string;
  quantity: number;
};

// Campos públicos de un profile ajeno, resueltos vía get_public_profiles()/
// find_profile_by_code() (RPC security definer) -- nunca incluye is_admin.
export type PublicProfile = {
  id: string;
  display_name: string | null;
  player_code: string;
  avatar_url: string | null;
  // La medalla destacada del jugador (get_featured_medals), si eligió una. La suman las pantallas que la muestran.
  featured_medal?: { name: string; icon_url: string | null; color_token?: string; color_hex?: string | null; intensity?: number } | null;
};

export type Contact = {
  id: string;
  user_id: string;
  contact_user_id: string;
  nickname: string | null;
  created_at: string;
};

export type Deck = {
  id: string;
  user_id: string;
  name: string;
  is_complete: boolean;
  created_at: string;
  updated_at: string;
};

export type DeckCard = {
  deck_id: string;
  card_id: string;
  quantity: number;
};

export type FeedbackType = "falla" | "sugerencia" | "otro";

export const FEEDBACK_TYPE_LABELS: Record<FeedbackType, string> = {
  falla: "Falla",
  sugerencia: "Sugerencia",
  otro: "Otro",
};

export type Feedback = {
  id: string;
  user_id: string | null;
  type: FeedbackType;
  page_path: string;
  message: string;
  created_at: string;
  device_info: string | null;
};

export type BlockedUser = {
  blocker_id: string;
  blocked_id: string;
  created_at: string;
};

export type VoteOption = {
  id: string;
  slug: string;
  label: string;
  description: string;
  sort_order: number;
  is_active: boolean;
};

export type VoteResponse = {
  user_id: string;
  ranking: string[];
  other_text: string | null;
  created_at: string;
  updated_at: string;
};

// ---- Monedas -----------------------------------------------------------
// Lo que devuelve get_my_wallet() (el jugador que llama, por auth.uid()).
export type WalletItem = {
  item_key: string;
  label: string;
  quantity: number;
  max_quantity: number | null;
};

export type MyWallet = {
  balance: number;
  // Dirección del ícono de la moneda (la propia o /currency-default.svg).
  icon_url: string;
  items: WalletItem[];
};

// Un movimiento de get_my_coin_history(): label es el motivo legible.
export type CoinMovement = {
  id: number;
  amount: number;
  reason: string;
  label: string;
  created_at: string;
};

export type CoinHistoryPage = {
  items: CoinMovement[];
  // Id con el que se pide la página siguiente; null si no hay más.
  next_before: number | null;
};

// Lo que devuelve admin_get_user_wallet() (solo el panel de admin).
export type AdminCoinMovement = CoinMovement & {
  ref_type: string | null;
  ref_id: string | null;
};

export type AdminUserWallet = {
  balance: number;
  items: WalletItem[];
  history: AdminCoinMovement[];
};
