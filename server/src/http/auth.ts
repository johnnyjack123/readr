import type { FastifyReply, FastifyRequest } from 'fastify';
import type { TokenService } from '../auth/tokens.js';
import type { Session, User, UserStore } from '../auth/userStore.js';
import { ApiError } from './errors.js';

/** The authenticated principal of a request. */
export interface AuthContext {
  /** The user. */
  user: User;
  /** The device session the token belongs to. */
  session: Session;
}

declare module 'fastify' {
  interface FastifyRequest {
    /** Set by {@link createAuthHook} for protected routes. */
    auth: AuthContext | null;
  }
}

/**
 * Creates an `onRequest` hook that authenticates `Authorization: Bearer <jwt>`.
 *
 * Runs before body parsing, so unauthenticated uploads are rejected without reading
 * their bodies. Tokens of revoked sessions are rejected even though their signature is
 * still valid. A session idle for longer than the session TTL is revoked on its next
 * request and answered with 401 `session_expired`; later requests get `session_revoked`.
 *
 * @param tokens - Token verifier.
 * @param users - User and session store.
 * @returns The hook.
 */
export function createAuthHook(tokens: TokenService, users: UserStore) {
  return async function authenticate(request: FastifyRequest, _reply: FastifyReply): Promise<void> {
    const header = request.headers.authorization ?? '';
    const match = /^Bearer\s+(\S+)$/i.exec(header);
    if (!match?.[1]) {
      throw new ApiError(401, 'unauthorized', 'Missing bearer token');
    }
    const claims = await tokens.verify(match[1]);
    if (!claims) {
      throw new ApiError(401, 'unauthorized', 'Invalid token');
    }
    const session = users.findSession(claims.sessionId);
    if (!session || session.userId !== claims.userId || session.revokedAt !== null) {
      throw new ApiError(401, 'session_revoked', 'This device has been signed out');
    }
    if (users.isExpired(session)) {
      users.revokeSession(session.userId, session.id);
      throw new ApiError(401, 'session_expired', 'This device was signed out after a long time without use');
    }
    const user = users.findById(claims.userId);
    if (!user) {
      throw new ApiError(401, 'unauthorized', 'User no longer exists');
    }
    users.touchSession(session);
    request.auth = { user, session };
  };
}

/**
 * Returns the authenticated principal of a protected route.
 *
 * @param request - The request.
 * @returns The auth context.
 * @throws {ApiError} 401 if the route was registered without the auth hook.
 */
export function requireAuth(request: FastifyRequest): AuthContext {
  if (!request.auth) {
    throw new ApiError(401, 'unauthorized', 'Authentication required');
  }
  return request.auth;
}
