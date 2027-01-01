// Starts the converters and OCR tools (ebook-convert, unar, 7z, pdftotext, pdftoppm, tesseract)
// on paths the callers checked with the file guard; never a shell or a file command.
// fsguard: allow(starts converters and OCR tools on guard-checked paths)
import { execFile } from 'node:child_process';

/** Options for {@link runTool}. */
export interface RunOptions {
  /** Kill the process after this many milliseconds. */
  timeoutMs: number;
  /** Working directory. */
  cwd?: string;
  /** Aborts the process early, e.g. on server shutdown. */
  signal?: AbortSignal;
  /** Extra environment variables. */
  env?: Record<string, string>;
  /** Maximum captured stdout/stderr size in bytes. */
  maxBuffer?: number;
}

/** Captured output of a finished process. */
export interface RunResult {
  /** Standard output, decoded as UTF-8. */
  stdout: string;
  /** Standard error, decoded as UTF-8. */
  stderr: string;
}

/** Error raised when a tool exits unsuccessfully. */
export class ToolError extends Error {
  /** Process exit code, if it exited normally. */
  readonly exitCode: number | null;
  /** Captured stderr (truncated). */
  readonly stderr: string;
  /** True when the tool binary was not found. */
  readonly notFound: boolean;
  /** True when the tool was stopped for writing more than {@link RunOptions.maxBuffer}. */
  readonly tooMuchOutput: boolean;

  /**
   * @param message - Description.
   * @param details - Exit code, stderr and whether the binary was missing.
   */
  constructor(message: string, details: { exitCode: number | null; stderr: string; notFound: boolean; tooMuchOutput?: boolean }) {
    super(message);
    this.name = 'ToolError';
    this.exitCode = details.exitCode;
    this.stderr = details.stderr;
    this.notFound = details.notFound;
    this.tooMuchOutput = details.tooMuchOutput ?? false;
  }
}

/**
 * Runs an external program without a shell, so file names can never be interpreted as
 * shell syntax.
 *
 * @param command - Program name (looked up in `PATH`) or absolute path.
 * @param args - Arguments, passed verbatim.
 * @param options - Timeout, cwd, abort signal and environment.
 * @returns Captured output.
 * @throws {ToolError} On non-zero exit, timeout, abort or a missing binary.
 */
export function runTool(command: string, args: string[], options: RunOptions): Promise<RunResult> {
  return new Promise((resolve, reject) => {
    execFile(
      command,
      args,
      {
        cwd: options.cwd,
        timeout: options.timeoutMs,
        killSignal: 'SIGKILL',
        signal: options.signal,
        maxBuffer: options.maxBuffer ?? 64 * 1024 * 1024,
        windowsHide: true,
        encoding: 'utf8',
        env: { ...process.env, ...options.env },
      },
      (error, stdout, stderr) => {
        if (!error) {
          resolve({ stdout, stderr });
          return;
        }
        const errno = error as NodeJS.ErrnoException & { killed?: boolean; code?: string | number };
        const notFound = errno.code === 'ENOENT';
        const tooMuchOutput = errno.code === 'ERR_CHILD_PROCESS_STDIO_MAXBUFFER';
        const exitCode = typeof errno.code === 'number' ? errno.code : null;
        const reason = notFound
          ? 'not found'
          : tooMuchOutput
            ? 'wrote too much output'
            : errno.killed
              ? 'timed out or was aborted'
              : `failed (${String(errno.code ?? 'error')})`;
        reject(new ToolError(`${command} ${reason}`, { exitCode, stderr: String(stderr ?? '').slice(-2000), notFound, tooMuchOutput }));
      },
    );
  });
}

/**
 * Checks whether a program can be started at all.
 *
 * Any outcome other than "binary not found" counts as available: some tools exit non-zero
 * for `--help`, and Calibre can be slow enough on a Pi to hit the timeout.
 *
 * @param command - Program name.
 * @param args - Harmless arguments such as `--version`.
 * @returns True if the program exists.
 */
export async function canRun(command: string, args: string[]): Promise<boolean> {
  try {
    await runTool(command, args, { timeoutMs: 20_000, maxBuffer: 1024 * 1024 });
    return true;
  } catch (error) {
    return !(error instanceof ToolError && error.notFound);
  }
}
