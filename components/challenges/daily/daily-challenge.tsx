"use client";

import { motion } from "framer-motion";
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { useWallet } from "@/components/providers/wallet-provider";
import { usePrefersReducedMotion } from "@/lib/hooks/use-prefers-reduced-motion";
import {
  dailyErrorCode,
  dailyErrorText,
  type DailyAnswerResult,
  type DailyClosed,
  type DailyInfo,
  type DailyQuestion,
  type DailyState,
} from "@/lib/challenges/daily/types";
import { answerDailyQuestion, getDailyRound, startDailyQuestion } from "./daily-api";
import { announceDailyPending } from "./daily-events";
import { FeedbackView, type Feedback } from "./feedback-view";
import { IntroView } from "./intro-view";
import { QuestionView } from "./question-view";
import { SummaryView } from "./summary-view";
import { announceWeeklyCheck } from "@/components/challenges/weekly/weekly-events";

type View =
  | { name: "loading" }
  | { name: "error"; message: string }
  | { name: "no_round" }
  | { name: "intro"; questionCount: number }
  | { name: "question"; question: DailyQuestion; deadline: number | null }
  | { name: "feedback"; feedback: Feedback }
  | { name: "summary"; state: DailyState };

// Cuántas veces se reintenta «se acabó el tiempo» si el reloj de este aparato iba un
// poco adelantado respecto al de la base (error tiempo_no_vencido).
const TIME_UP_RETRIES = 8;
const TIME_UP_RETRY_MS = 400;

function resultsFrom(state: DailyState): Record<number, boolean> {
  return Object.fromEntries((state.answered ?? []).map((a) => [a.position, a.is_correct]));
}

function feedbackFromClosed(day: string, total: number, closed: DailyClosed, coinsPaid: number): Feedback {
  return {
    day,
    position: closed.position,
    total,
    prompt: closed.prompt,
    options: closed.options,
    choice: null,
    correctIndex: closed.correct_index,
    isCorrect: false,
    timedOut: true,
    fact: closed.fact,
    // Si esta pregunta cerró la ronda, las monedas ya se pagaron: vienen en el estado.
    coinsEarned: closed.completed ? coinsPaid : 0,
    completed: closed.completed,
  };
}

