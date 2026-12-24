import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { createInterface as createPromptInterface } from 'node:readline/promises';
import { parseArgs } from 'node:util';
import { FsGuardError, Guard } from 'fsguard';
import { passwordProblem, usernameProblem } from './auth/accountRules.js';
import { ServerSettings } from './auth/serverSettings.js';
import { UserAdmin, type UserSummary } from './auth/userAdmin.js';
import { UserStore } from './auth/userStore.js';
import { loadConfig, resolveDataDir } from './config.js';
import { openDatabase } from './db/database.js';
import { FileStore } from './files/fileStore.js';
import { createGuard } from './util/guard.js';
import { ApiError } from './http/errors.js';

const USAGE = `Usage: readr-admin user <command> [options]
       readr-admin registration [open|closed]

Commands:
  user list                                  List all users
  user add <username> [--admin] [--display-name <name>]
                                             Create a user (also while registration is closed)
  user passwd <username>                     Set a new password and sign out all devices of the user
  user delete <username> [--yes]             Delete a user and all of their data
  user admin <username> on|off               Grant or remove admin rights
  registration [open|closed]                 Show, open or close self-registration
                                             (overrides ALLOW_REGISTRATION, like the admin switch in the app)

Options:
  --password-stdin   Read the password from the first line of stdin instead of prompting
  --yes, -y          Do not ask for confirmation before deleting
  --help, -h         Show this help

Works directly on the database in DATA_DIR (default ./data, /data in the Docker image),
also while the server is running.
Exit codes: 0 success, 1 failure (unknown user, name taken, last admin, …), 2 usage error.
`;

/** Wrong invocation; reported with exit code 2. */
class UsageError extends Error {}

/** Expected failure (bad input, aborted prompt); reported with exit code 1. */
class CliError extends Error {}

interface Options {
  admin: boolean;
  displayName: string | undefined;
  passwordStdin: boolean;
  yes: boolean;
}

function parse(argv: string[]): { positionals: string[]; options: Options; help: boolean } {
  let parsed: ReturnType<typeof parseOptions>;
  try {
    parsed = parseOptions(argv);
  } catch (error) {
    throw new UsageError(error instanceof Error ? error.message : String(error));
  }
  const { values, positionals } = parsed;
  return {
    positionals,
    help: values.help,
    options: {
      admin: values.admin,
      displayName: values['display-name'],
      passwordStdin: values['password-stdin'],
      yes: values.yes,
    },
  };
}

function parseOptions(argv: string[]) {
  return parseArgs({
    args: argv,
    allowPositionals: true,
    strict: true,
    options: {
      admin: { type: 'boolean', default: false },
      'display-name': { type: 'string' },
      'password-stdin': { type: 'boolean', default: false },
      yes: { type: 'boolean', short: 'y', default: false },
      help: { type: 'boolean', short: 'h', default: false },
    },
  });
}

async function readStdinLine(): Promise<string> {
  const lines = createInterface({ input: process.stdin, crlfDelay: Infinity });
  for await (const line of lines) {
    lines.close();
    return line;
  }
  throw new CliError('No password on stdin');
}

function promptHidden(question: string): Promise<string> {
  const stdin = process.stdin;
  return new Promise((resolve, reject) => {
    let value = '';
    const finish = (error?: Error): void => {
      stdin.removeListener('data', onData);
      stdin.setRawMode(false);
      stdin.pause();
      process.stderr.write('\n');
      if (error) {
        reject(error);
      } else {
        resolve(value);
      }
    };
    const onData = (chunk: string): void => {
      // Arrow keys and other escape sequences arrive as one chunk; they are not input.
      if (chunk.startsWith('\u001b')) {
        return;
      }
      for (const char of chunk) {
        if (char === '\r' || char === '\n' || char === '\u0004') {
          finish();
          return;
        }
        if (char === '\u0003') {
          finish(new CliError('Aborted'));
          return;
        }
        if (char === '\u007f' || char === '\b') {
          value = [...value].slice(0, -1).join('');
        } else if (char >= ' ') {
          value += char;
        }
      }
    };
    process.stderr.write(question);
    stdin.setEncoding('utf8');
    stdin.setRawMode(true);
    stdin.resume();
    stdin.on('data', onData);
  });
}

