import { isIPv4, isIPv6 } from 'node:net';

type Prefix = readonly [bytes: readonly number[], bits: number];

/** IPv4 ranges that never belong to a public web server. */
const BLOCKED_V4: readonly Prefix[] = [
  '0.0.0.0/8', // "this network", includes the unspecified address
  '10.0.0.0/8', // RFC 1918
  '100.64.0.0/10', // carrier-grade NAT
  '127.0.0.0/8', // loopback
  '169.254.0.0/16', // link-local, includes cloud metadata endpoints
  '172.16.0.0/12', // RFC 1918
  '192.0.0.0/24', // IETF protocol assignments
  '192.0.2.0/24', // TEST-NET-1
  '192.88.99.0/24', // deprecated 6to4 relay anycast
  '192.168.0.0/16', // RFC 1918
  '198.18.0.0/15', // benchmarking
  '198.51.100.0/24', // TEST-NET-2
  '203.0.113.0/24', // TEST-NET-3
  '224.0.0.0/4', // multicast
  '240.0.0.0/4', // reserved, includes the limited broadcast address
].map(parsePrefix);

/** Special-purpose ranges inside global unicast 2000::/3. */
const BLOCKED_V6_GLOBAL: readonly Prefix[] = [
  '2001::/23', // IETF protocol assignments (Teredo, benchmarking, ORCHID, …)
  '2001:db8::/32', // documentation
  '3fff::/20', // documentation (RFC 9637)
].map(parsePrefix);

const GLOBAL_UNICAST = parsePrefix('2000::/3');
const IPV4_MAPPED = parsePrefix('::ffff:0:0/96');
const NAT64 = parsePrefix('64:ff9b::/96');
const SIX_TO_FOUR = parsePrefix('2002::/16');

/**
 * Decides whether a server-side fetch may connect to an address.
 *
 * Blocks loopback, private (RFC 1918), carrier-grade NAT, link-local, unique-local,
 * unspecified, multicast, broadcast, documentation and other reserved ranges. IPv6 forms
 * that embed an IPv4 address (IPv4-mapped, NAT64, 6to4) are judged by that IPv4 address,
 * and every IPv6 address outside global unicast `2000::/3` is blocked.
 *
 * @param address - IPv4 or IPv6 address in textual form; an IPv6 zone id is ignored.
 * @returns True if the address must not be contacted. Anything that is not a valid IP
 *   address counts as blocked.
 */
export function isBlockedAddress(address: string): boolean {
  const v4 = parseIPv4(address);
  if (v4) {
    return isBlockedV4(v4);
  }
  const v6 = parseIPv6(address);
  return v6 ? isBlockedV6(v6) : true;
}

function isBlockedV4(bytes: readonly number[]): boolean {
  return BLOCKED_V4.some((prefix) => matches(bytes, prefix));
}

function isBlockedV6(bytes: readonly number[]): boolean {
  if (matches(bytes, IPV4_MAPPED) || matches(bytes, NAT64)) {
    return isBlockedV4(bytes.slice(12));
  }
  if (matches(bytes, SIX_TO_FOUR)) {
    return isBlockedV4(bytes.slice(2, 6));
  }
  // Loopback, unique-local, link-local, multicast, IPv4-compatible, discard-only and all
  // unassigned space lie outside 2000::/3, so an allow-list is shorter than a block-list.
  if (!matches(bytes, GLOBAL_UNICAST)) {
    return true;
  }
  return BLOCKED_V6_GLOBAL.some((prefix) => matches(bytes, prefix));
}

function matches(bytes: readonly number[], [prefix, bits]: Prefix): boolean {
  if (bytes.length !== prefix.length) {
    return false;
  }
  for (let i = 0; i < bytes.length && bits > i * 8; i++) {
    const take = Math.min(8, bits - i * 8);
    const mask = (0xff << (8 - take)) & 0xff;
    if (((bytes[i] ?? 0) & mask) !== ((prefix[i] ?? 0) & mask)) {
      return false;
    }
  }
  return true;
}

function parsePrefix(cidr: string): Prefix {
  const [address = '', bits = ''] = cidr.split('/');
  const bytes = parseIPv4(address) ?? parseIPv6(address);
  if (!bytes) {
    throw new Error(`Invalid prefix ${cidr}`);
  }
  return [bytes, Number(bits)];
}

function parseIPv4(text: string): number[] | null {
  if (!isIPv4(text)) {
    return null;
  }
  return text.split('.').map(Number);
}

function parseIPv6(text: string): number[] | null {
  const zone = text.indexOf('%');
  let rest = zone >= 0 ? text.slice(0, zone) : text;
  if (!isIPv6(rest)) {
    return null;
  }
  // A trailing dotted quad (e.g. ::ffff:127.0.0.1) stands for the last two groups.
  let tail: number[] = [];
  const lastColon = rest.lastIndexOf(':');
  if (rest.includes('.', lastColon)) {
    const v4 = parseIPv4(rest.slice(lastColon + 1));
    if (!v4) {
      return null;
    }
    tail = v4;
    rest = `${rest.slice(0, lastColon + 1)}0:0`;
  }
  const [head = '', after] = rest.split('::');
  const headGroups = head === '' ? [] : head.split(':');
  const afterGroups = after === undefined || after === '' ? [] : after.split(':');
  const missing = 8 - headGroups.length - afterGroups.length;
  if (after === undefined ? missing !== 0 : missing < 1) {
    return null;
  }
  const groups = [...headGroups, ...Array<string>(after === undefined ? 0 : missing).fill('0'), ...afterGroups];
  const bytes = groups.flatMap((group) => {
    const value = Number.parseInt(group, 16);
    return [value >> 8, value & 0xff];
  });
  if (tail.length === 4) {
    bytes.splice(12, 4, ...tail);
  }
  return bytes;
}
