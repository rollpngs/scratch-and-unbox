// Local dev server for Scratch & Unbox.
//   http://localhost:5173/         -> the game (web/index.html)
//   http://localhost:5173/editor   -> the content editor (tools/editor.html)
// The editor saves through POST /api/save, which writes web/data/game-data.json
// and any uploaded images into web/art/. Only listens on this computer.
const http = require("http");
const fs = require("fs");
const path = require("path");

const PORT = +process.argv[2] || 5173;
const WEB = path.resolve(__dirname, "..", "web");
const DATA_FILE = path.join(WEB, "data", "game-data.json");
const EDITOR = path.join(__dirname, "editor.html");
const TYPES = {
  ".html": "text/html; charset=utf-8", ".json": "application/json; charset=utf-8",
  ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp",
  ".gif": "image/gif", ".js": "text/javascript", ".css": "text/css",
};
const IMAGE_PATH = /^art\/[a-z0-9._-]+\.(png|jpe?g|webp|gif)$/i;

function send(res, code, body, type = "text/plain; charset=utf-8") {
  res.writeHead(code, { "Content-Type": type, "Cache-Control": "no-store" });
  res.end(body);
}

function serveFile(res, file) {
  fs.readFile(file, (err, data) => {
    if (err) return send(res, 404, "Not found");
    send(res, 200, data, TYPES[path.extname(file).toLowerCase()] || "application/octet-stream");
  });
}

function readBody(req, limit, cb) {
  const chunks = [];
  let size = 0;
  req.on("data", c => {
    size += c.length;
    if (size > limit) { req.destroy(); cb(new Error("Upload too large")); return; }
    chunks.push(c);
  });
  req.on("end", () => cb(null, Buffer.concat(chunks).toString("utf8")));
}

function handleSave(req, res) {
  readBody(req, 60 * 1024 * 1024, (err, body) => {
    if (err) return send(res, 413, JSON.stringify({ error: err.message }), TYPES[".json"]);
    let payload;
    try { payload = JSON.parse(body); } catch (e) {
      return send(res, 400, JSON.stringify({ error: "Bad JSON" }), TYPES[".json"]);
    }
    const { data, uploads = {} } = payload;
    if (!data || !Array.isArray(data.items) || !Array.isArray(data.rarities) || !Array.isArray(data.boxes)) {
      return send(res, 400, JSON.stringify({ error: "Missing items, rarities or boxes" }), TYPES[".json"]);
    }
    try {
      for (const [rel, dataUrl] of Object.entries(uploads)) {
        if (!IMAGE_PATH.test(rel)) throw new Error("Bad image path: " + rel);
        const m = /^data:image\/[a-z+]+;base64,(.+)$/i.exec(dataUrl);
        if (!m) throw new Error("Bad image data for " + rel);
        fs.mkdirSync(path.join(WEB, "art"), { recursive: true });
        fs.writeFileSync(path.join(WEB, rel), Buffer.from(m[1], "base64"));
      }
      fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true });
      fs.writeFileSync(DATA_FILE, JSON.stringify(data, null, 2) + "\n");
    } catch (e) {
      return send(res, 500, JSON.stringify({ error: e.message }), TYPES[".json"]);
    }
    console.log(`saved ${data.items.length} items, ${data.boxes.length} boxes, ${Object.keys(uploads).length} new images`);
    send(res, 200, JSON.stringify({ ok: true }), TYPES[".json"]);
  });
}

http.createServer((req, res) => {
  const url = decodeURIComponent(req.url.split("?")[0]);
  if (req.method === "POST" && url === "/api/save") return handleSave(req, res);
  if (req.method !== "GET") return send(res, 405, "Method not allowed");
  if (url === "/editor" || url === "/editor/") return serveFile(res, EDITOR);
  const rel = url === "/" ? "index.html" : url.replace(/^\/+/, "");
  const file = path.resolve(WEB, rel);
  if (!file.startsWith(WEB + path.sep)) return send(res, 403, "Forbidden");
  serveFile(res, file);
}).listen(PORT, "127.0.0.1", () => {
  console.log(`Game:   http://localhost:${PORT}/`);
  console.log(`Editor: http://localhost:${PORT}/editor`);
});
