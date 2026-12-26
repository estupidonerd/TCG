// Avatar redondo de un jugador: su foto (avatar_url del perfil público) o, si no tiene o no
// carga, la inicial de su nombre sobre el violeta de la marca.
export function Avatar({ url, name, size = 40 }: { url: string | null | undefined; name: string; size?: number }) {
  const initial = (name.trim().charAt(0) || "?").toUpperCase();
  return (
    <span
      className="flex shrink-0 items-center justify-center overflow-hidden rounded-full bg-accent-solid text-sm font-bold text-on-primary"
      style={{ width: size, height: size }}
    >
      {url ? (
        // eslint-disable-next-line @next/next/no-img-element -- avatar remoto (Google), sin necesidad de next/image
        <img src={url} alt="" referrerPolicy="no-referrer" className="h-full w-full object-cover" />
      ) : (
        <span aria-hidden="true">{initial}</span>
      )}
    </span>
  );
}
