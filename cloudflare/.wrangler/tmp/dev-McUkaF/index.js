var __defProp = Object.defineProperty;
var __name = (target, value) => __defProp(target, "name", { value, configurable: true });

// src/index.js
var encoder = new TextEncoder();
var tokenLifetimeSeconds = 60 * 60 * 24 * 30;
var passwordIterations = 1e5;
function jsonResponse(body, status = 200, origin = "*") {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "access-control-allow-origin": origin,
      "access-control-allow-methods": "GET, POST, DELETE, OPTIONS",
      "access-control-allow-headers": "authorization, content-type",
      "vary": "Origin"
    }
  });
}
__name(jsonResponse, "jsonResponse");
function base64Url(bytes) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}
__name(base64Url, "base64Url");
function fromBase64Url(value) {
  const padded = value.replaceAll("-", "+").replaceAll("_", "/");
  return Uint8Array.from(atob(padded), (char) => char.charCodeAt(0));
}
__name(fromBase64Url, "fromBase64Url");
async function passwordHash(password, salt) {
  const material = await crypto.subtle.importKey(
    "raw",
    encoder.encode(password),
    "PBKDF2",
    false,
    ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    {
      name: "PBKDF2",
      hash: "SHA-256",
      salt: fromBase64Url(salt),
      iterations: passwordIterations
    },
    material,
    256
  );
  return base64Url(new Uint8Array(bits));
}
__name(passwordHash, "passwordHash");
function safeEqual(a, b) {
  if (a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) {
    difference |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return difference === 0;
}
__name(safeEqual, "safeEqual");
async function createToken(userId, secret) {
  const header = base64Url(encoder.encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const payload = base64Url(
    encoder.encode(
      JSON.stringify({
        sub: userId,
        exp: Math.floor(Date.now() / 1e3) + tokenLifetimeSeconds
      })
    )
  );
  const unsigned = `${header}.${payload}`;
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(unsigned));
  return `${unsigned}.${base64Url(new Uint8Array(signature))}`;
}
__name(createToken, "createToken");
async function authenticate(request, env) {
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  const unsigned = `${parts[0]}.${parts[1]}`;
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(env.AUTH_TOKEN_SECRET),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["verify"]
  );
  const valid = await crypto.subtle.verify(
    "HMAC",
    key,
    fromBase64Url(parts[2]),
    encoder.encode(unsigned)
  );
  if (!valid) return null;
  const payload = JSON.parse(new TextDecoder().decode(fromBase64Url(parts[1])));
  if (typeof payload.sub !== "string" || payload.exp < Date.now() / 1e3) return null;
  return payload.sub;
}
__name(authenticate, "authenticate");
async function handleRequest(request, env) {
  const origin = request.headers.get("origin") ?? "*";
  const url = new URL(request.url);
  if (request.method === "OPTIONS") {
    return new Response(null, {
      status: 204,
      headers: {
        "access-control-allow-origin": origin,
        "access-control-allow-methods": "GET, POST, DELETE, OPTIONS",
        "access-control-allow-headers": "authorization, content-type",
        "vary": "Origin"
      }
    });
  }
  if (request.method === "GET" && url.pathname === "/health") {
    await env.DB.prepare("SELECT 1 AS ok").first();
    return jsonResponse({ status: "ok", database: "connected" }, 200, origin);
  }
  if (!env.AUTH_TOKEN_SECRET) {
    return jsonResponse({ error: "Worker secret AUTH_TOKEN_SECRET is not configured." }, 503, origin);
  }
  if (request.method === "POST" && url.pathname === "/auth/register") {
    const body = await request.json();
    const username = String(body.username ?? "").trim().toLowerCase();
    const password = String(body.password ?? "");
    if (!/^[a-z0-9._@+-]{3,128}$/.test(username) || password.length < 8) {
      return jsonResponse({ error: "Username or password does not meet requirements." }, 400, origin);
    }
    const saltBytes = crypto.getRandomValues(new Uint8Array(16));
    const salt = base64Url(saltBytes);
    const hash = await passwordHash(password, salt);
    const id = crypto.randomUUID();
    const result = await env.DB.prepare(
      "INSERT INTO users (id, username, password_salt, password_hash, created_at) VALUES (?, ?, ?, ?, ?) ON CONFLICT(username) DO NOTHING"
    ).bind(id, username, salt, hash, (/* @__PURE__ */ new Date()).toISOString()).run();
    if (!result.meta.changes) {
      return jsonResponse({ error: "That username is already registered." }, 409, origin);
    }
    return jsonResponse(
      {
        userId: id,
        username,
        passwordSalt: salt,
        token: await createToken(id, env.AUTH_TOKEN_SECRET)
      },
      201,
      origin
    );
  }
  if (request.method === "POST" && url.pathname === "/auth/login") {
    const body = await request.json();
    const username = String(body.username ?? "").trim().toLowerCase();
    const user = await env.DB.prepare(
      "SELECT id, username, password_salt, password_hash FROM users WHERE username = ?"
    ).bind(username).first();
    if (!user || !safeEqual(await passwordHash(String(body.password ?? ""), user.password_salt), user.password_hash)) {
      return jsonResponse({ error: "Username or password is incorrect." }, 401, origin);
    }
    return jsonResponse(
      {
        userId: user.id,
        username: user.username,
        passwordSalt: user.password_salt,
        token: await createToken(user.id, env.AUTH_TOKEN_SECRET)
      },
      200,
      origin
    );
  }
  const userId = await authenticate(request, env);
  if (!userId) return jsonResponse({ error: "Sign in again to continue." }, 401, origin);
  if (request.method === "GET" && url.pathname === "/backups") {
    const result = await env.DB.prepare(
      "SELECT id, drive_file_id AS driveFileId, size_bytes AS sizeBytes, sha256, created_at AS createdAt FROM backups WHERE owner_id = ? ORDER BY created_at DESC"
    ).bind(userId).all();
    return jsonResponse({ backups: result.results }, 200, origin);
  }
  if (request.method === "POST" && url.pathname === "/backups") {
    const body = await request.json();
    const id = String(body.id ?? "");
    const driveFileId = String(body.driveFileId ?? "");
    const sizeBytes = Number(body.sizeBytes);
    const sha256 = String(body.sha256 ?? "");
    if (!/^[0-9a-f-]{36}$/i.test(id) || driveFileId.length < 5 || !Number.isSafeInteger(sizeBytes) || sizeBytes <= 0 || !/^[a-f0-9]{64}$/i.test(sha256)) {
      return jsonResponse({ error: "Backup metadata is invalid." }, 400, origin);
    }
    const createdAt = (/* @__PURE__ */ new Date()).toISOString();
    await env.DB.prepare(
      "INSERT INTO backups (id, owner_id, drive_file_id, size_bytes, sha256, created_at) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET drive_file_id = excluded.drive_file_id, size_bytes = excluded.size_bytes, sha256 = excluded.sha256, created_at = excluded.created_at WHERE owner_id = excluded.owner_id"
    ).bind(id, userId, driveFileId, sizeBytes, sha256, createdAt).run();
    return jsonResponse({ id, createdAt }, 201, origin);
  }
  const backupMatch = url.pathname.match(/^\/backups\/([0-9a-f-]{36})$/i);
  if (request.method === "DELETE" && backupMatch) {
    const result = await env.DB.prepare(
      "DELETE FROM backups WHERE id = ? AND owner_id = ?"
    ).bind(backupMatch[1], userId).run();
    if (!result.meta.changes) return jsonResponse({ error: "Backup not found." }, 404, origin);
    return jsonResponse({ deleted: true }, 200, origin);
  }
  return jsonResponse({ error: "Not found." }, 404, origin);
}
__name(handleRequest, "handleRequest");
var src_default = {
  fetch(request, env) {
    return handleRequest(request, env).catch((error) => {
      console.error("Cloud API request failed:", error);
      return jsonResponse({ error: "Internal server error." }, 500);
    });
  }
};

