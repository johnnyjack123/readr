import { buildApp } from './app.js';
import { loadConfig } from './config.js';
import { converterFlags } from './tools/detect.js';

const SHUTDOWN_TIMEOUT_MS = 15_000;

async function main(): Promise<void> {
  const config = loadConfig();
  const { app, services } = await buildApp({ config });

  let closing = false;
  const shutdown = (signal: string): void => {
    if (closing) {
      return;
    }
    closing = true;
    app.log.info({ signal }, 'Shutting down');
    // Hard stop if a hung upload or tool keeps close() from finishing.
    setTimeout(() => process.exit(1), SHUTDOWN_TIMEOUT_MS).unref();
    app.close().then(
      () => process.exit(0),
      (error: unknown) => {
        app.log.error({ err: error }, 'Error during shutdown');
        process.exit(1);
      },
    );
  };
  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('SIGTERM', () => shutdown('SIGTERM'));

  await app.listen({ port: config.port, host: config.host });
  app.log.info(
    {
      dataDir: config.dataDir,
      registrationOpen: config.allowRegistration || services.users.count() === 0,
      converters: converterFlags(services.tools),
      staticDir: config.staticDir,
    },
    'readr server ready',
  );
}

main().catch((error: unknown) => {
  console.error(error);
  process.exit(1);
});
