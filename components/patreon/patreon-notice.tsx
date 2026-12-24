"use client";

import { useEffect, useState } from "react";
import { usePathname } from "next/navigation";
import { useUser } from "@/components/providers/user-provider";
import { useTour } from "@/components/tour/tour-provider";
import { createClient } from "@/lib/supabase/client";
import type { PatronStatus } from "@/lib/patreon/shared";
import { PATREON_TEXTS } from "@/lib/patreon/texts";
import { Actions, PatreonWindow, WriteToUs, primaryStyle, textStyle } from "./patreon-window";

const T = PATREON_TEXTS;

// El aviso emergente al entrar: ventajas suspendidas por conflicto, o rechazo por Discord. La base recuerda que ya se
// vio y solo vuelve a salir si cambia el estado. Si no se puede leer, no muestra nada.
export function PatreonNotice() {
  const { user } = useUser();
  const pathname = usePathname();
  const [status, setStatus] = useState<PatronStatus | null>(null);
  const userId = user?.id;
  const { busy: tourBusy } = useTour();

  useEffect(() => {
    if (!userId) return;
    let cancelled = false;
    void createClient()
      .rpc("my_patron_status")
      .then(({ data }) => {
        if (!cancelled) setStatus((data as PatronStatus | null) ?? null);
      });
    return () => {
      cancelled = true;
    };
  }, [userId]);

  if (!userId || !status?.popup || tourBusy || pathname.startsWith("/admin") || pathname === "/baneado") return null;

  const copy = status.popup === "conflict" ? T.conflict : T.discordRejected;
  const close = () => {
    setStatus(null);
    // El then es necesario: supabase-js no envía la petición hasta que se espera.
    void createClient()
      .rpc("mark_patron_notice_seen")
      .then(() => {});
  };

  return (
    <PatreonWindow title={copy.title} onClose={close}>
      <p style={textStyle}>{copy.body}</p>
      <WriteToUs url={status.url} message={status.message} />
      <Actions>
        <button type="button" onClick={close} style={primaryStyle}>
          {T.understood}
        </button>
      </Actions>
    </PatreonWindow>
  );
}
