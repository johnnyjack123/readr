import { getMeta, setMeta, type Db } from '../db/database.js';

const REGISTRATION_KEY = 'registration_open';

/** Settings an admin changes at runtime, as the admin API reports them. */
export interface ServerSettingsJson {
  /** Whether anyone may create an account on the sign-in screen. */
  registrationOpen: boolean;
}

/**
 * Server-wide settings that admins change in the app, kept in the `meta` table. Until an
 * admin changes one, the value from the environment applies (`ALLOW_REGISTRATION`).
 */
export class ServerSettings {
  /**
   * @param db - Database holding the `meta` table.
   * @param defaults - Values from the environment, used until an admin sets one.
   */
  constructor(
    private readonly db: Db,
    private readonly defaults: { allowRegistration: boolean },
  ) {}

  /**
   * Whether self-registration is open.
   *
   * @returns The admin's choice, or the environment default if none was made.
   */
  registrationOpen(): boolean {
    const stored = getMeta(this.db, REGISTRATION_KEY);
    return stored === null ? this.defaults.allowRegistration : stored === 'true';
  }

  /**
   * Opens or closes self-registration; survives restarts and overrides `ALLOW_REGISTRATION`.
   *
   * @param open - New state.
   */
  setRegistrationOpen(open: boolean): void {
    setMeta(this.db, REGISTRATION_KEY, open ? 'true' : 'false');
  }

  /**
   * All settings for the admin API.
   *
   * @returns The current values.
   */
  toJson(): ServerSettingsJson {
    return { registrationOpen: this.registrationOpen() };
  }
}
