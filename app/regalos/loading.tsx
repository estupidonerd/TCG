import { Skeleton } from "@/components/ui/skeleton";

export default function LoadingRegalos() {
  return (
    <main className="mx-auto flex min-h-svh max-w-2xl flex-col gap-4 px-4 py-8 sm:px-6">
      <Skeleton className="h-9 w-40" />
      <div className="grid grid-cols-2 gap-4">
        <Skeleton className="h-64 rounded-2xl" />
        <Skeleton className="h-64 rounded-2xl" />
      </div>
    </main>
  );
}
