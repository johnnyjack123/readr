import type { FastifyInstance } from 'fastify';
import { DISPLAY_NAME_SCHEMA, PASSWORD_SCHEMA, USERNAME_SCHEMA } from '../auth/accountRules.js';
import type { NewUserInput, UserUpdateInput } from '../auth/userAdmin.js';
import { requireAuth } from '../http/auth.js';
import { ApiError } from '../http/errors.js';
import type { RouteOptions } from '../services.js';

const USER_ID_PARAMS = { type: 'object', properties: { id: { type: 'string', maxLength: 64 } } } as const;

/**
 * Admin user management (`/admin/users`). Every route requires an authenticated admin;
 * other users get 403 `forbidden`.
 *
 * @param app - Fastify instance with the auth hook installed.
 * @param options - Shared services.
 */
export async function adminRoutes(app: FastifyInstance, { services }: RouteOptions): Promise<void> {
  const { admin, settings } = services;

  // Runs after the parent scope's auth hook, so request.auth is already set.
  app.addHook('onRequest', async (request) => {
    if (!requireAuth(request).user.isAdmin) {
      throw new ApiError(403, 'forbidden', 'This action requires admin rights');
    }
  });

  app.get('/admin/users', async () => ({ users: admin.list() }));

  app.get('/admin/settings', async () => settings.toJson());

  app.patch<{ Body: { registrationOpen?: boolean } }>(
    '/admin/settings',
    {
      schema: {
        body: { type: 'object', additionalProperties: false, properties: { registrationOpen: { type: 'boolean' } } },
      },
    },
    async (request) => {
      const { registrationOpen } = request.body ?? {};
      if (registrationOpen !== undefined) {
        settings.setRegistrationOpen(registrationOpen);
        request.log.info({ registrationOpen, by: requireAuth(request).user.id }, 'Registration changed by admin');
      }
      return settings.toJson();
    },
  );

  app.post<{ Body: NewUserInput }>(
    '/admin/users',
    {
      schema: {
        body: {
          type: 'object',
          required: ['username', 'password'],
          properties: {
            username: USERNAME_SCHEMA,
            password: PASSWORD_SCHEMA,
            displayName: DISPLAY_NAME_SCHEMA,
            isAdmin: { type: 'boolean' },
          },
        },
      },
    },
    async (request, reply) => {
      const user = await admin.create(request.body);
      request.log.info({ userId: user.id, isAdmin: user.isAdmin, by: requireAuth(request).user.id }, 'User created by admin');
      reply.code(201);
      return { user };
    },
  );

  app.patch<{ Params: { id: string }; Body: UserUpdateInput }>(
    '/admin/users/:id',
    {
      schema: {
        params: USER_ID_PARAMS,
        body: {
          type: 'object',
          properties: { displayName: DISPLAY_NAME_SCHEMA, isAdmin: { type: 'boolean' }, password: PASSWORD_SCHEMA },
        },
      },
    },
    async (request) => {
      const user = await admin.update(request.params.id, request.body ?? {});
      request.log.info({ userId: user.id, by: requireAuth(request).user.id, fields: Object.keys(request.body ?? {}) }, 'User changed by admin');
      return { user };
    },
  );

  app.delete<{ Params: { id: string } }>('/admin/users/:id', { schema: { params: USER_ID_PARAMS } }, async (request) => {
    const actor = requireAuth(request).user;
    const deleted = await admin.delete(request.params.id, actor.id);
    request.log.info({ userId: deleted.id, by: actor.id }, 'User deleted by admin');
    return { ok: true };
  });
}