// C:/Users/pasindu dulshan/AppData/Local/npm-cache/_npx/32026684e21afda6/node_modules/wrangler/templates/middleware/middleware-ensure-req-body-drained.ts
var drainBody = /* @__PURE__ */ __name(async (request, env, _ctx, middlewareCtx) => {
  try {
    return await middlewareCtx.next(request, env);
  } finally {
    try {
      if (request.body !== null && !request.bodyUsed) {
        const reader = request.body.getReader();
        while (!(await reader.read()).done) {
        }
      }
    } catch (e) {
      console.error("Failed to drain the unused request body.", e);
    }
  }
}, "drainBody");
var middleware_ensure_req_body_drained_default = drainBody;

// C:/Users/pasindu dulshan/AppData/Local/npm-cache/_npx/32026684e21afda6/node_modules/wrangler/templates/middleware/middleware-miniflare3-json-error.ts
function reduceError(e) {
  return {
    name: e?.name,
    message: e?.message ?? String(e),
    stack: e?.stack,
    cause: e?.cause === void 0 ? void 0 : reduceError(e.cause)
  };
}
__name(reduceError, "reduceError");
var jsonError = /* @__PURE__ */ __name(async (request, env, _ctx, middlewareCtx) => {
  try {
    return await middlewareCtx.next(request, env);
  } catch (e) {
    const error = reduceError(e);
    const body = JSON.stringify(error);
    const headers = {
      "Content-Type": "application/json",
      "MF-Experimental-Error-Stack": "true"
    };
    const encoded = encodeURIComponent(body);
    if (encoded.length <= 8192) {
      headers["MF-Experimental-Error-Stack-Payload"] = encoded;
    }
    return new Response(body, { status: 500, headers });
  }
}, "jsonError");
var middleware_miniflare3_json_error_default = jsonError;

// .wrangler/tmp/bundle-9L9XGF/middleware-insertion-facade.js
var __INTERNAL_WRANGLER_MIDDLEWARE__ = [
  middleware_ensure_req_body_drained_default,
  middleware_miniflare3_json_error_default
];
var middleware_insertion_facade_default = src_default;

