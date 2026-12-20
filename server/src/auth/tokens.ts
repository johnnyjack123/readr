import { SignJWT, jwtVerify } from 'jose';

const ISSUER = 'readr';

/** Claims carried by a session token. */
export interface TokenClaims {
  /** User id (`sub`). */
  userId: string;
  /** Session id (`sid`), checked against the sessions table on every request. */
  sessionId: string;
}

/**
 * Signs and verifies HS256 session tokens.
 *
 * Tokens deliberately carry no `exp` claim: every token is tied to a session row, which is
 * the source of truth. A session ends when it is revoked (by the user, a password change or
 * an admin) or after `SESSION_TTL_DAYS` without any request (sliding expiry, checked by the
 * auth hook), so an offline-first device that syncs now and then stays signed in.
 */
export class TokenService {
  private readonly key: Uint8Array;

  /**
   * @param secret - HMAC secret (at least 32 characters recommended).
   */
  constructor(secret: string) {
    this.key = new TextEncoder().encode(secret);
  }

  /**
   * Issues a token for a session.
   *
   * @param claims - User and session id.
   * @returns The compact JWT.
   */
  sign(claims: TokenClaims): Promise<string> {
    return new SignJWT({ sid: claims.sessionId })
      .setProtectedHeader({ alg: 'HS256', typ: 'JWT' })
      .setSubject(claims.userId)
      .setIssuer(ISSUER)
      .setIssuedAt()
      .sign(this.key);
  }

  /**
   * Verifies a token's signature and extracts its claims.
   *
   * @param token - Compact JWT from the `Authorization` header.
   * @returns The claims, or `null` if the token is invalid or malformed.
   */
  async verify(token: string): Promise<TokenClaims | null> {
    try {
      const { payload } = await jwtVerify(token, this.key, { algorithms: ['HS256'], issuer: ISSUER });
      if (typeof payload.sub !== 'string' || typeof payload.sid !== 'string') {
        return null;
      }
      return { userId: payload.sub, sessionId: payload.sid };
    } catch {
      return null;
    }
  }
}
