// El punto rojo y el contador de los avisos. El texto es lo que oye un lector de pantalla.
export function NoticeDot({ label, className = "ml-1.5 h-2 w-2 align-middle" }: { label: string; className?: string }) {
  return <span role="img" aria-label={label} className={`inline-block shrink-0 rounded-full bg-primary ${className}`} />;
}

export function CountBadge({ count, label }: { count: number; label: string }) {
  return (
    <span
      role="img"
      aria-label={label}
      className="ml-1.5 inline-flex h-5 min-w-5 items-center justify-center rounded-full bg-primary px-1.5 text-[10px] font-bold text-on-primary"
    >
      {count}
    </span>
  );
}
