// Tipos compartidos entre las Server Actions de /admin/arcade/podcast y sus pantallas.
import type { RowError } from "./import-parse";

export type ImportSummaryItem = {
  label: string;
  value: number;
  // «bad» = filas que no se guardan; «good» = lo que sí.
  tone?: "good" | "bad";
};

export type ImportReview =
  | {
      ok: true;
      // false = vista previa (no se guardó nada); true = ya se aplicó.
      applied: boolean;
      rowCount: number; // filas de datos que traía el archivo
      summary: ImportSummaryItem[];
      // Cuántas filas se guardan (o se guardaron): nuevas + actualizadas.
      writable: number;
      errors: RowError[];
      // Avisos que no impiden guardar la fila (por ejemplo, dos obras del mismo episodio con
      // fechas distintas).
      warnings: RowError[];
      ignoredColumns: string[];
      note: string | null;
    }
  | { ok: false; error: string };

export type PodcastStats = {
  episodes: number;
  with_different_host_scores: number;
  with_genre: number;
  active_quotes_juan: number;
  active_quotes_diego: number;
};

export type SimpleResult = { ok: true } | { ok: false; error: string };