async function readNewPassword(options: Options): Promise<string> {
  const interactive = !options.passwordStdin;
  if (interactive && !process.stdin.isTTY) {
    throw new UsageError('stdin is not a terminal: pass the password on stdin with --password-stdin');
  }
  const password = interactive ? await promptHidden('New password: ') : await readStdinLine();
  const problem = passwordProblem(password);
  if (problem) {
    throw new CliError(problem);
  }
  if (interactive && (await promptHidden('Repeat password: ')) !== password) {
    throw new CliError('The passwords do not match');
  }
  return password;
}

async function confirmDeletion(username: string, options: Options): Promise<void> {
  if (options.yes || !process.stdin.isTTY) {
    return;
  }
  const prompt = createPromptInterface({ input: process.stdin, output: process.stderr });
  try {
    const answer = await prompt.question(`This deletes "${username}" with all books, notes and files. Type the username to confirm: `);
    if (answer.trim().toLowerCase() !== username.toLowerCase()) {
      throw new CliError('Not confirmed; nothing was deleted');
    }
  } finally {
    prompt.close();
  }
}

function formatBytes(bytes: number): string {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = bytes;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return `${unit === 0 ? value : value.toFixed(1)} ${units[unit]}`;
}

function formatTime(ms: number | null): string {
  return ms === null ? '-' : `${new Date(ms).toISOString().slice(0, 16).replace('T', ' ')} UTC`;
}

function printTable(users: UserSummary[]): void {
  if (users.length === 0) {
    console.log('No users yet.');
    return;
  }
  const header = ['USERNAME', 'DISPLAY NAME', 'ADMIN', 'DEVICES', 'STORAGE', 'LAST SEEN', 'CREATED'];
  const rows = users.map((user) => [
    user.username,
    user.displayName,
    user.isAdmin ? 'yes' : 'no',
    String(user.sessionCount),
    formatBytes(user.storageBytes),
    formatTime(user.lastSeenAt),
    formatTime(user.createdAt),
  ]);
  const widths = header.map((title, column) => Math.max(title.length, ...rows.map((row) => (row[column] ?? '').length)));
  for (const row of [header, ...rows]) {
    console.log(row.map((cell, column) => cell.padEnd(widths[column] ?? 0)).join('  ').trimEnd());
  }
}

function requireArgs(positionals: string[], count: number, usage: string): void {
  if (positionals.length !== count) {
    throw new UsageError(`Usage: readr-admin ${usage}`);
  }
}

