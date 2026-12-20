import type { FastifyInstance } from 'fastify';
import { hashPassword, verifyAgainstDummy, verifyPassword } from '../auth/passwords.js';
import type { User } from '../auth/userStore.js';
import { requireAuth } from '../http/auth.js';
import { ApiError } from '../http/errors.js';
import type { RouteOptions } from '../services.js';

// Login and registration are the only endpoints worth brute-forcing.
const AUTH_RATE_LIMIT = { rateLimit: { max: 10, timeWindow: '1 minute' } };
const DEFAULT_DEVICE_NAME = 'Unbekanntes Gerät';

const USERNAME = { type: 'string', pattern: '^[a-zA-Z0-9._-]{3,32}$' } as const;
const PASSWORD = { type: 'string', minLength: 8, maxLength: 1024 } as const;
const DEVICE_NAME = { type: 'string', minLength: 1, maxLength: 100 } as const;

interface RegisterBody {
  username: string;
  password: string;
  displayName?: string;
  deviceName?: string;
}

interface LoginBody {
  username: string;
  password: string;
  deviceName?: string;
}

/**
 * Public auth endpoints: register and login (SYNC.md §7 Auth).
 *
 * @param app - Fastify instance (scoped under `/api`).
 * @param options - Shared services.
 */
export async function publicAuthRoutes(app: FastifyInstance, { services }: RouteOptions): Promise<void> {
  const { users, tokens, config } = services;

  async function openSession(user: User, deviceName: string | undefined): Promise<{ token: string; user: User; sessionId: string }> {
    const session = users.createSession(user.id, deviceName?.trim() || DEFAULT_DEVICE_NAME);
    const token = await tokens.sign({ userId: user.id, sessionId: session.id });
    return { token, user, sessionId: session.id };
  }

  app.post<{ Body: RegisterBody }>(
    '/auth/register',
    {
      config: AUTH_RATE_LIMIT,
      schema: {
        body: {
          type: 'object',
          required: ['username', 'password'],
          properties: {
            username: USERNAME,
            password: PASSWORD,
            displayName: { type: 'string', maxLength: 64 },
            deviceName: DEVICE_NAME,
          },
        },
      },
    },
    async (request, reply) => {
      const { username, password, displayName, deviceName } = request.body;
      // Hash before the transaction: scrypt is async and must not hold the write lock.
      const passwordHash = await hashPassword(password);
      const result = users.create({ username, displayName: displayName?.trim() || username, passwordHash }, config.allowRegistration);
      if (result === 'closed') {
        throw new ApiError(403, 'registration_closed', 'Registration is closed on this server');
      }
      if (result === 'taken') {
        throw new ApiError(409, 'username_taken', 'This username is already taken');
      }
      request.log.info({ userId: result.id, isAdmin: result.isAdmin }, 'User registered');
      reply.code(201);
      return openSession(result, deviceName);
    },
  );

  app.post<{ Body: LoginBody }>(
    '/auth/login',
    {
      config: AUTH_RATE_LIMIT,
      schema: {
        body: {
          type: 'object',
          required: ['username', 'password'],
          properties: { username: { type: 'string', maxLength: 64 }, password: { type: 'string', maxLength: 1024 }, deviceName: DEVICE_NAME },
        },
      },
    },
    async (request) => {
      const { username, password, deviceName } = request.body;
      const found = users.findByUsername(username);
      if (!found) {
        await verifyAgainstDummy(password);
        throw new ApiError(401, 'invalid_credentials', 'Wrong username or password');
      }
      if (!(await verifyPassword(password, found.passwordHash))) {
        throw new ApiError(401, 'invalid_credentials', 'Wrong username or password');
      }
      return openSession(found.user, deviceName);
    },
  );
}

/**
 * Authenticated auth endpoints: current user and device sessions.
 *
 * @param app - Fastify instance with the auth hook installed.
 * @param options - Shared services.
 */
export async function privateAuthRoutes(app: FastifyInstance, { services }: RouteOptions): Promise<void> {
  const { users } = services;

  app.get('/auth/me', async (request) => ({ user: requireAuth(request).user }));

  app.get('/auth/sessions', async (request) => {
    const { user, session } = requireAuth(request);
    return {
      sessions: users.listSessions(user.id).map((s) => ({
        id: s.id,
        deviceName: s.deviceName,
        createdAt: s.createdAt,
        lastSeenAt: s.lastSeenAt,
        current: s.id === session.id,
      })),
    };
  });

  app.delete<{ Params: { id: string } }>(
    '/auth/sessions/:id',
    { schema: { params: { type: 'object', properties: { id: { type: 'string', maxLength: 64 } } } } },
    async (request) => {
      const { user } = requireAuth(request);
      if (!users.revokeSession(user.id, request.params.id)) {
        throw new ApiError(404, 'not_found', 'No such active session');
      }
      return { ok: true };
    },
  );
}
