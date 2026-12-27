"use client";

import { createContext, useContext, type ReactNode } from "react";

// La imagen base del sobre (/admin/sitio/ajustes), leída una sola vez por el layout raíz. La usa usePackImage.
const PackBaseImageContext = createContext<string | null>(null);

export function PackBaseImageProvider({ value, children }: { value: string | null; children: ReactNode }) {
  return <PackBaseImageContext.Provider value={value}>{children}</PackBaseImageContext.Provider>;
}

export function usePackBaseImage() {
  return useContext(PackBaseImageContext);
}
