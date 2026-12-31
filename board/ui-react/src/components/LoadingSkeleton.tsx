/** Shared loading state: text for screen readers plus pulse bars
 * that stand in for the rows about to appear. */
export function LoadingSkeleton({ label = "Loading issues…" }: { label?: string }) {
  return (
    <div className="mt-6" aria-busy="true">
      <p className="text-muted">{label}</p>
      <div aria-hidden="true" className="mt-4 space-y-2">
        {[0, 1, 2].map((row) => (
          <div key={row} className="h-16 animate-pulse rounded-md border border-border bg-surface" />
        ))}
      </div>
    </div>
  );
}
