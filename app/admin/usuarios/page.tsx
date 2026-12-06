import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { listUsers, USERS_PAGE_SIZE, type AdminUsersPage } from "@/lib/admin/list-users";
import { UsersExplorer } from "./users-explorer";

export const metadata = { title: "Usuarios" };

export default async function AdminUsuariosPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; pagina?: string }>;
}) {
  // Repite el guard del layout: esta página lee correos con el cliente
  // service_role, y Next puede empezar a renderizarla en paralelo con el layout.
  await requireAdminOrRedirect();

  const { q = "", pagina = "1" } = await searchParams;
  const page = Math.max(1, Number.parseInt(pagina, 10) || 1);

  let result: AdminUsersPage | null = null;
  let errorMessage: string | null = null;
  try {
    result = await listUsers(q, page);
  } catch (err) {
    errorMessage = err instanceof Error ? err.message : "Error inesperado.";
  }

  if (!result) {
    return (
      <div className="flex flex-col gap-4">
        <h1 className="text-2xl">Usuarios</h1>
        <p className="rounded border border-marca-rojo/40 bg-marca-rojo/10 px-3 py-2 text-sm text-marca-rojo">
          No se pudo leer la lista de usuarios ({errorMessage}). ¿Ya corriste la migración
          20260927000000_admin_list_users.sql en este proyecto?
        </p>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Usuarios</h1>
      <UsersExplorer
        // La key reinicia el estado local (baneos hechos en la página anterior).
        key={`${q}|${page}`}
        users={result.users}
        total={result.total}
        page={page}
        pageSize={USERS_PAGE_SIZE}
        query={q}
      />
    </div>
  );
}