// C:/Users/pasindu dulshan/AppData/Local/npm-cache/_npx/32026684e21afda6/node_modules/wrangler/templates/middleware/common.ts
var __facade_middleware__ = [];
function __facade_register__(...args) {
  __facade_middleware__.push(...args.flat());
}
__name(__facade_register__, "__facade_register__");
function __facade_invokeChain__(request, env, ctx, dispatch, middlewareChain) {
  const [head, ...tail] = middlewareChain;
  const middlewareCtx = {
    dispatch,
    next(newRequest, newEnv) {
      return __facade_invokeChain__(newRequest, newEnv, ctx, dispatch, tail);
    }
  };
  return head(request, env, ctx, middlewareCtx);
}
__name(__facade_invokeChain__, "__facade_invokeChain__");
function __facade_invoke__(request, env, ctx, dispatch, finalMiddleware) {
  return __facade_invokeChain__(request, env, ctx, dispatch, [
    ...__facade_middleware__,
    finalMiddleware
  ]);
}
__name(__facade_invoke__, "__facade_invoke__");

// .wrangler/tmp/bundle-9L9XGF/middleware-loader.entry.ts
var __Facade_ScheduledController__ = class ___Facade_ScheduledController__ {
  constructor(scheduledTime, cron, noRetry) {
    this.scheduledTime = scheduledTime;
    this.cron = cron;
    this.#noRetry = noRetry;
  }
  scheduledTime;
  cron;
  static {
    __name(this, "__Facade_ScheduledController__");
  }
  #noRetry;
  noRetry() {
    if (!(this instanceof ___Facade_ScheduledController__)) {
      throw new TypeError("Illegal invocation");
    }
    this.#noRetry();
  }
};
function wrapExportedHandler(worker) {
  if (__INTERNAL_WRANGLER_MIDDLEWARE__ === void 0 || __INTERNAL_WRANGLER_MIDDLEWARE__.length === 0) {
    return worker;
  }
  for (const middleware of __INTERNAL_WRANGLER_MIDDLEWARE__) {
    __facade_register__(middleware);
  }
  const fetchDispatcher = /* @__PURE__ */ __name(function(request, env, ctx) {
    if (worker.fetch === void 0) {
      throw new Error("Handler does not export a fetch() function.");
    }
    return worker.fetch(request, env, ctx);
  }, "fetchDispatcher");
  return {
    ...worker,
    fetch(request, env, ctx) {
      const dispatcher = /* @__PURE__ */ __name(function(type, init) {
        if (type === "scheduled" && worker.scheduled !== void 0) {
          const controller = new __Facade_ScheduledController__(
            Date.now(),
            init.cron ?? "",
            () => {
            }
          );
          return worker.scheduled(controller, env, ctx);
        }
      }, "dispatcher");
      return __facade_invoke__(request, env, ctx, dispatcher, fetchDispatcher);
    }
  };
}
__name(wrapExportedHandler, "wrapExportedHandler");
function wrapWorkerEntrypoint(klass) {
  if (__INTERNAL_WRANGLER_MIDDLEWARE__ === void 0 || __INTERNAL_WRANGLER_MIDDLEWARE__.length === 0) {
    return klass;
  }
  for (const middleware of __INTERNAL_WRANGLER_MIDDLEWARE__) {
    __facade_register__(middleware);
  }
  return class extends klass {
    #fetchDispatcher = /* @__PURE__ */ __name((request, env, ctx) => {
      this.env = env;
      this.ctx = ctx;
      if (super.fetch === void 0) {
        throw new Error("Entrypoint class does not define a fetch() function.");
      }
      return super.fetch(request);
    }, "#fetchDispatcher");
    #dispatcher = /* @__PURE__ */ __name((type, init) => {
      if (type === "scheduled" && super.scheduled !== void 0) {
        const controller = new __Facade_ScheduledController__(
          Date.now(),
          init.cron ?? "",
          () => {
          }
        );
        return super.scheduled(controller);
      }
    }, "#dispatcher");
    fetch(request) {
      return __facade_invoke__(
        request,
        this.env,
        this.ctx,
        this.#dispatcher,
        this.#fetchDispatcher
      );
    }
  };
}
__name(wrapWorkerEntrypoint, "wrapWorkerEntrypoint");
var WRAPPED_ENTRY;
if (typeof middleware_insertion_facade_default === "object") {
  WRAPPED_ENTRY = wrapExportedHandler(middleware_insertion_facade_default);
} else if (typeof middleware_insertion_facade_default === "function") {
  WRAPPED_ENTRY = wrapWorkerEntrypoint(middleware_insertion_facade_default);
}
var middleware_loader_entry_default = WRAPPED_ENTRY;
export {
  __INTERNAL_WRANGLER_MIDDLEWARE__,
  middleware_loader_entry_default as default
};
//# sourceMappingURL=index.js.map
