// Mensaje de confirmación cuando el lote nuevo ya existe: nunca se fusionan
// lotes en silencio (ni en la edición individual ni en la de masa).
export type MergeInfo = { label: string; existingCount: number; movingCount: number };

export function mergeMessage({ label, existingCount, movingCount }: MergeInfo): string {
  const existing = `${existingCount} ${existingCount === 1 ? "código" : "códigos"}`;
  const moving = movingCount === 1 ? "este código pasa" : `estos ${movingCount} códigos pasan`;
  return `Ya existe un lote llamado "${label}" con ${existing}. Si continúas, ${moving} a ese lote y las estadísticas y el borrado los tratarán como uno solo.`;
}
