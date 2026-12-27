// A small Cloudflare Worker that keeps the Quran Foundation client secret off the phone.
// The app calls  https://<your-worker>/content/api/v4/...  and this worker adds the
// access token and client id, then forwards the request to the Content API.
//
// Secrets are set with `wrangler secret put` (see README). Nothing secret lives in this file.
//
// Env:
//   QF_CLIENT_ID      (secret)
//   QF_CLIENT_SECRET  (secret)
//   QF_ENV            "production" or "prelive" (wrangler.toml [vars])
//   QF_SCOPE          "content.quran.read" for new clients, "content" for older ones

const HOSTS = {
  production: { auth: "https://oauth2.quran.foundation", api: "https://apis.quran.foundation" },
  // Check the prelive API host in the Quran Foundation docs before using it.
  prelive: { auth: "https://prelive-oauth2.quran.foundation", api: "https://apis-prelive.quran.foundation" },
};

let cached = { token: null, expiresAt: 0 };

async function getToken(env, force = false) {
  const now = Date.now();
  if (!force && cached.token && now < cached.expiresAt - 60_000) return cached.token;
  const hosts = HOSTS[env.QF_ENV] || HOSTS.production;
  const body = new URLSearchParams({ grant_type: "client_credentials", scope: env.QF_SCOPE || "content.quran.read" });
  const res = await fetch(`${hosts.auth}/oauth2/token`, {
    method: "POST",
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
      Authorization: "Basic " + btoa(`${env.QF_CLIENT_ID}:${env.QF_CLIENT_SECRET}`),
    },
    body,
  });
  if (!res.ok) throw new Error(`token request failed: ${res.status}`);
  const json = await res.json();
  cached = { token: json.access_token, expiresAt: now + (json.expires_in || 3600) * 1000 };
  return cached.token;
}

async function forward(url, env, token) {
  const hosts = HOSTS[env.QF_ENV] || HOSTS.production;
  const target = `${hosts.api}${url.pathname}${url.search}`;
  return fetch(target, {
    headers: { "x-auth-token": token, "x-client-id": env.QF_CLIENT_ID, Accept: "application/json" },
    cf: { cacheTtl: 3600, cacheEverything: true },
  });
}

export default {
  async fetch(request, env) {
    if (request.method !== "GET") return new Response("Method not allowed", { status: 405 });
    const url = new URL(request.url);
    if (!url.pathname.startsWith("/content/api/v4/")) return new Response("Not found", { status: 404 });

    try {
      let res = await forward(url, env, await getToken(env));
      if (res.status === 401) {
        res = await forward(url, env, await getToken(env, true));
      }
      const headers = new Headers(res.headers);
      headers.delete("set-cookie");
      return new Response(res.body, { status: res.status, headers });
    } catch (err) {
      return new Response(JSON.stringify({ error: String(err.message || err) }), {
        status: 502,
        headers: { "Content-Type": "application/json" },
      });
    }
  },
};
