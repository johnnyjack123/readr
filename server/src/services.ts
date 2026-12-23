import type { ArticleService } from './articles/articleService.js';
import type { TokenService } from './auth/tokens.js';
import type { UserAdmin } from './auth/userAdmin.js';
import type { ServerSettings } from './auth/serverSettings.js';
import type { UserStore } from './auth/userStore.js';
import type { Config } from './config.js';
import type { ConvertService } from './convert/convertService.js';
import type { Db } from './db/database.js';
import type { FileStore } from './files/fileStore.js';
import type { OcrService } from './ocr/ocrService.js';
import type { SearchService } from './search/searchService.js';
import type { RecordStore } from './sync/recordStore.js';
import type { SyncService } from './sync/syncService.js';
import type { ToolPaths } from './tools/detect.js';

/** Everything route handlers need, created once per server instance. */
export interface Services {
  /** Runtime configuration. */
  config: Config;
  /** Database handle. */
  db: Db;
  /** Users and sessions. */
  users: UserStore;
  /** Account management for admins (API and CLI). */
  admin: UserAdmin;
  /** Settings admins change at runtime (registration). */
  settings: ServerSettings;
  /** Token signing and verification. */
  tokens: TokenService;
  /** Sync records. */
  records: RecordStore;
  /** Sync protocol. */
  sync: SyncService;
  /** File storage. */
  files: FileStore;
  /** Detected external tools. */
  tools: ToolPaths;
  /** Format conversion. */
  convert: ConvertService;
  /** Web clipping. */
  articles: ArticleService;
  /** OCR job queue. */
  ocr: OcrService;
  /** Full-text search. */
  search: SearchService;
}

/** Options object passed to every route plugin. */
export interface RouteOptions {
  /** Shared services. */
  services: Services;
}
