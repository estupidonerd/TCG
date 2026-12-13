// Secciones de la pantalla de Ajustes del jugador (/ajustes), en el orden en que salen.
// Una sección apagada (`enabled: false`) no se dibuja: ni título ni caja vacía. «Apariencia»
// (1.7.B, modo oscuro) y «Personalizar» (2.10) ya tienen su sitio y se encienden aquí cuando
// existan. Lo primero que se ve es la información de la cuenta (con el enlace de eliminarla al final de
// su tarjeta).
export type SettingsSectionId = "bloqueados" | "apariencia" | "personalizar" | "cuenta";

export type SettingsSection = { id: SettingsSectionId; enabled: boolean };

export const SETTINGS_SECTIONS: SettingsSection[] = [
  { id: "cuenta", enabled: true },
  { id: "bloqueados", enabled: true },
  { id: "apariencia", enabled: false }, // 1.7.B
  { id: "personalizar", enabled: false }, // 2.10
];

export function visibleSections(sections: SettingsSection[] = SETTINGS_SECTIONS): SettingsSectionId[] {
  return sections.filter((s) => s.enabled).map((s) => s.id);
}
