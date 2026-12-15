import {
  createCialloClient,
  isCialloHttpError,
  isProblemDetails,
  type ApiResult,
  type CialloClient,
  type CialloOperations,
  type ClientOptions,
  type ErrorContext,
  type OpBody,
  type OpParams,
  type OpQuery,
  type OpResponse,
  type ProblemDetails,
  type RequestOptions,
} from "./generated/admin.client";

export {
  createCialloClient,
  isCialloHttpError,
  isProblemDetails,
  type ApiResult,
  type CialloClient,
  type CialloOperations,
  type ClientOptions,
  type ErrorContext,
  type OpBody,
  type OpParams,
  type OpQuery,
  type OpResponse,
  type ProblemDetails,
  type RequestOptions,
};

export * from "./generated/admin.client";

export interface AdminApiClientOptions {
  baseUrl?: string;
  getToken?: () => string | null | undefined;
  onUnauthorized?: () => void;
  onSafeAuthRequired?: (ctx: ErrorContext) => Promise<boolean>;
  onErrorMessage?: (message: string, ctx: ErrorContext) => void;
  fetch?: typeof globalThis.fetch;
}

/**
 * Creates a strictly-typed Ciallo Admin API client with:
 * - Automatic Bearer token injection (`getAuthToken`)
 * - Empty query parameter filtering (`filterQueryValue`)
 * - 403 `SAFE_AUTH_REQUIRED` single-replay flow (`shouldRetry`)
 * - Unified 401 unauthorized & global error notification hook (`onError`, honoring `meta.silent`)
 */
export function createAdminApiClient(
  opts: AdminApiClientOptions = {},
): CialloClient {
  return createCialloClient({
    baseUrl: opts.baseUrl ?? "",
    fetch: opts.fetch,
    getAuthToken: opts.getToken,
    filterQueryValue: (_key, value) => value !== "",
    maxRetries: 1,
    shouldRetry: async (ctx) => {
      if (
        ctx.status === 403 &&
        ctx.problem?.code === "SAFE_AUTH_REQUIRED" &&
        opts.onSafeAuthRequired
      ) {
        return opts.onSafeAuthRequired(ctx);
      }
      return false;
    },
    onError: (ctx) => {
      if (ctx.status === 401 && opts.onUnauthorized) {
        opts.onUnauthorized();
      }
      if (ctx.request.meta?.silent === true) {
        return;
      }
      const message =
        ctx.problem?.detail ??
        (ctx.error instanceof Error ? ctx.error.message : "Request failed");
      if (opts.onErrorMessage) {
        opts.onErrorMessage(message, ctx);
      }
    },
  });
}
