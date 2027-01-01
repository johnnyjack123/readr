import type { FastifyInstance } from 'fastify';

/**
 * Policy for stored user files. They are fetched by the apps, never meant to be opened as a
 * page; a browser that opens one anyway (an uploaded HTML book, an SVG) runs nothing in it
 * and loads nothing for it.
 */
export const FILE_CSP = "default-src 'none'; sandbox";

// The web app may not be framed (clickjacking) and needs no plugins, forms or foreign <base>;
// where its scripts come from stays open because Flutter loads its engine as it sees fit.
const PAGE_CSP = "frame-ancestors 'none'; object-src 'none'; base-uri 'self'; form-action 'self'";

/**
 * Adds the headers every response carries: no MIME sniffing, no Referer to other sites, no
 * framing, and a baseline Content-Security-Policy unless the route set its own.
 *
 * @param app - The Fastify instance; call before the routes are registered.
 */
export function addSecurityHeaders(app: FastifyInstance): void {
  app.addHook('onSend', async (_request, reply, payload) => {
    reply.header('x-content-type-options', 'nosniff');
    reply.header('referrer-policy', 'no-referrer');
    reply.header('x-frame-options', 'DENY');
    if (!reply.hasHeader('content-security-policy')) {
      reply.header('content-security-policy', PAGE_CSP);
    }
    return payload;
  });
}
