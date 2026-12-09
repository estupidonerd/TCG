import { RetosTabs } from "./retos-tabs";

export const metadata = { title: "Retos" };

export default function RetosLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex flex-col gap-6">
      <h1 className="text-2xl">Retos</h1>
      <RetosTabs />
      {children}
    </div>
  );
}
