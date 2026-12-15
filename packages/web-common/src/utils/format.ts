import type { ProblemDetails } from "@ciallo-admin/api-client";

export function formatProblemMessage(problem: ProblemDetails | null | undefined): string {
  if (!problem) return "Unexpected error";
  if (problem.trace_id) {
    return `${problem.detail} (trace: ${problem.trace_id})`;
  }
  return problem.detail;
}

export function formatTimestamp(ms: string | number): string {
  const num = typeof ms === "string" ? Number(ms) : ms;
  if (!Number.isFinite(num) || num <= 0) return "-";
  return new Date(num).toLocaleString();
}
