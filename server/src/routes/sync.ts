import type { FastifyInstance } from 'fastify';
import { requireAuth } from '../http/auth.js';
import { HLC_PATTERN } from '../sync/hlc.js';
import { MAX_SYNC_LIMIT, type SyncRequest } from '../sync/syncService.js';
import type { RouteOptions } from '../services.js';

// Ink strokes carry many points; a first sync of a well-used library can be large.
const SYNC_BODY_LIMIT = 64 * 1024 * 1024;

const syncBodySchema = {
  type: 'object',
  required: ['device', 'cursor'],
  properties: {
    device: { type: 'string', pattern: '^[0-9a-z]{8}$' },
    cursor: { type: 'integer', minimum: 0 },
    limit: { type: 'integer', minimum: 1, maximum: MAX_SYNC_LIMIT },
    changes: {
      type: 'array',
      maxItems: 20000,
      items: {
        type: 'object',
        required: ['type', 'id', 'fields', 'clocks'],
        properties: {
          type: { type: 'string', minLength: 1, maxLength: 64 },
          id: { type: 'string', minLength: 1, maxLength: 200 },
          fields: { type: 'object' },
          clocks: { type: 'object', additionalProperties: { type: 'string', pattern: HLC_PATTERN } },
          base: { type: 'object', additionalProperties: { type: ['string', 'null'] } },
        },
      },
    },
  },
} as const;

/**
 * Sync endpoints: `POST /sync` and `GET /records` (SYNC.md §7 Sync).
 *
 * @param app - Fastify instance with the auth hook installed.
 * @param options - Shared services.
 */
export async function syncRoutes(app: FastifyInstance, { services }: RouteOptions): Promise<void> {
  app.post<{ Body: SyncRequest }>(
    '/sync',
    { bodyLimit: SYNC_BODY_LIMIT, schema: { body: syncBodySchema } },
    async (request) => services.sync.sync(requireAuth(request).user.id, request.body),
  );

  app.get<{ Querystring: { type: string } }>(
    '/records',
    {
      schema: {
        querystring: { type: 'object', required: ['type'], properties: { type: { type: 'string', minLength: 1, maxLength: 64 } } },
      },
    },
    async (request) => ({
      records: services.records
        .listActive(requireAuth(request).user.id, request.query.type)
        .map(({ type, id, fields, clocks }) => ({ type, id, fields, clocks })),
    }),
  );
}
