import { join } from 'node:path';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';
import Fastify, { type FastifyInstance } from 'fastify';
import { FsGuardError, type Guard } from 'fsguard';
import { ArticleService } from './articles/articleService.js';
import type { FetchPolicy, HostResolver } from './articles/fetch.js';
import { TokenService } from './auth/tokens.js';
import { UserAdmin } from './auth/userAdmin.js';
import { ServerSettings } from './auth/serverSettings.js';
import { UserStore } from './auth/userStore.js';
import { RELEASE_VERSION, SERVER_VERSION, type Config } from './config.js';
import { ConvertService } from './convert/convertService.js';
import { getMeta, openDatabase } from './db/database.js';
import { FileStore } from './files/fileStore.js';
import { createAuthHook } from './http/auth.js';
import { toErrorResponse } from './http/errors.js';
import { addSecurityHeaders } from './http/securityHeaders.js';
import { corsAllows } from './http/cors.js';
import { OcrService } from './ocr/ocrService.js';
import { contentRoutes } from './routes/content.js';
import { fileRoutes } from './routes/files.js';
import { adminRoutes } from './routes/admin.js';
import { privateAuthRoutes, publicAuthRoutes } from './routes/auth.js';
import { syncRoutes } from './routes/sync.js';
import { SearchService } from './search/searchService.js';
import type { Services } from './services.js';
import { HybridLogicalClock, SERVER_NODE } from './sync/hlc.js';
import { RecordStore } from './sync/recordStore.js';
import { SyncService } from './sync/syncService.js';
import { converterFlags, detectTools, type ToolPaths } from './tools/detect.js';
import { PopplerTextExtractor, TesseractEngine, type OcrEngine, type PdfTextExtractor } from './tools/pdf.js';
import { createGuard } from './util/guard.js';

/** Options for {@link buildApp}. */
export interface BuildOptions {
  /** Runtime configuration. */
  config: Config;
  /** Enable request logging (pino). Defaults to true. */
  logger?: boolean;
  /** Tool paths; detected on `PATH` when omitted. */
  tools?: ToolPaths;
  /** Overrides the pdftotext wrapper (tests inject fakes). `null` disables it. */
  pdfText?: PdfTextExtractor | null;
  /** Overrides the OCR engine (tests inject fakes). `null` disables it. */
  ocrEngine?: OcrEngine | null;
  /** Overrides DNS resolution for server-side fetches (tests stub it). */
  resolveHost?: HostResolver;
}

/** A built server plus direct access to its services (for tests and the entry point). */
export interface ReadrApp {
  /** The Fastify instance; call `listen()` or `inject()`. */
  app: FastifyInstance;
  /** Shared services. */
  services: Services;
}

const CORS_HEADERS = ['Authorization', 'Content-Type', 'X-Content-Type', 'X-File-Name'];
const EXPOSED_HEADERS = ['Content-Range', 'Content-Length', 'Content-Disposition', 'ETag', 'Accept-Ranges'];

/**
 * Creates the server: database, services, background workers and all routes.
 *
 * @param options - Configuration and optional tool overrides.
 * @returns The Fastify app and its services; background workers are already running.
 */
