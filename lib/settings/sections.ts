// Secciones de la pantalla de Ajustes del jugador (/ajustes), en el orden en que salen.
// Una sección apagada (`enabled: false`) no se dibuja: ni título ni caja vacía. «Apariencia»
// (1.7.B) es el tema claro u oscuro. «Personalizar» (2.10) está encendida, pero
// la página solo la dibuja si el jugador tiene algún cosmético que elegir. Lo primero que se ve es la información de la cuenta (con el enlace de eliminarla al final de
// su tarjeta).
export type SettingsSectionId = "bloqueados" | "apariencia" | "personalizar" | "cuenta";

export type SettingsSection = { id: SettingsSectionId; enabled: boolean };

export const SETTINGS_SECTIONS: SettingsSection[] = [
  { id: "cuenta", enabled: true },
  { id: "bloqueados", enabled: true },
  { id: "apariencia", enabled: true }, // 1.7.B: Claro, Oscuro o Automático
  { id: "personalizar", enabled: true }, // 2.10 (la página la oculta si el jugador no tiene ningún cosmético)
];

export function visibleSections(sections: SettingsSection[] = SETTINGS_SECTIONS): SettingsSectionId[] {
  return sections.filter((s) => s.enabled).map((s) => s.id);
}
