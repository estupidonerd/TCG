"use client";

import { useRef, useState, useTransition, type FormEvent } from "react";
import { FormField, fieldInputClass } from "@/components/admin/form-field";
import { ImageUploadField } from "@/components/admin/image-upload-field";
import { ErrorMessage, SubmitButton } from "@/components/admin/submit-button";
import { guidePdfSizeError } from "@/lib/help/pdf";
import { removeGuidePdf, updateContactEmail, uploadGuidePdf } from "./actions";

// Lo que usa la pantalla de Ayuda: el correo de contacto y el PDF de la guía del juego físico.
export function HelpSettingsForm({ initialEmail, pdfUrl }: { initialEmail: string; pdfUrl: string | null }) {
  const [email, setEmail] = useState(initialEmail);
  const [emailPending, startEmail] = useTransition();
  const [pdfPending, startPdf] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  // Cambia al subir o quitar, para vaciar el campo del archivo.
  const [fileKey, setFileKey] = useState(0);
  const file = useRef<File | null>(null);

  const run = (start: typeof startEmail, action: () => Promise<{ ok: true } | { error: string }>, done: string, after?: () => void) => {
    setError(null);
    setNotice(null);
    start(async () => {
      try {
        const result = await action();
        if ("error" in result) setError(result.error);
        else {
          setNotice(done);
          after?.();
        }
      } catch {
        setError("No se pudo guardar. Intenta de nuevo.");
      }
    });
  };

  const resetFile = () => {
    file.current = null;
    setFileKey((k) => k + 1);
  };

  const saveEmail = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    run(startEmail, () => updateContactEmail(email), "Correo guardado.");
  };

  const savePdf = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const chosen = file.current;
    if (!chosen) {
      setError("Elige un archivo PDF.");
      return;
    }
    // Se revisa aquí también: un envío de más de 4,5 MB lo corta el servidor sin explicar nada.
    const tooBig = guidePdfSizeError(chosen.size);
    if (tooBig) {
      setError(tooBig);
      return;
    }
    const formData = new FormData();
    formData.set("guide_pdf", chosen);
    run(startPdf, () => uploadGuidePdf(formData), "PDF guardado.", resetFile);
  };

  return (
    <section aria-labelledby="ajuste-ayuda-titulo" className="flex max-w-lg flex-col gap-4">
      <h2 id="ajuste-ayuda-titulo" className="text-xl">
        Ayuda
      </h2>
      <ErrorMessage message={error} />
      {notice && (
        <p role="status" className="rounded border border-marca-violeta/40 bg-marca-violeta/10 px-3 py-2 text-sm text-marca-violeta">
          {notice}
        </p>
      )}

      <form onSubmit={saveEmail} className="flex flex-col gap-3">
        <FormField label="Correo de contacto" hint="Se muestra en Ayuda. Usa el mismo de la política de privacidad.">
          <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} maxLength={200} className={fieldInputClass} />
        </FormField>
        <div>
          <SubmitButton pending={emailPending}>Guardar correo</SubmitButton>
        </div>
      </form>

      <form onSubmit={savePdf} className="flex flex-col gap-3">
        <ImageUploadField
          key={`${fileKey}-${pdfUrl ?? ""}`}
          label="PDF de la guía"
          name="guide_pdf"
          accept="application/pdf"
          isImage={false}
          initialPreviewUrl={pdfUrl}
          onFileChange={(chosen) => {
            file.current = chosen;
            setError(null);
          }}
          hint="Solo PDF, hasta 4 MB. Sin PDF, en Ayuda no sale el botón de descarga."
        />
        {pdfUrl && (
          <a href={pdfUrl} target="_blank" rel="noreferrer" className="self-start text-sm font-semibold text-marca-violeta underline underline-offset-4">
            Ver el PDF publicado
          </a>
        )}
        <div className="flex flex-wrap gap-2">
          <SubmitButton pending={pdfPending}>Subir PDF</SubmitButton>
          {pdfUrl && (
            <button
              type="button"
              disabled={pdfPending}
              onClick={() => run(startPdf, removeGuidePdf, "PDF quitado.", resetFile)}
              className="rounded border border-marca-noche/30 px-4 py-2 text-sm font-semibold text-marca-noche disabled:opacity-40"
            >
              Quitar PDF
            </button>
          )}
        </div>
      </form>
    </section>
  );
}
