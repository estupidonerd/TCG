import Link from "next/link";
import { FeedbackForm } from "@/components/feedback/feedback-form";
import { TourButton } from "@/components/tour/tour-button";
import { HELP_TEXTS } from "@/lib/help/texts";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Ayuda" };

const card = "rounded-xl border border-line bg-surface p-4 sm:p-5";
const link = "font-normal text-accent underline underline-offset-4";

export default async function AyudaPage() {
  const supabase = await createClient();
  // Aparte de todo: si la migración no está en este proyecto, la pantalla sale igual, sin correo ni PDF.
  const { data } = await supabase.from("game_settings").select("contact_email, guide_pdf_url").eq("id", true).maybeSingle();
  const settings = data as { contact_email: string | null; guide_pdf_url: string | null } | null;
  const email = settings?.contact_email ?? null;
  const pdf = settings?.guide_pdf_url ?? null;
  const T = HELP_TEXTS;

  const contactLink = email && (
    <a href={`mailto:${email}`} className={`${link} break-all`}>
      {email}
    </a>
  );

  return (
    <main className="min-h-svh px-4 py-8 sm:px-6">
      <div className="mx-auto flex max-w-2xl flex-col gap-6">
        {/* Con un mat equipado, una sola caja envuelve el título y su texto (clase mat-header). */}
        <div className="mat-header flex flex-col gap-2">
          <h1 className="text-3xl sm:text-4xl">{T.title}</h1>
          <p className="text-sm text-fg/70">{T.intro}</p>
        </div>

        <section aria-labelledby="ayuda-jugar" className={`${card} flex flex-col gap-3`}>
          <h2 id="ayuda-jugar" className="text-lg">
            {T.howToPlay.title}
          </h2>
          {T.howToPlay.paragraphs.map((text) => (
            <p key={text} className="text-sm text-fg/80">
              {text}
            </p>
          ))}
          <TourButton />
          {pdf && (
            // ?download fuerza la descarga (el enlace va a otro dominio y el atributo download no bastaría).
            <a
              href={`${pdf}?download=${T.howToPlay.downloadName}`}
              className="self-start rounded-full bg-primary px-5 py-3 text-sm font-bold text-on-primary transition-opacity hover:opacity-90"
            >
              {T.howToPlay.download}
            </a>
          )}
        </section>

        <section aria-labelledby="ayuda-preguntas" className={`${card} flex flex-col gap-2`}>
          <h2 id="ayuda-preguntas" className="text-lg">
            {T.faqTitle}
          </h2>
          <ul className="flex flex-col divide-y divide-line">
            {T.faq.map((item) => (
              <li key={item.question}>
                <details className="group">
                  <summary className="flex cursor-pointer touch-manipulation list-none items-center justify-between gap-3 py-3 text-sm font-bold text-fg [&::-webkit-details-marker]:hidden">
                    {item.question}
                    <span aria-hidden="true" className="shrink-0 text-lg leading-none text-accent group-open:hidden">
                      +
                    </span>
                    <span aria-hidden="true" className="hidden shrink-0 text-lg leading-none text-accent group-open:inline">
                      −
                    </span>
                  </summary>
                  <div className="flex flex-col items-start gap-2 pb-3 text-sm text-fg/80">
                    <p>{item.answer}</p>
                    {"withContact" in item && contactLink}
                    {"link" in item && item.link && (
                      <Link href={item.link.href} className={link}>
                        {item.link.label}
                      </Link>
                    )}
                  </div>
                </details>
              </li>
            ))}
          </ul>
        </section>

        <section id="reportar" aria-labelledby="ayuda-reportar" className={`${card} flex flex-col gap-4`}>
          <h2 id="ayuda-reportar" className="text-lg">
            {T.report.title}
          </h2>
          <FeedbackForm />
        </section>

        <section aria-labelledby="ayuda-legal" className={`${card} flex flex-col items-start gap-3`}>
          <h2 id="ayuda-legal" className="text-lg">
            {T.legal.title}
          </h2>
          {/* Enlaces normales (carga completa), como en el pie. */}
          <a href="/privacidad" className={`${link} text-sm`}>
            {T.legal.privacy}
          </a>
          <a href="/terminos" className={`${link} text-sm`}>
            {T.legal.terms}
          </a>
          {contactLink && (
            <p className="text-sm text-fg/80">
              {T.legal.contact}: {contactLink}
            </p>
          )}
        </section>
      </div>
    </main>
  );
}
