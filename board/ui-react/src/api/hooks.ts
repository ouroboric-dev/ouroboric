import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { CreateBody, UpdateBody } from "./client";
import { getApi, isSignInNeeded, storePendingAction } from "./client";
import type { Issue } from "../model/types";

export const ISSUES_QUERY_KEY = ["issues"] as const;

export function useIssues() {
  return useQuery<Issue[]>({
    queryKey: ISSUES_QUERY_KEY,
    queryFn: () => getApi().list(),
  });
}

/** List first via the shared `["issues"]` query; only when the id is
 * absent from a successful list does a single `show` fetch run
 * (cached under its own key, so it is not repeated). */
export function useIssue(id: string | undefined) {
  const listQuery = useQuery<Issue[]>({
    queryKey: ISSUES_QUERY_KEY,
    queryFn: () => getApi().list(),
    enabled: Boolean(id),
  });
  const inList = listQuery.isSuccess ? listQuery.data?.find((issue) => issue.id === id) : undefined;
  const showQuery = useQuery<Issue | null>({
    queryKey: ["issue", id],
    // `null`, not `undefined`: React Query does not mark an
    // `undefined` result as a successful fetch.
    queryFn: async () => (await getApi().show(id!)) ?? null,
    // Once-only, like the vanilla guard: never refetch on focus or
    // remount; writes invalidate this key explicitly (see
    // useWriteMutation).
    staleTime: Infinity,
    enabled: Boolean(id) && listQuery.isSuccess && inList === undefined,
  });

  if (inList !== undefined) {
    return { ...listQuery, data: inList, isSuccess: true, isPending: false, isLoading: false };
  }
  if (showQuery.isSuccess) {
    return { ...showQuery, data: showQuery.data ?? undefined };
  }
  return { ...showQuery, isPending: showQuery.isPending || listQuery.isPending || listQuery.isFetching };
}

function useWriteMutation<TVars, TEnqueue>(opts: {
  mutationFn: (vars: TVars) => Promise<unknown>;
  enqueue: (vars: TVars) => TEnqueue;
}) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: opts.mutationFn,
    onSuccess: (data, vars) => {
      queryClient.invalidateQueries({ queryKey: ISSUES_QUERY_KEY });
      // Update/close carry the id in the variables; create only has
      // one in the response (if it carries one). Invalidate the
      // show cache too, or an issue known only via the show fallback
      // keeps stale data.
      const id =
        (vars as { id?: unknown } | undefined)?.id ??
        (data != null && typeof data === "object" ? (data as { id?: unknown }).id : undefined);
      if (typeof id === "string" && id) {
        queryClient.invalidateQueries({ queryKey: ["issue", id] });
      }
    },
    onError: (error, vars) => {
      if (isSignInNeeded(error)) {
        storePendingAction(getApi().pendingStorage, opts.enqueue(vars) as never);
        // Let the page-level pending banner re-read the queue.
        globalThis.dispatchEvent?.(new CustomEvent("board:pending-changed"));
      }
    },
  });
}

export function useCreateIssue() {
  return useWriteMutation<CreateBody, { kind: "create"; body: CreateBody }>({
    mutationFn: (body) => getApi().create(body),
    enqueue: (body) => ({ kind: "create", body }),
  });
}

export function useUpdateIssue() {
  return useWriteMutation<{ id: string; body: UpdateBody }, { kind: "update"; id: string; body: UpdateBody }>({
    mutationFn: ({ id, body }) => getApi().update(id, body),
    enqueue: ({ id, body }) => ({ kind: "update", id, body }),
  });
}

export function useCloseIssue() {
  return useWriteMutation<{ id: string; reason?: string }, { kind: "close"; id: string; body: Record<string, unknown> }>({
    mutationFn: ({ id, reason }) => getApi().close(id, reason),
    enqueue: ({ id, reason }) => ({ kind: "close", id, body: reason === undefined ? {} : { reason } }),
  });
}
