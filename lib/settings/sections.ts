// Secciones de la pantalla de Ajustes del jugador (/ajustes), en el orden en que salen.
// Una sección apagada (`enabled: false`) no se dibuja: ni título ni caja vacía. Lo primero que se ve es la información
// de la cuenta (con el enlace de eliminarla al final de su tarjeta). El tema está en el menú del avatar y los estilos
// (skins y dorsos) en Taller > Estilos.
export type SettingsSectionId = "cuenta" | "bloqueados" | "ayuda";

export type SettingsSection = { id: SettingsSectionId; enabled: boolean };

export const SETTINGS_SECTIONS: SettingsSection[] = [
  { id: "cuenta", enabled: true },
  { id: "bloqueados", enabled: true },
  { id: "ayuda", enabled: true }, // botón a la página de Ayuda
];

export function visibleSections(sections: SettingsSection[] = SETTINGS_SECTIONS): SettingsSectionId[] {
  return sections.filter((s) => s.enabled).map((s) => s.id);
}