async function run(argv: string[]): Promise<void> {
  const { positionals, options, help } = parse(argv);
  if (help || positionals.length === 0) {
    process.stdout.write(USAGE);
    if (!help) {
      throw new UsageError('No command given');
    }
    return;
  }
  const [group, command, username = '', toggle] = positionals;
  const registration = group === 'registration';
  if (registration) {
    if (positionals.length > 2 || (command !== undefined && command !== 'open' && command !== 'closed')) {
      throw new UsageError('Usage: readr-admin registration [open|closed]');
    }
  } else if (group !== 'user' || command === undefined) {
    throw new UsageError(`Unknown command "${positionals.join(' ')}"`);
  }

  const dataDir = resolveDataDir();
  const dbPath = join(dataDir, 'readr.db');
  if (!databaseExists(dataDir, dbPath)) {
    // Creating a fresh database here would hide a wrong DATA_DIR.
    throw new CliError(`No database at ${dbPath}. Start the server once or set DATA_DIR.`);
  }
  const config = loadConfig();
  const guard = createGuard(config.dataDir);
  const db = openDatabase(guard, dbPath);
  try {
    if (registration) {
      const settings = new ServerSettings(db, { allowRegistration: config.allowRegistration });
      if (command !== undefined) {
        settings.setRegistrationOpen(command === 'open');
      }
      console.log(`Registration is ${settings.registrationOpen() ? 'open' : 'closed'}.`);
      return;
    }
    const users = new UserStore(db, config.sessionTtlDays);
    // FileStore.init() is not called: it clears the temp directory a running server uses.
    const admin = new UserAdmin(db, users, new FileStore(db, config.dataDir, guard));

    switch (command) {
      case 'list': {
        requireArgs(positionals, 2, 'user list');
        printTable(admin.list());
        return;
      }
      case 'add': {
        requireArgs(positionals, 3, 'user add <username> [--admin] [--display-name <name>]');
        // Checked before asking for the password, so a typo does not cost a prompt.
        const problem = usernameProblem(username);
        if (problem) {
          throw new CliError(problem);
        }
        if (users.findByUsername(username)) {
          throw new ApiError(409, 'username_taken', `The username "${username}" is already taken`);
        }
        const password = await readNewPassword(options);
        const user = await admin.create({
          username,
          password,
          isAdmin: options.admin,
          ...(options.displayName !== undefined ? { displayName: options.displayName } : {}),
        });
        console.log(`Created user "${user.username}"${user.isAdmin ? ' (admin)' : ''}.`);
        return;
      }
      case 'passwd': {
        requireArgs(positionals, 3, 'user passwd <username>');
        const user = admin.getByUsername(username);
        const password = await readNewPassword(options);
        await admin.update(user.id, { password });
        console.log(`Changed the password of "${user.username}" and signed out all of their devices.`);
        return;
      }
      case 'delete': {
        requireArgs(positionals, 3, 'user delete <username> [--yes]');
        const user = admin.getByUsername(username);
        await confirmDeletion(user.username, options);
        await admin.delete(user.id, null);
        console.log(`Deleted "${user.username}" and all of their data.`);
        return;
      }
      case 'admin': {
        requireArgs(positionals, 4, 'user admin <username> on|off');
        if (toggle !== 'on' && toggle !== 'off') {
          throw new UsageError('Usage: readr-admin user admin <username> on|off');
        }
        const user = admin.getByUsername(username);
        const updated = await admin.update(user.id, { isAdmin: toggle === 'on' });
        console.log(`"${updated.username}" is ${updated.isAdmin ? 'now an admin' : 'no longer an admin'}.`);
        return;
      }
      default:
        throw new UsageError(`Unknown command "user ${command}"`);
    }
  } finally {
    db.close();
  }
}

run(process.argv.slice(2)).then(
  () => {
    process.exitCode = 0;
  },
  (error: unknown) => {
    if (error instanceof UsageError) {
      console.error(`${error.message}\nRun "readr-admin --help" for usage.`);
      process.exitCode = 2;
    } else if (error instanceof ApiError || error instanceof CliError) {
      console.error(`Error: ${error.message}`);
      process.exitCode = 1;
    } else {
      console.error(error);
      process.exitCode = 1;
    }
  },
);

/**
 * Looks for the database with a read-only guard, so nothing is created: the server guard would
 * create a missing `DATA_DIR`.
 *
 * @param dataDir - The resolved `DATA_DIR`.
 * @param dbPath - `DATA_DIR/readr.db`.
 * @returns Whether the database exists.
 */
function databaseExists(dataDir: string, dbPath: string): boolean {
  const probe = new Guard();
  try {
    probe.addRoot(dataDir, 'read-only');
    return probe.existsSync(dbPath);
  } catch (error) {
    // A missing DATA_DIR cannot be registered.
    if (error instanceof FsGuardError) {
      return false;
    }
    throw error;
  } finally {
    probe.close();
  }
}
