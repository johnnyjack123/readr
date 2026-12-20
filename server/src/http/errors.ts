/**
 * An error that maps directly to an API error response
 * `{ "error": code, "message": message }` with the given HTTP status (SYNC.md §7).
 */
export class ApiError extends Error {
  /** HTTP status code sent to the client. */
  readonly statusCode: number;
  /** Stable machine-readable error code, e.g. `hash_mismatch`. */
  readonly code: string;

  /**
   * @param statusCode - HTTP status code.
   * @param code - Stable snake_case error code clients can switch on.
   * @param message - Human readable explanation (English; the app localises by code).
   */
  constructor(statusCode: number, code: string, message: string) {
    super(message);
    this.name = 'ApiError';
    this.statusCode = statusCode;
    this.code = code;
  }
}

/**
 * Shape of every error body the API returns.
 */
export interface ErrorBody {
  /** Stable error code. */
  error: string;
  /** Human readable message. */
  message: string;
}

interface FastifyLikeError {
  statusCode?: number;
  code?: string;
  message?: string;
  validation?: unknown;
}

/**
 * Converts any thrown value into an HTTP status and error body.
 *
 * Framework errors (validation, body too large, rate limit) are mapped to stable codes;
 * unknown errors become a generic 500 so internals never leak to clients.
 *
 * @param error - The thrown value.
 * @returns Status code and response body; `internal` is true for unexpected errors that
 *   should be logged.
 */
export function toErrorResponse(error: unknown): { status: number; body: ErrorBody; internal: boolean } {
  if (error instanceof ApiError) {
    return { status: error.statusCode, body: { error: error.code, message: error.message }, internal: false };
  }
  const e = (typeof error === 'object' && error !== null ? error : {}) as FastifyLikeError;
  if (e.validation) {
    return { status: 400, body: { error: 'invalid_request', message: e.message ?? 'Invalid request' }, internal: false };
  }
  const status = typeof e.statusCode === 'number' ? e.statusCode : 500;
  if (status === 413 || e.code === 'FST_ERR_CTP_BODY_TOO_LARGE') {
    return { status: 413, body: { error: 'too_large', message: 'Request body is too large' }, internal: false };
  }
  if (status === 429) {
    return { status: 429, body: { error: 'rate_limited', message: e.message ?? 'Too many requests' }, internal: false };
  }
  if (status === 415) {
    return { status: 415, body: { error: 'unsupported_media_type', message: e.message ?? 'Unsupported media type' }, internal: false };
  }
  if (status >= 400 && status < 500) {
    return { status, body: { error: 'invalid_request', message: e.message ?? 'Invalid request' }, internal: false };
  }
  return { status: 500, body: { error: 'internal', message: 'Internal server error' }, internal: true };
}
