import { ADMIN } from "@/lib/admin/routes";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { loadBaseCardOptions, loadExistingSlugs } from "@/lib/supabase/base-cards";
import { BulkUpload } from "./bulk-upload";

// Protegida como el resto del admin: app/admin/layout.tsx exige sesión de admin, y cada acción repite requireAdmin().
export default async function BulkUploadPage() {
  const supabase = await createClient();
  const [{ data: sets }, { data: genres }, { data: traits }, baseCards, existingSlugs] = await Promise.all([
    supabase.from("card_sets").select("id, name").order("name"),
    supabase.from("genres").select("id, name").order("sort_order"),
    supabase.from("traits").select("id, name").order("sort_order"),
    loadBaseCardOptions(supabase),
    loadExistingSlugs(supabase),
  ]);

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <h1 className="text-2xl">Subir varias cartas</h1>
        <Link href={ADMIN.cartas} className="text-sm font-semibold text-marca-violeta hover:underline">
          Volver a Cartas
        </Link>
      </div>
      <BulkUpload
        sets={(sets as { id: string; name: string }[] | null) ?? []}
        genres={(genres as { id: string; name: string }[] | null) ?? []}
        traits={(traits as { id: string; name: string }[] | null) ?? []}
        baseCards={baseCards}
        existingSlugs={existingSlugs}
      />
    </div>
  );
}
