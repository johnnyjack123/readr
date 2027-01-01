import { Readable } from 'node:stream';
import type { FastifyInstance, FastifyReply } from 'fastify';
import { SHA256_PATTERN, type StoredFile } from '../files/fileStore.js';
import { parseRange } from '../files/range.js';
import { requireAuth } from '../http/auth.js';
import { ApiError } from '../http/errors.js';
import { FILE_CSP } from '../http/securityHeaders.js';
import type { RouteOptions } from '../services.js';

const hashParams = {
  type: 'object',
  required: ['hash'],
  properties: { hash: { type: 'string', pattern: SHA256_PATTERN } },
} as const;

const MIME_PATTERN = /^[a-z0-9][a-z0-9!#$&^_.+-]{0,126}\/[a-z0-9][a-z0-9!#$&^_.+-]{0,126}$/;

function cleanMime(value: string | string[] | undefined): string | null {
  const raw = (Array.isArray(value) ? value[0] : value)?.split(';')[0]?.trim().toLowerCase();
  return raw && MIME_PATTERN.test(raw) ? raw : null;
}

function cleanFileName(value: string | string[] | undefined): string | null {
  const raw = Array.isArray(value) ? value[0] : value;
  if (!raw) {
    return null;
  }
  let decoded = raw;
  try {
    decoded = decodeURIComponent(raw);
  } catch {
    // Not URI-encoded after all; use it verbatim.
  }
  // Only the base name matters, and control characters would break Content-Disposition.
  const base = decoded.split(/[/\\]/).pop()?.replace(/[\u0000-\u001f\u007f]/g, '').trim() ?? '';
  return base.length > 0 ? base.slice(0, 255) : null;
}

function setFileHeaders(reply: FastifyReply, file: StoredFile): void {
  reply
    .header('content-type', file.mime)
    .header('etag', `"${file.hash}"`)
    .header('cache-control', 'private, max-age=31536000, immutable')
    .header('accept-ranges', 'bytes')
    // The uploader chose the MIME type; whatever it is, a browser must not run it as a page.
    .header('content-security-policy', FILE_CSP);
  if (file.name) {
    reply.header('content-disposition', `inline; filename*=UTF-8''${encodeURIComponent(file.name)}`);
  }
}

/**
 * Content-addressed file endpoints (SYNC.md §7 Files).
 *
 * @param app - Fastify instance with the auth hook installed.
 * @param options - Shared services.
 */
export async function fileRoutes(app: FastifyInstance, { services }: RouteOptions): Promise<void> {
  const { files, config } = services;

  // Uploads are streamed straight to disk: hand the raw request stream to the handler
  // instead of letting Fastify buffer the body.
  app.addContentTypeParser('*', (_request, payload, done) => {
    done(null, payload);
  });

  app.post<{ Body: { hashes: string[] } }>(
    '/files/check',
    {
      schema: {
        body: {
          type: 'object',
          required: ['hashes'],
          properties: { hashes: { type: 'array', maxItems: 20000, items: { type: 'string', pattern: SHA256_PATTERN } } },
        },
      },
    },
    async (request) => ({ missing: files.missing(requireAuth(request).user.id, request.body.hashes) }),
  );

  app.head<{ Params: { hash: string } }>('/files/:hash', { schema: { params: hashParams } }, async (request, reply) => {
    const file = files.get(requireAuth(request).user.id, request.params.hash);
    if (!file) {
      return reply.code(404).send();
    }
    setFileHeaders(reply, file);
    return reply.header('content-length', file.size).send();
  });

  app.get<{ Params: { hash: string } }>(
    '/files/:hash',
    { exposeHeadRoute: false, schema: { params: hashParams } },
    async (request, reply) => {
      const userId = requireAuth(request).user.id;
      const file = files.get(userId, request.params.hash);
      if (!file) {
        throw new ApiError(404, 'file_not_found', 'No such file');
      }
      setFileHeaders(reply, file);
      const etag = `"${file.hash}"`;
      if (request.headers['if-none-match']?.split(',').some((tag) => tag.trim() === etag)) {
        return reply.code(304).send();
      }

      const ifRange = request.headers['if-range'];
      const range = ifRange && ifRange !== etag ? null : parseRange(request.headers.range, file.size);
      if (range === 'unsatisfiable') {
        reply.header('content-range', `bytes */${file.size}`).header('content-type', 'application/json; charset=utf-8');
        throw new ApiError(416, 'range_not_satisfiable', 'Requested range is outside the file');
      }
      // The stream closes the handle when it ends or the client goes away.
      const handle = await files.guard.open(files.pathOf(userId, file.hash), 'r');
      if (range) {
        reply
          .code(206)
          .header('content-range', `bytes ${range.start}-${range.end}/${file.size}`)
          .header('content-length', range.end - range.start + 1);
        return reply.send(handle.createReadStream({ start: range.start, end: range.end }));
      }
      reply.header('content-length', file.size);
      return reply.send(handle.createReadStream());
    },
  );

  app.put<{ Params: { hash: string } }>('/files/:hash', { schema: { params: hashParams } }, async (request, reply) => {
    const userId = requireAuth(request).user.id;
    const declared = Number(request.headers['content-length'] ?? 0);
    if (declared > config.maxUploadBytes) {
      throw new ApiError(413, 'too_large', `File exceeds the upload limit of ${Math.floor(config.maxUploadBytes / 1048576)} MB`);
    }
    const contentType = cleanMime(request.headers['content-type']);
    const mime = cleanMime(request.headers['x-content-type']) ?? (contentType !== 'application/octet-stream' ? contentType : null) ?? 'application/octet-stream';
    const body = request.body instanceof Readable ? request.body : Readable.from(request.body ? [Buffer.from(String(request.body))] : []);
    const { file, existed } = await files.putStream(
      userId,
      request.params.hash,
      body,
      { mime, name: cleanFileName(request.headers['x-file-name']) },
      config.maxUploadBytes,
    );
    reply.code(existed ? 200 : 201);
    return { hash: file.hash, size: file.size, mime: file.mime, name: file.name };
  });
}
