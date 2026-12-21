// Worker adapters for the same Rust house and browser assets as the desktop host.
let module, files, wasm;
const encoder = new TextEncoder(), decoder = new TextDecoder();

export function installTable(compiled, assets) {
  module = compiled;
  files = assets;
  wasm = null;
}

export function runTable(request) {
  if (!module) return { status: 503, body: { message: "The table isn't ready." } };
  try {
    wasm ??= new WebAssembly.Instance(module, {
      env: {
        clock_ms: () => Date.now(),
        random_bytes: (ptr, len) => crypto.getRandomValues(new Uint8Array(wasm.memory.buffer, ptr, len)),
      },
    }).exports;
    const bytes = encoder.encode(JSON.stringify(request));
    const ptr = wasm.reserve(bytes.length);
    new Uint8Array(wasm.memory.buffer, ptr, bytes.length).set(bytes);
    const length = wasm.run();
    return JSON.parse(decoder.decode(new Uint8Array(wasm.memory.buffer, wasm.response(), length)));
  } catch {
    wasm = null;
    return { status: 500, body: { message: "The table couldn't finish that. Please try again." } };
  }
}

const headers = {
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
  "Content-Security-Policy": "default-src 'self'; connect-src 'self' ws: wss:; media-src 'self' blob:; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'",
};

export function tableAsset(method, path) {
  if (!["GET", "HEAD"].includes(method)) return new Response(null, { status: 405 });
  const data = files?.[path];
  if (!data) return new Response(null, { status: 404 });
  const type = path.split(".").at(-1);
  const content = {
    js: "text/javascript; charset=utf-8", css: "text/css; charset=utf-8",
    svg: "image/svg+xml", png: "image/png", html: "text/html; charset=utf-8",
  }[type];
  const body = type === "png" ? Uint8Array.from(atob(data), c => c.charCodeAt(0)) : data;
  return new Response(method === "HEAD" ? null : body, {
    headers: { ...headers, "Content-Type": content },
  });
}

export function waitingForLaptop(method, online) {
  const heading = online ? "The house is opening" : "The house is closed";
  const hint = online ? "Give the table a moment to connect." :
    "Ask your host to open Family Card House on their laptop.";
  const nonce = crypto.randomUUID();
  const page = `<!doctype html>
<html lang="en"><head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="robots" content="noindex">
  <meta property="og:title" content="Family Card House">
  <meta property="og:image" content="https://familycardhouse.com/sunday.png">
  <meta property="og:image:alt" content="The king and queen playing cards at sunset">
  <meta property="og:image:width" content="1200">
  <meta property="og:image:height" content="630">
  <meta name="twitter:card" content="summary_large_image">
  <title>Family Card House</title>
  <style>
    *{box-sizing:border-box}
    body{margin:0;min-height:100dvh;display:grid;place-items:center;padding:18px;
         background:#f8efdf;color:#fff6df;font:17px/1.45 system-ui,sans-serif}
    @media(prefers-color-scheme:dark){body{background:#0c302a}}
    main{width:min(100%,436px);background:#0a4141;border-radius:22px;text-align:center;
         overflow:hidden;box-shadow:0 14px 42px #041c1938;padding-bottom:32px}
    .sunset{height:134px;width:100%;overflow:hidden;position:relative}
    svg{position:absolute;left:50%;transform:translateX(-50%);display:block;height:134px;width:611px}
    h1{margin:.2em .5em 0;font:400 clamp(2rem,7.8vw,2.45rem)/1.1 Georgia,serif;letter-spacing:-.04em}
    p{margin:20px 9% 26px;text-wrap:balance;color:#d2e9db}
    a{display:block;background:#ffcf6d;color:#0b3532;border-radius:9px;
      text-decoration:none;margin:auto 8%;padding:13px 8px;font-size:19px;font-weight:700}
    a:focus-visible{outline:3px solid white;outline-offset:4px}
  </style>
</head><body><main>
  <div class="sunset" aria-hidden="true">${files?.["/valley.svg"] || ""}</div>
  <h1>${heading}</h1>
  <p>${hint}</p>
  <a href="">Check again</a>
  <script nonce="${nonce}">document.querySelector("a").onclick = function(event) {
    event.preventDefault();
    location.reload();
  }</script>
</main></body></html>`;
  return new Response(method === "HEAD" ? null : page, {
    headers: {
      ...headers, "Content-Type": "text/html; charset=utf-8",
      "Content-Security-Policy": headers["Content-Security-Policy"] + `; script-src 'nonce-${nonce}'`,
    },
  });
}