export async function buildApp(options: BuildOptions): Promise<ReadrApp> {
  const { config } = options;
  const { trustProxy } = config;
  const app = Fastify({
    logger: options.logger === false ? false : { level: config.logLevel, redact: ['req.headers.authorization'] },
    bodyLimit: 1024 * 1024,
    // Fastify turns a bare hop count into "trust nobody", since it cannot vouch for the direct
    // peer; as a function it trusts the nearest hops, which the docs allow only for a port
    // that nothing but the proxy reaches.
    trustProxy: typeof trustProxy === 'number' ? (_address: string, hop: number) => hop < trustProxy : trustProxy,
    return503OnClosing: true,
  });

  // Every file access of the server goes through this guard (src/util/guard.ts).
  const guard = createGuard(config.dataDir);
  const db = openDatabase(guard, join(config.dataDir, 'readr.db'));
  const tools = options.tools ?? (await detectTools());
  const pdfText =
    options.pdfText !== undefined ? options.pdfText : tools.pdftotext ? new PopplerTextExtractor(tools.pdftotext, guard) : null;
  const ocrEngine =
    options.ocrEngine !== undefined
      ? options.ocrEngine
      : tools.pdftoppm && tools.tesseract
        ? new TesseractEngine(tools.pdftoppm, tools.tesseract, guard)
        : null;

  const hlc = new HybridLogicalClock(SERVER_NODE, Date.now, getMeta(db, 'hlc'));
  const records = new RecordStore(db, hlc);
  const files = new FileStore(db, config.dataDir, guard);
  await files.init();
  const users = new UserStore(db, config.sessionTtlDays);
  const fetchPolicy: FetchPolicy = {
    allowPrivate: config.fetchAllowPrivate,
    ...(options.resolveHost ? { resolve: options.resolveHost } : {}),
  };
  const ocr = new OcrService({ db, files, records, pdfText, engine: ocrEngine, langs: config.ocrLangs, log: app.log });
  const search = new SearchService({ db, files, records, pdfText, log: app.log });
  const services: Services = {
    config,
    db,
    users,
    admin: new UserAdmin(db, users, files),
    settings: new ServerSettings(db, { allowRegistration: config.allowRegistration }),
    tokens: new TokenService(config.jwtSecret),
    records,
    sync: new SyncService(db, records),
    files,
    tools,
    convert: new ConvertService(db, files, tools, app.log),
    articles: new ArticleService(files, records, config.maxUploadBytes, app.log, fetchPolicy),
    ocr,
    search,
  };

  records.observe((userId, record) => ocr.onRecordChanged(userId, record));
  records.observe((userId, record) => search.onRecordChanged(userId, record));
  files.onStored((userId, file) => {
    search.onFileStored(userId, file.hash);
    if (file.mime === 'application/pdf') {
      ocr.onPdfStored(userId, file.hash);
    } else if (file.mime === 'application/octet-stream') {
      // Some clients cannot tell the MIME type; sniff the PDF magic instead.
      files
        .head(userId, file.hash, 5)
        .then((head) => {
          if (head.toString('latin1') === '%PDF-') {
            ocr.onPdfStored(userId, file.hash);
          }
        })
        .catch(() => undefined);
    }
  });

  app.decorateRequest('auth', null);

  const corsAllowed = corsAllows(config.corsOrigins);
  await app.register(cors, {
    origin: (origin, callback) => callback(null, corsAllowed(origin)),
    methods: ['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowedHeaders: CORS_HEADERS,
    exposedHeaders: EXPOSED_HEADERS,
    maxAge: 86_400,
  });
  // Chrome's Private Network Access asks before a public origin (or extension) talks to a
  // LAN address; only origins CORS allows get a yes, so a website cannot reach the server.
  app.addHook('onSend', async (request, reply, payload) => {
    if (
      request.method === 'OPTIONS' &&
      request.headers['access-control-request-private-network'] === 'true' &&
      corsAllowed(request.headers.origin)
    ) {
      reply.header('access-control-allow-private-network', 'true');
    }
    return payload;
  });
  addSecurityHeaders(app);
  await app.register(rateLimit, { global: false });

  app.setErrorHandler((error, request, reply) => {
    const { status, body, internal } = toErrorResponse(error);
    if (internal) {
      request.log.error({ err: error }, 'Unhandled error');
    }
    return reply.code(status).send(body);
  });

  await app.register(
    async (api) => {
      api.get('/health', async () => ({
        name: 'readr',
        version: SERVER_VERSION,
        release: RELEASE_VERSION,
        registrationOpen: services.settings.registrationOpen() || users.count() === 0,
        converters: converterFlags({
          ...tools,
          pdftotext: pdfText ? 'pdftotext' : null,
          pdftoppm: ocrEngine ? 'pdftoppm' : null,
          tesseract: ocrEngine ? 'tesseract' : null,
        }),
      }));
      await api.register(publicAuthRoutes, { services });
      await api.register(async (protectedApi) => {
        protectedApi.addHook('onRequest', createAuthHook(services.tokens, users));
        await protectedApi.register(privateAuthRoutes, { services });
        await protectedApi.register(syncRoutes, { services });
        await protectedApi.register(fileRoutes, { services });
        await protectedApi.register(contentRoutes, { services });
        await protectedApi.register(adminRoutes, { services });
      });
    },
    { prefix: '/api' },
  );

  // An image built without a web app has an empty STATIC_DIR; the API must still start.
  const staticRoot = config.staticDir && webAppIn(guard, config.staticDir) ? config.staticDir : null;
  if (staticRoot) {
    // @fastify/static opens the files itself, only below this read-only root.
    guard.check('list_dir', staticRoot);
    await app.register(fastifyStatic, { root: staticRoot, prefix: '/', wildcard: true });
  } else if (config.staticDir) {
    app.log.info({ staticDir: config.staticDir }, 'STATIC_DIR contains no index.html; the web app is not served');
  }

  app.setNotFoundHandler((request, reply) => {
    const isApi = request.url === '/api' || request.url.startsWith('/api/') || request.url.startsWith('/api?');
    if (!isApi && staticRoot && (request.method === 'GET' || request.method === 'HEAD')) {
      // SPA fallback: client-side routes of the Flutter web build resolve to index.html.
      return reply.header('cache-control', 'no-cache').sendFile('index.html', { cacheControl: false });
    }
    return reply.code(404).send({ error: 'not_found', message: `Route ${request.method} ${request.url.split('?')[0]} not found` });
  });

  app.addHook('onClose', async () => {
    await Promise.all([ocr.stop(), search.stop()]);
    db.close();
    guard.close();
  });

  ocr.start();
  search.start();
  return { app, services };
}

/**
 * Registers the web app's folder as a read-only root if it holds a web build.
 *
 * @param guard - The server's guard.
 * @param staticDir - `STATIC_DIR`.
 * @returns Whether `index.html` is there.
 */
function webAppIn(guard: Guard, staticDir: string): boolean {
  try {
    guard.addRoot(staticDir, 'read-only', { name: 'web' });
  } catch (error) {
    // A missing STATIC_DIR cannot be registered.
    if (error instanceof FsGuardError) {
      return false;
    }
    throw error;
  }
  return guard.existsSync(join(staticDir, 'index.html'));
}
