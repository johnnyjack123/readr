import type { FastifyInstance } from 'fastify';
import { SHA256_PATTERN } from '../files/fileStore.js';
import { requireAuth } from '../http/auth.js';
import { ApiError } from '../http/errors.js';
import type { RouteOptions } from '../services.js';
import type { SaveArticleRequest } from '../articles/articleService.js';

// The extension posts the live DOM; heavy pages with inline assets reach several MB.
const ARTICLE_BODY_LIMIT = 32 * 1024 * 1024;

/**
 * Conversion, web clipping, OCR and search endpoints (SYNC.md §7).
 *
 * @param app - Fastify instance with the auth hook installed.
 * @param options - Shared services.
 */
export async function contentRoutes(app: FastifyInstance, { services }: RouteOptions): Promise<void> {
  const { convert, articles, ocr, search, files } = services;

  app.post<{ Body: { hash: string; fileName: string } }>(
    '/convert',
    {
      schema: {
        body: {
          type: 'object',
          required: ['hash', 'fileName'],
          properties: { hash: { type: 'string', pattern: SHA256_PATTERN }, fileName: { type: 'string', minLength: 1, maxLength: 255 } },
        },
      },
    },
    async (request) => convert.convert(requireAuth(request).user.id, request.body.hash, request.body.fileName),
  );

  app.post<{ Body: SaveArticleRequest }>(
    '/articles',
    {
      bodyLimit: ARTICLE_BODY_LIMIT,
      schema: {
        body: {
          type: 'object',
          required: ['url'],
          properties: {
            url: { type: 'string', minLength: 1, maxLength: 8192 },
            html: { type: 'string' },
            pages: { type: 'array', maxItems: 30, items: { type: 'string' } },
            title: { type: 'string', maxLength: 500 },
            collectionIds: { type: 'array', maxItems: 100, items: { type: 'string', minLength: 1, maxLength: 64 } },
            force: { type: 'boolean' },
          },
        },
      },
    },
    async (request, reply) => {
      const result = await articles.save(requireAuth(request).user.id, request.body);
      reply.code(result.duplicate ? 200 : 201);
      return result;
    },
  );

  app.post<{ Body: { hash: string; force?: boolean } }>(
    '/ocr',
    {
      schema: {
        body: {
          type: 'object',
          required: ['hash'],
          properties: { hash: { type: 'string', pattern: SHA256_PATTERN }, force: { type: 'boolean' } },
        },
      },
    },
    async (request) => {
      const userId = requireAuth(request).user.id;
      const { hash, force = false } = request.body;
      if (!files.get(userId, hash)) {
        throw new ApiError(404, 'file_not_found', 'Upload the PDF before requesting OCR');
      }
      if ((await files.head(userId, hash, 5)).toString('latin1') !== '%PDF-') {
        throw new ApiError(400, 'not_pdf', 'OCR is only available for PDF files');
      }
      if (!ocr.available) {
        return { status: 'unavailable' };
      }
      const job = ocr.enqueue(userId, hash, force);
      return { status: job.status, ...(job.textLayerHash ? { textLayerHash: job.textLayerHash } : {}) };
    },
  );

  app.get<{ Params: { hash: string } }>(
    '/ocr/:hash',
    { schema: { params: { type: 'object', properties: { hash: { type: 'string', pattern: SHA256_PATTERN } } } } },
    async (request) => {
      const job = ocr.get(requireAuth(request).user.id, request.params.hash);
      if (!job) {
        if (!ocr.available) {
          return { status: 'unavailable', pagesDone: 0, pagesTotal: 0 };
        }
        throw new ApiError(404, 'not_found', 'No OCR job for this file');
      }
      return {
        status: job.status,
        pagesDone: job.pagesDone,
        pagesTotal: job.pagesTotal,
        ...(job.textLayerHash ? { textLayerHash: job.textLayerHash } : {}),
        ...(job.error ? { error: job.error } : {}),
      };
    },
  );

  app.get<{ Querystring: { q: string; limit?: number } }>(
    '/search',
    {
      schema: {
        querystring: {
          type: 'object',
          required: ['q'],
          properties: { q: { type: 'string', minLength: 1, maxLength: 500 }, limit: { type: 'integer', minimum: 1, maximum: 200 } },
        },
      },
    },
    async (request) => ({ results: search.search(requireAuth(request).user.id, request.query.q, request.query.limit ?? 50) }),
  );
}
