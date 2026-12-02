import test from "node:test";
import assert from "node:assert/strict";
import { resolveVisitorIdentity, isSameOrigin, getClientIp } from "../app/lib/visitorIdentity.ts";

process.env.VISITOR_IP_HASH_SECRET = "test-only-identity-secret";
const request = (headers = {}) => new Request("https://mecca-hotel.com/api/visitors", { headers });

test("a new browser must confirm its secure anonymous cookie before recording", async () => {
  const first = await resolveVisitorIdentity(request());
  assert.equal(first.visitorHash, null);
  assert.match(first.setCookie, /HttpOnly; SameSite=Lax; Secure/);
  const confirmed = await resolveVisitorIdentity(request({ cookie: first.setCookie.split(";")[0] }));
  assert.match(confirmed.visitorHash, /^[a-f0-9]{64}$/);
  assert.equal(confirmed.setCookie, null);
});

test("browsers sharing an IP remain distinct and returning browsers stay stable", async () => {
  const a = await resolveVisitorIdentity(request({"x-real-ip":"203.0.113.1"}));
  const b = await resolveVisitorIdentity(request({"x-real-ip":"203.0.113.1"}));
  const identify = (cookie) => resolveVisitorIdentity(request({cookie:cookie.split(";")[0]}));
  const [aa, again, bb] = await Promise.all([identify(a.setCookie), identify(a.setCookie), identify(b.setCookie)]);
  assert.equal(aa.visitorHash, again.visitorHash);
  assert.notEqual(aa.visitorHash, bb.visitorHash);
});

test("crawlers cannot create visitors and cross-site writes are rejected", async () => {
  assert.equal((await resolveVisitorIdentity(request({"user-agent":"Googlebot"}))).isBot, true);
  assert.equal(isSameOrigin(request({origin:"https://other.example"})), false);
  assert.equal(isSameOrigin(request({origin:"https://mecca-hotel.com"})), true);
  assert.equal(getClientIp(request({"x-real-ip":"invalid", "x-forwarded-for":"203.0.113.2"})), null);
  assert.equal(getClientIp(request({"x-real-ip":"203.0.113.2"})), "203.0.113.2");
});

test("invalid cookies initiate a fresh handshake without recording a fabricated ID", async () => {
  const identity = await resolveVisitorIdentity(request({cookie:"mecca_visitor_id=invalid"}));
  assert.equal(identity.visitorHash, null);
  assert.ok(identity.setCookie);
});

test("a failed registration can retry, and the cookie handshake records only once", async () => {
  const originalFetch = globalThis.fetch;
  const { registerVisitor } = await import("../app/lib/siteMetrics.ts");
  const metrics = { count:1, uniqueVisitors:1, viewEvents:1, activeVisitors:1, cities:0, topCities:[] };
  let calls = 0;
  globalThis.fetch = async () => { calls++; return new Response(null,{status:503}); };
  try {
    assert.equal(await registerVisitor(), null);
    globalThis.fetch = async () => {
      calls++;
      return Response.json(calls === 2 ? {...metrics,identityPending:true} : metrics);
    };
    assert.equal((await registerVisitor()).viewEvents, 1);
    assert.equal(calls, 3);
    await registerVisitor();
    assert.equal(calls, 3);
  } finally { globalThis.fetch = originalFetch; }
});
