"use client";

import { useEffect, useRef } from "react";
import { CoinAmount } from "@/components/coins/coin-amount";
import { POPUP_TEXT as T, leftoverLine, packsLine, type PlayerReward } from "@/lib/beta/reward";

// El popup del premio de cierre de la beta: una vez por cuenta. Las cifras salen de player_beta_reward().
export function BetaRewardPopup({
  reward,
  onPrimary,
  onTour,
  onClose,
}: {
  reward: PlayerReward;
  onPrimary: () => void;
  onTour: () => void;
  onClose: () => void;
}) {
  const primary = useRef<HTMLButtonElement>(null);
  const packs = packsLine(reward);
  const leftover = leftoverLine(reward);

  useEffect(() => {
    primary.current?.focus();
  }, []);

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-marca-noche/60 p-0 sm:items-center sm:p-4"
      onKeyDown={(event) => event.key === "Escape" && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="premio-beta-titulo"
        className="flex max-h-[92svh] w-full max-w-md flex-col gap-4 overflow-y-auto rounded-t-2xl bg-surface p-5 text-fg shadow-xl sm:rounded-2xl sm:p-6"
      >
        <h2 id="premio-beta-titulo" className="text-2xl leading-tight">
          {T.title}
        </h2>
        <p className="text-sm">{T.intro}</p>
        <ul className="flex list-disc flex-col gap-1.5 pl-5 text-sm">
          <li>
            <CoinAmount amount={reward.coins_granted} className="font-bold" /> {T.coinsAfter}
          </li>
          <li>{T.shield}</li>
          <li>{T.medal}</li>
        </ul>
        {packs && <p className="text-sm">{packs}</p>}
        {leftover && <p className="text-sm">{leftover}</p>}
        {reward.had_legendary && <p className="text-sm">{T.legendary}</p>}
        <p className="text-sm">{T.forge}</p>
        <div className="flex flex-col gap-2 pt-1">
          <button
            ref={primary}
            type="button"
            onClick={onPrimary}
            className="touch-manipulation rounded-xl bg-primary px-4 py-3 font-bold text-on-primary-soft transition-opacity hover:opacity-90"
          >
            {reward.packs_granted > 0 ? T.openPacks : T.go}
          </button>
          <button
            type="button"
            onClick={onTour}
            className="touch-manipulation rounded-xl border border-line-strong px-4 py-3 font-semibold text-fg transition-colors hover:border-accent hover:text-accent"
          >
            {T.tour}
          </button>
        </div>
      </div>
    </div>
  );
}
