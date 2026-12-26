"use client";

import { useId, useState } from "react";
import { REPORT_NOTE_MAX, dailyErrorText } from "@/lib/challenges/daily/types";
import { reportDailyQuestion } from "./daily-api";

// «Reportar pregunta»: avisa al equipo que una pregunta está mal o es confusa. Solo
// se puede reportar una pregunta ya respondida (lo valida la base) y reportar dos
// veces la misma no la duplica.
export function ReportQuestion({ day, position }: { day: string; position: number }) {
  const noteId = useId();
  const [open, setOpen] = useState(false);
  const [note, setNote] = useState("");
  const [state, setState] = useState<"idle" | "sending" | "done" | "already">("idle");
  const [error, setError] = useState<string | null>(null);

  async function send() {
    setState("sending");
    setError(null);
    const result = await reportDailyQuestion(day, position, note.trim() === "" ? null : note.trim());
    if (result.error !== null) {
      setError(dailyErrorText(result.error));
      setState("idle");
      return;
    }
    setState(result.data.already ? "already" : "done");
  }

  if (state === "done" || state === "already") {
    return (
      <p role="status" className="text-sm text-muted">
        {state === "already" ? "Ya habías reportado esta pregunta." : "Gracias, la revisaremos."}
      </p>
    );
  }

  if (!open) {
    return (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="min-h-11 touch-manipulation self-start text-sm font-semibold text-muted underline underline-offset-2 hover:text-fg"
      >
        Reportar pregunta
      </button>
    );
  }

  return (
    <div className="flex flex-col gap-2 rounded-xl border border-line bg-page p-3">
      <label htmlFor={noteId} className="text-sm font-semibold text-fg">
        ¿Qué está mal? <span className="font-normal text-muted">(opcional)</span>
      </label>
      <textarea
        id={noteId}
        value={note}
        onChange={(event) => setNote(event.target.value.slice(0, REPORT_NOTE_MAX))}
        rows={3}
        maxLength={REPORT_NOTE_MAX}
        className="w-full resize-none rounded-lg border border-line-strong bg-surface px-3 py-2 text-base text-fg focus-visible:outline-2 focus-visible:outline-accent"
      />
      <p className="text-xs text-muted">
        {note.length}/{REPORT_NOTE_MAX}
      </p>
      {error && (
        <p role="alert" className="text-sm font-semibold text-danger">
          {error}
        </p>
      )}
      <div className="flex gap-2">
        <button
          type="button"
          onClick={send}
          disabled={state === "sending"}
          className="min-h-11 touch-manipulation rounded-lg bg-accent-solid px-4 text-sm font-bold text-on-primary disabled:opacity-60"
        >
          {state === "sending" ? "Enviando…" : "Enviar reporte"}
        </button>
        <button
          type="button"
          onClick={() => setOpen(false)}
          className="min-h-11 touch-manipulation rounded-lg px-3 text-sm font-semibold text-muted hover:text-fg"
        >
          Cancelar
        </button>
      </div>
    </div>
  );
}
