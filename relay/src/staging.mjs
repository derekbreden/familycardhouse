import worker from "./worker.mjs";
import { constantTimeEqual } from "./index.mjs";
export { RelayRoom, ManagedHouseRoom } from "./worker.mjs";

const gate = "X-FCH-Staging";
const house = /^\/v1\/managed\/[A-Za-z0-9_-]{16,64}(?:\/.*)?$/;
const tunnel = /^\/v1\/(?:host|client|status)\/[A-Za-z0-9_-]{16,64}$/;

export default {
  async fetch(request, env) {
    const key = env.STAGING_ACCESS_KEY;
    const { pathname } = new URL(request.url);
    const allowed = pathname === "/v1/health" || pathname === "/v1/ice" ||
      pathname === "/v1/managed/create" || house.test(pathname) || tunnel.test(pathname);
    if (!allowed || !key || !constantTimeEqual(request.headers.get(gate), key)) {
      return new Response(null, { status: 404, headers: { "Cache-Control": "no-store" } });
    }
    if (pathname === "/v1/health" && request.method === "GET") {
      return Response.json({ ok: true, service: "fch-relay-staging", features: ["relay", "ice", "managed"] },
        { headers: { "Cache-Control": "no-store" } });
    }

    const headers = new Headers(request.headers);
    headers.delete(gate);
    return worker.fetch(new Request(request, { headers }), {
      RELAY_ROOM: env.RELAY_ROOM,
      MANAGED_HOUSE: env.MANAGED_HOUSE,
      PROVISION_SECRET: key,
      CF_TURN_TOKEN_ID: env.CF_TURN_TOKEN_ID,
      CF_TURN_API_TOKEN: env.CF_TURN_API_TOKEN,
    });
  },
};
