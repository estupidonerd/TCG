import Link from "next/link";
import type { User } from "@supabase/supabase-js";
import { emailOfUser, providerLabel, providersOfUser } from "@/lib/auth/providers";
import { formatColombiaDay } from "@/lib/utils/colombia-time";

// "Tu cuenta": solo para el dueño. Se arma con la sesión de quien está viendo
// la página, así que nunca puede mostrar datos de otro jugador. Sirve para
// saber con qué correo y qué método se registró (si cambias de dispositivo y
// entras con otro método, se crea una cuenta nueva y vacía).
export function AccountCard({ user }: { user: User }) {
  const email = emailOfUser(user);
  const providers = providersOfUser(user);

  return (
    <section
      aria-labelledby="tu-cuenta"
      className="flex flex-col gap-4 rounded-xl border border-marca-noche/10 bg-white p-4 shadow-sm sm:p-5"
    >
      <h2 id="tu-cuenta" className="text-xl">
        Tu cuenta
      </h2>

      <dl className="grid gap-4 sm:grid-cols-[auto_1fr] sm:gap-x-6">
        <div className="flex flex-col gap-1 sm:contents">
          <dt className="text-xs font-bold uppercase tracking-wide text-marca-noche/60">Correo</dt>
          <dd className="min-w-0 break-words text-sm text-marca-noche">
            {email ?? (
              <span className="text-marca-noche/70">Este método de acceso no compartió un correo</span>
            )}
          </dd>
        </div>

        <div className="flex flex-col gap-1 sm:contents">
          <dt className="text-xs font-bold uppercase tracking-wide text-marca-noche/60">
            {providers.length > 1 ? "Métodos de acceso" : "Método de acceso"}
          </dt>
          <dd className="flex flex-wrap gap-2">
            {providers.length > 0 ? (
              providers.map((provider) => (
                <span
                  key={provider}
                  className="rounded-full bg-marca-violeta/10 px-3 py-1 text-xs font-bold text-marca-violeta"
                >
                  {providerLabel(provider)}
                </span>
              ))
            ) : (
              <span className="text-sm text-marca-noche/70">No disponible</span>
            )}
          </dd>
        </div>

        <div className="flex flex-col gap-1 sm:contents">
          <dt className="text-xs font-bold uppercase tracking-wide text-marca-noche/60">
            Cuenta creada
          </dt>
          <dd className="text-sm text-marca-noche">{formatColombiaDay(user.created_at)}</dd>
        </div>
      </dl>

      <p className="rounded-lg bg-marca-claro px-3 py-2 text-sm text-marca-noche/80">
        Si cambias de dispositivo, entra con este mismo método para ver tus cartas.
      </p>

      <Link
        href="/cuenta/eliminar"
        className="self-start text-xs font-semibold text-marca-noche/40 hover:text-marca-rojo hover:underline"
      >
        Eliminar mi cuenta
      </Link>
    </section>
  );
}