// La pantalla del reto diario. TODO lo importante vive en la base: el reloj de cada
// pregunta, cuál es la respuesta correcta y las monedas. Aquí solo se muestra lo que
// la base entrega y se manda lo que el jugador elige.
export function DailyChallenge({ info }: { info: DailyInfo | null }) {
  const reduced = usePrefersReducedMotion();
  const wallet = useWallet();
  // El saldo se vuelve a pedir cuando cambia (ganar monedas). Va en una referencia
  // porque la función `refresh` del proveedor cambia cada vez que el saldo cambia: si
  // estuviera en las dependencias de `load`, cada recarga del saldo volvería a cargar
  // el reto, y así en círculo.
  const walletRefreshRef = useRef(wallet.refresh);
  useEffect(() => {
    walletRefreshRef.current = wallet.refresh;
  });
  const refreshWallet = useCallback(() => walletRefreshRef.current(), []);
  const [view, setView] = useState<View>({ name: "loading" });
  const [results, setResults] = useState<Record<number, boolean>>({});
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const answeringRef = useRef(false);
  const focusRef = useRef<HTMLDivElement>(null);
  const previousViewRef = useRef<View["name"]>("loading");
  // Alto mínimo de la tarjeta: el más alto que ha tenido en esta visita. Así, al pasar
  // de una pantalla a otra la página no se acorta de golpe y el navegador no te sube
  // solo hasta el banner (había que volver a bajar con el dedo, y eso cuesta tiempo).
  const [minHeight, setMinHeight] = useState(0);
  const questionRef = useRef<{ question: DailyQuestion } | null>(null);

  const showSummary = useCallback(
    (state: DailyState) => {
      setResults(resultsFrom(state));
      setView({ name: "summary", state });
      announceDailyPending(false);
      refreshWallet();
      // Completar el día 7 entrega la carta de la semana: si hay una entrega nueva, aparece la
      // animación de revelar.
      announceWeeklyCheck();
    },
    [refreshWallet],
  );

  // Pide la pregunta que toca (idempotente: si ya estaba abierta, devuelve la misma
  // con el tiempo que le queda).
  const begin = useCallback(async () => {
    setBusy(true);
    setNotice(null);
    const result = await startDailyQuestion();
    setBusy(false);
    if (result.error !== null) {
      setView({ name: "error", message: dailyErrorText(result.error) });
      return;
    }
    const data = result.data;
    if (data.status === "question") {
      questionRef.current = { question: data };
      setView({
        name: "question",
        question: data,
        deadline: data.seconds_total > 0 && data.seconds_left !== null ? Date.now() + data.seconds_left * 1000 : null,
      });
      return;
    }
    if (data.status === "expired") {
      setResults(resultsFrom(data.state));
      setView({
        name: "feedback",
        feedback: feedbackFromClosed(data.state.day, data.state.question_count ?? 0, data.closed, data.state.coins_awarded ?? 0),
      });
      announceDailyPending(!data.closed.completed);
      return;
    }
    if ("state" in data) {
      // La ronda ya estaba completa.
      showSummary(data.state);
      return;
    }
    setView({ name: "no_round" });
  }, [showSummary]);

  // Carga el estado de hoy y decide qué pantalla toca. Sirve para la primera carga,
  // para recargar y para ponerse al día si la base dice que algo cambió.
  const load = useCallback(async () => {
    setNotice(null);
    const result = await getDailyRound();
    if (result.error !== null) {
      setView({ name: "error", message: dailyErrorText(result.error) });
      return;
    }
    const state = result.data;
    setResults(resultsFrom(state));
    if (state.status === "no_round") {
      setView({ name: "no_round" });
      announceDailyPending(false);
    } else if (state.status === "completed") {
      showSummary(state);
    } else if (state.status === "not_started") {
      setView({ name: "intro", questionCount: state.question_count ?? 0 });
      announceDailyPending(true);
    } else if (state.current_started) {
      announceDailyPending(true);
      await begin();
    } else {
      const last = (state.answered ?? []).at(-1);
      announceDailyPending(true);
      if (!last) {
        setView({ name: "intro", questionCount: state.question_count ?? 0 });
      } else {
        // Recargó en la pantalla del dato curioso: se muestra la última respondida.
        setView({
          name: "feedback",
          feedback: {
            day: state.day,
            position: last.position,
            total: state.question_count ?? 0,
            prompt: last.prompt,
            options: last.options,
            choice: last.choice,
            correctIndex: last.correct_index,
            isCorrect: last.is_correct,
            timedOut: last.timed_out,
            fact: last.fact,
            coinsEarned: null,
            completed: false,
          },
        });
      }
    }
  }, [begin, showSummary]);

  useEffect(() => {
    void load();
  }, [load]);

  // Al cambiar de pantalla, el foco va al título nuevo (lector de pantalla y teclado).
  const viewName = view.name;
  const viewPosition = view.name === "question" ? view.question.position : view.name === "feedback" ? view.feedback.position : 0;
  useEffect(() => {
    if (viewName === "loading") return;
    const target = focusRef.current?.querySelector<HTMLElement>("[tabindex='-1']");
    target?.focus({ preventScroll: true });
  }, [viewName, viewPosition]);

  useLayoutEffect(() => {
    const card = focusRef.current;
    if (!card) return;
    const height = card.offsetHeight;
    setMinHeight((current) => (height > current ? height : current));
  }, [viewName, viewPosition]);

  // Al pasar de la entrada a la primera pregunta, la tarjeta sube hasta quedar
  // completa en pantalla (el banner de arriba puede dejarla a medias). Después, nada
  // mueve la página: de pregunta en pregunta te quedas donde estás.
  useEffect(() => {
    const previous = previousViewRef.current;
    previousViewRef.current = viewName;
    if (previous === "intro" && viewName === "question") {
      focusRef.current?.scrollIntoView({ block: "start", behavior: reduced ? "auto" : "smooth" });
    }
  }, [viewName, reduced]);

  const applyAnswer = useCallback(
    (question: DailyQuestion, choice: number | null, outcome: DailyAnswerResult) => {
      setResults((current) => ({ ...current, [question.position]: outcome.is_correct }));
      setView({
        name: "feedback",
        feedback: {
          day: question.day,
          position: question.position,
          total: question.total,
          prompt: question.prompt,
          options: question.options,
          choice: outcome.timed_out ? null : choice,
          correctIndex: outcome.correct_index,
          isCorrect: outcome.is_correct,
          timedOut: outcome.timed_out,
          fact: outcome.fact,
          coinsEarned: outcome.coins_earned,
          completed: outcome.completed,
          perfect: outcome.perfect,
        },
      });
      announceDailyPending(!outcome.completed);
      // El saldo del encabezado NO se actualiza aquí aunque la base ya haya pagado al
      // completar la ronda: sube al abrir el resultado (showSummary), para que las
      // monedas lleguen en ese momento y no antes.
    },
    [],
  );

  const handleAnswerError = useCallback(
    async (error: string) => {
      const code = dailyErrorCode(error);
      // La base dice que esa ya no es la pregunta actual (otra pestaña, otro aparato):
      // se pone la pantalla al día con lo que la base tiene.
      if (code === "pregunta_no_actual" || code === "ronda_completada" || code === "sin_intento") {
        await load();
        setNotice(dailyErrorText(error));
        return;
      }
      setView({ name: "error", message: dailyErrorText(error) });
    },
    [load],
  );

  const choose = useCallback(
    async (index: number) => {
      const question = questionRef.current?.question;
      if (!question || answeringRef.current) return;
      answeringRef.current = true;
      setBusy(true);
      const result = await answerDailyQuestion(question.position, index);
      answeringRef.current = false;
      setBusy(false);
      if (result.error !== null) {
        await handleAnswerError(result.error);
        return;
      }
      applyAnswer(question, index, result.data);
    },
    [applyAnswer, handleAnswerError],
  );

  const timeUp = useCallback(async () => {
    const question = questionRef.current?.question;
    if (!question || answeringRef.current) return;
    answeringRef.current = true;
    setBusy(true);
    for (let attempt = 0; attempt <= TIME_UP_RETRIES; attempt++) {
      const result = await answerDailyQuestion(question.position, null);
      if (result.error === null) {
        answeringRef.current = false;
        setBusy(false);
        applyAnswer(question, null, result.data);
        return;
      }
      if (dailyErrorCode(result.error) !== "tiempo_no_vencido" || attempt === TIME_UP_RETRIES) {
        answeringRef.current = false;
        setBusy(false);
        await handleAnswerError(result.error);
        return;
      }
      await new Promise((resolve) => setTimeout(resolve, TIME_UP_RETRY_MS));
    }
  }, [applyAnswer, handleAnswerError]);

  const next = useCallback(async () => {
    if (view.name !== "feedback") return;
    if (view.feedback.completed) {
      setBusy(true);
      const result = await getDailyRound();
      setBusy(false);
      if (result.error !== null) {
        setView({ name: "error", message: dailyErrorText(result.error) });
        return;
      }
      showSummary(result.data);
      return;
    }
    await begin();
  }, [begin, showSummary, view]);

  const key =
    view.name === "question"
      ? `q${view.question.position}`
      : view.name === "feedback"
        ? `f${view.feedback.position}`
        : view.name;

  return (
    <div
      ref={focusRef}
      aria-busy={view.name === "loading"}
      style={minHeight > 0 ? { minHeight } : undefined}
      className="mx-auto w-full max-w-2xl scroll-mt-3 rounded-2xl border border-line bg-surface p-4 sm:p-6"
    >
      {notice && (
        <p role="status" className="mb-4 rounded-lg bg-highlight/30 px-3 py-2 text-sm font-semibold text-fg">
          {notice}
        </p>
      )}
      {/* Sin animación de salida a propósito: la pantalla nueva entra en el mismo sitio y la página no se acorta ni se mueve entre una pregunta y otra. */}
      <motion.div
        key={key}
        initial={reduced ? false : { opacity: 0, y: 8 }}
        animate={{ opacity: 1, y: 0 }}
        transition={reduced ? { duration: 0 } : { duration: 0.18, ease: "easeOut" }}
      >
          {view.name === "loading" && (
            <div className="flex flex-col gap-4" role="status" aria-label="Cargando el reto de hoy">
              <div className="h-6 w-1/2 rounded bg-line motion-safe:animate-pulse" />
              <div className="h-24 rounded-xl bg-line motion-safe:animate-pulse" />
              <div className="h-12 rounded-xl bg-line motion-safe:animate-pulse" />
            </div>
          )}
          {view.name === "error" && (
            <div className="flex flex-col items-start gap-4" role="alert">
              <p className="text-base font-semibold text-danger">{view.message}</p>
              <button
                type="button"
                onClick={() => {
                  setView({ name: "loading" });
                  void load();
                }}
                className="min-h-12 touch-manipulation rounded-xl bg-primary px-6 text-base font-black uppercase text-on-primary"
              >
                Intentar de nuevo
              </button>
            </div>
          )}
          {view.name === "no_round" && (
            <section aria-labelledby="sin-reto" className="flex flex-col gap-2 py-4 text-center">
              <h2 id="sin-reto" tabIndex={-1} className="text-2xl outline-none">
                Hoy no hay reto
              </h2>
              <p className="text-base text-muted">
                Todavía no tenemos preguntas listas para hoy. Vuelve mañana y lo encuentras aquí.
              </p>
            </section>
          )}
          {view.name === "intro" && (
            <IntroView questionCount={view.questionCount} info={info} busy={busy} onStart={() => void begin()} />
          )}
          {view.name === "question" && (
            <QuestionView
              question={view.question}
              deadline={view.deadline}
              results={results}
              busy={busy}
              onChoose={(index) => void choose(index)}
              onTimeUp={() => void timeUp()}
            />
          )}
          {view.name === "feedback" && (
            <FeedbackView feedback={view.feedback} results={results} busy={busy} onNext={() => void next()} />
          )}
          {view.name === "summary" && <SummaryView state={view.state} />}
      </motion.div>
    </div>
  );
}
