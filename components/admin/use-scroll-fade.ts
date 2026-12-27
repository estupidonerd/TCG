"use client";

import { useCallback, useEffect, useState, type RefObject } from "react";

export type ScrollFade = "none" | "left" | "right" | "both";

// En qué bordes de un renglón que se desliza queda algo por ver. Se vuelve a medir al deslizar y al cambiar de tamaño.
export function useScrollFade(ref: RefObject<HTMLElement | null>): ScrollFade {
  const [fade, setFade] = useState<ScrollFade>("none");

  const update = useCallback(() => {
    const element = ref.current;
    if (!element) return;
    const left = element.scrollLeft > 1;
    const right = element.scrollLeft + element.clientWidth < element.scrollWidth - 1;
    setFade(left && right ? "both" : left ? "left" : right ? "right" : "none");
  }, [ref]);

  useEffect(update);
  useEffect(() => {
    const element = ref.current;
    if (!element) return;
    element.addEventListener("scroll", update, { passive: true });
    const observer = typeof ResizeObserver !== "undefined" ? new ResizeObserver(update) : null;
    observer?.observe(element);
    document.fonts?.ready.then(update).catch(() => {});
    return () => {
      element.removeEventListener("scroll", update);
      observer?.disconnect();
    };
  }, [ref, update]);

  return fade;
}
