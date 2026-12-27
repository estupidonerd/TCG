import { createClient } from "@/lib/supabase/server";
import { getFramePreviewData } from "../frame-preview-data";
import { SetForm } from "../set-form";

export default async function NewSetPage() {
  const preview = await getFramePreviewData(await createClient());

  return (
    <div className="flex flex-col gap-4">
      <h1 className="text-2xl">Nueva expansión</h1>
      <SetForm preview={preview} />
    </div>
  );
}
