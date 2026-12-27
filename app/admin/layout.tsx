import { requireAdminOrRedirect } from "@/lib/admin/require-admin";
import { AdminNav } from "@/components/admin/admin-nav";
import { AdminSectionTabs } from "@/components/admin/admin-section-tabs";
import { AccessBanner } from "@/components/admin/access-banner";
import { SeasonWarnings } from "@/components/admin/season-warnings";
import { PatreonBar } from "@/components/admin/patreon-bar";

export default async function AdminLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  // Sin sesión -> /login. Con sesión pero sin is_admin -> /.
  await requireAdminOrRedirect();

  return (
    <div data-no-mat className="min-h-svh bg-marca-claro">
      <AccessBanner />
      <SeasonWarnings />
      <PatreonBar />
      <AdminNav />
      <div className="mx-auto max-w-5xl px-4 pb-6 pt-2">
        <AdminSectionTabs />
        {children}
      </div>
    </div>
  );
}
