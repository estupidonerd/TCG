import { redirect } from "next/navigation";

// /decks nunca fue una ruta del juego (los mazos siempre estuvieron en
// /mazos), pero si alguien la tiene guardada, la manda a la pestaña Mazos.
export default function DecksRedirect() {
  redirect("/mazos");
}
