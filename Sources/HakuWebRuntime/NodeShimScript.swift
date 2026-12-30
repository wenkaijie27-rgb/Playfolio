import Foundation
import HakuCore

public enum NodeShimScript {
    public static func buildDocumentStartScript(
        initialTranslationEnabled: Bool,
        initialSpeed: Double = 1.0,
        initialVolume: Double = 1.0,
        initialMuted: Bool = false,
        initialUpscaleFactor: Int = 1,
        initialUpscaleFilter: String = "off",
        hostArch: String = HardwareProfile.current().isAppleSilicon ? "arm64" : "x86_64",
        manifestJSON: String = "{}",
        entryFilename: String = "./index.html",
        gameRootPath: String = ".",
        customUserScript: String? = nil,
        mountedScriptContents: [(name: String, source: String)] = []
    ) -> String {
        let escapedInit = initialTranslationEnabled ? "true" : "false"
        let clampedSpeed = min(5.0, max(0.5, initialSpeed))
        let clampedVol = min(1.0, max(0.0, initialVolume))
        let escapedMuted = initialMuted ? "true" : "false"
        let clampedFactor = max(0, min(6, initialUpscaleFactor))
        let escapedFilter = initialUpscaleFilter.replacingOccurrences(of: "\"", with: "")
        let escapedArch = hostArch.replacingOccurrences(of: "\"", with: "")
        let escapedEntry = entryFilename
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let escapedGameRootPath = gameRootPath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let safeManifestLiteral: String = {
            if let data = manifestJSON.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) != nil {
                return manifestJSON
            }
            return "{}"
        }()
        let userScriptBlock: String = {
            guard let customUserScript,
                  !customUserScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return ""
            }
            return """
            safeShimCall("customUserScript", undefined, () => {
            \(customUserScript)
            });
            """
        }()
        let mountedScriptsBlock: String = {
            let valid = mountedScriptContents.filter { !$0.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !valid.isEmpty else { return "" }
            let entries = valid.map { pair -> String in
                let safeName = pair.name
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                return """
                safeShimCall("mountedScript:\(safeName)", undefined, () => {
                \(pair.source)
                });
                """
            }.joined(separator: "\n")
            return """
            window.addEventListener("load", () => {
              setTimeout(() => {
            \(entries)
              }, 0);
            });
            """
        }()
        return """
        (function() {
          if (window.__HAKU_INITIALIZED__) return;
          window.__HAKU_INITIALIZED__ = true;
          window.global = window.global || window;

          // Diagnostic log bridge to Playfolio Logs Sheet (rate-limited to prevent flooding)
          let hakuLogCount = 0;
          const postHakuLog = (level, msg) => {
            if (hakuLogCount > 250) return;
            hakuLogCount += 1;
            try {
              const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.hakuLog;
              if (handler) {
                handler.postMessage({ level: String(level || "log"), message: String(msg || "").slice(0, 2000) });
              }
            } catch (_) {}
          };

          // Crash-isolation helper so Playfolio's own tooling can never trigger a game's window.onerror
          const safeShimCall = (label, fallback, fn) => {
            try {
              return fn();
            } catch (e) {
              postHakuLog("warn", "[Playfolio Shim] " + label + ": " + ((e && e.message) ? e.message : String(e)));
              return fallback;
            }
          };

          const formatLogArgs = (args) => args.map((a) => {
            if (a instanceof Error) return a.stack || a.message || String(a);
            if (typeof a === "object" && a !== null) {
              try { return JSON.stringify(a); } catch (_) { return String(a); }
            }
            return String(a);
          }).join(" ");

          window.addEventListener("error", (ev) => {
            const loc = ev.filename ? ` (${ev.filename}:${ev.lineno || 0}:${ev.colno || 0})` : "";
            const errText = ev.error ? (ev.error.stack || ev.error.message || String(ev.error)) : "";
            const detail = errText ? `${ev.message || "Error"}: ${errText}${loc}` : `${ev.message || "Error"}${loc}`;
            postHakuLog("error", detail);
          });
          window.addEventListener("unhandledrejection", (ev) => {
            const r = ev.reason;
            const detail = (r && r.stack) ? r.stack : String(r || "Unhandled rejection");
            postHakuLog("rejection", detail);
          });
          if (typeof console !== "undefined") {
            const origErr = console.error ? console.error.bind(console) : null;
            const origWarn = console.warn ? console.warn.bind(console) : null;
            if (origErr) {
              console.error = function(...args) {
                postHakuLog("error", formatLogArgs(args));
                return origErr(...args);
              };
            }
            if (origWarn) {
              console.warn = function(...args) {
                postHakuLog("warn", formatLogArgs(args));
                return origWarn(...args);
              };
            }
          }

          if (typeof window.gc !== "function") {
            window.gc = () => {};
          }

          const callSyncFS = (op, payload) => {
            const xhr = new XMLHttpRequest();
            xhr.open("POST", "haku-game://game/__haku_fs__/" + op, false);
            xhr.setRequestHeader("Content-Type", "application/json");
            xhr.send(JSON.stringify(payload || {}));
            if (xhr.status >= 200 && xhr.status < 300) {
              return JSON.parse(xhr.responseText || "{}");
            }
            const errMsg = "HakuFS RPC HTTP " + xhr.status + " (" + op + ")";
            postHakuLog("error", errMsg);
            throw new Error(errMsg);
          };

          const base64ToUint8 = (b64) => {
            const bin = atob(b64);
            const arr = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
            return arr;
          };

          const uint8ToLatin1 = (bytes) => {
            const chunkSize = 8192;
            const chunks = [];
            for (let i = 0; i < bytes.length; i += chunkSize) {
              const sub = bytes.subarray ? bytes.subarray(i, Math.min(i + chunkSize, bytes.length)) : bytes.slice(i, i + chunkSize);
              chunks.push(String.fromCharCode.apply(null, sub));
            }
            return chunks.join("");
          };

          const uint8ToBase64 = (bytes) => btoa(uint8ToLatin1(bytes));

          const normalizePathArg = (p) => {
            if (typeof p === "string") return p;
            if (p && typeof URL !== "undefined" && p instanceof URL) {
              try { return decodeURIComponent(p.pathname || ""); } catch (_) { return p.pathname || ""; }
            }
            if (p instanceof Uint8Array || ArrayBuffer.isView(p)) {
              const u8 = new Uint8Array(p.buffer, p.byteOffset, p.byteLength);
              return textDecoder ? textDecoder.decode(u8) : uint8ToLatin1(u8);
            }
            return String(p ?? "");
          };

          // Minimal Node.js Buffer polyfill backed by Uint8Array
          const textEncoder = (typeof TextEncoder !== "undefined") ? new TextEncoder() : null;
          const textDecoder = (typeof TextDecoder !== "undefined") ? new TextDecoder("utf-8") : null;
          const wrapBuffer = (u8) => {
            u8.__isHakuBuffer = true;
            u8.toString = function(enc) {
              const e = String(enc || "utf8").toLowerCase();
              if (e === "base64") return uint8ToBase64(this);
              if (e === "hex") {
                const parts = new Array(this.length);
                for (let i = 0; i < this.length; i++) parts[i] = this[i].toString(16).padStart(2, "0");
                return parts.join("");
              }
              if (e === "latin1" || e === "binary" || e === "ascii") return uint8ToLatin1(this);
              return textDecoder ? textDecoder.decode(this) : uint8ToLatin1(this);
            };
            u8.equals = function(other) {
              if (!other || this.length !== other.length) return false;
              for (let i = 0; i < this.length; i++) if (this[i] !== other[i]) return false;
              return true;
            };
            return u8;
          };
          const HakuBuffer = {
            from: (input, enc) => {
              if (typeof input === "string") {
                const e = String(enc || "utf8").toLowerCase();
                if (e === "base64") return wrapBuffer(base64ToUint8(input));
                if (e === "hex") {
                  const len = Math.floor(input.length / 2);
                  const out = new Uint8Array(len);
                  for (let i = 0; i < len; i++) out[i] = parseInt(input.slice(i * 2, i * 2 + 2), 16) || 0;
                  return wrapBuffer(out);
                }
                if (e === "latin1" || e === "binary" || e === "ascii") {
                  const out = new Uint8Array(input.length);
                  for (let i = 0; i < input.length; i++) out[i] = input.charCodeAt(i) & 0xff;
                  return wrapBuffer(out);
                }
                return wrapBuffer(textEncoder ? textEncoder.encode(input) : new Uint8Array(Array.from(input, (c) => c.charCodeAt(0) & 0xff)));
              }
              if (input instanceof ArrayBuffer) return wrapBuffer(new Uint8Array(input.slice(0)));
              if (ArrayBuffer.isView(input)) return wrapBuffer(new Uint8Array(input.buffer.slice(input.byteOffset, input.byteOffset + input.byteLength)));
              if (Array.isArray(input)) return wrapBuffer(new Uint8Array(input));
              return wrapBuffer(new Uint8Array(0));
            },
            alloc: (size, fill) => {
              const out = new Uint8Array(Math.max(0, Number(size) || 0));
              if (fill !== undefined) out.fill(typeof fill === "number" ? fill : (String(fill).charCodeAt(0) || 0));
              return wrapBuffer(out);
            },
            allocUnsafe: (size) => wrapBuffer(new Uint8Array(Math.max(0, Number(size) || 0))),
            concat: (list, totalLength) => {
              const total = totalLength !== undefined ? Number(totalLength) : list.reduce((s, b) => s + (b ? b.length : 0), 0);
              const out = new Uint8Array(Math.max(0, total));
              let offset = 0;
              for (const b of list) {
                if (!b) continue;
                const copyLen = Math.min(b.length, out.length - offset);
                if (copyLen <= 0) break;
                out.set(b.subarray ? b.subarray(0, copyLen) : b.slice(0, copyLen), offset);
                offset += copyLen;
              }
              return wrapBuffer(out);
            },
            isBuffer: (obj) => !!(obj && obj.__isHakuBuffer),
            byteLength: (str) => textEncoder ? textEncoder.encode(String(str || "")).length : String(str || "").length
          };
          if (typeof window.Buffer === "undefined") {
            window.Buffer = HakuBuffer;
          }

          const pathShim = {
            sep: "/",
            delimiter: ":",
            normalize: (p) => {
              const raw = String(p || "").replace(/\\\\/g, "/");
              if (!raw) return ".";
              const isAbs = raw.startsWith("/");
              const trailingSlash = raw.length > 1 && raw.endsWith("/");
              const segments = raw.split("/");
              const out = [];
              for (let i = 0; i < segments.length; i++) {
                const seg = segments[i];
                if (!seg || seg === ".") continue;
                if (seg === "..") {
                  if (out.length > 0 && out[out.length - 1] !== "..") {
                    out.pop();
                  } else if (!isAbs) {
                    out.push("..");
                  }
                } else {
                  out.push(seg);
                }
              }
              let result = out.join("/");
              if (isAbs) result = "/" + result;
              if (!result) result = isAbs ? "/" : ".";
              else if (trailingSlash && result !== "/") result += "/";
              return result;
            },
            dirname: (p) => {
              let s = String(p || "").replace(/\\\\/g, "/");
              if (!s) return ".";
              while (s.length > 1 && s.endsWith("/")) s = s.slice(0, -1);
              if (s === "/") return "/";
              const idx = s.lastIndexOf("/");
              if (idx < 0) return ".";
              if (idx === 0) return "/";
              return s.slice(0, idx);
            },
            basename: (p, ext) => {
              let s = String(p || "").replace(/\\\\/g, "/");
              while (s.length > 1 && s.endsWith("/")) s = s.slice(0, -1);
              const base = s.slice(s.lastIndexOf("/") + 1);
              if (ext && base.endsWith(ext)) return base.slice(0, -ext.length);
              return base;
            },
            extname: (p) => {
              const base = pathShim.basename(p);
              const idx = base.lastIndexOf(".");
              return idx > 0 ? base.slice(idx) : "";
            },
            isAbsolute: (p) => {
              const s = String(p || "");
              return s.startsWith("/") || /^[A-Za-z]:[\\\\\\/]/.test(s);
            },
            join: (...parts) => {
              const filtered = parts.filter((x) => typeof x === "string" && x.length > 0);
              if (!filtered.length) return ".";
              return pathShim.normalize(filtered.join("/"));
            },
            resolve: (...parts) => {
              let resolved = "";
              for (let i = parts.length - 1; i >= 0; i--) {
                const seg = parts[i];
                if (typeof seg !== "string" || !seg) continue;
                resolved = resolved ? (seg + "/" + resolved) : seg;
                if (pathShim.isAbsolute(seg)) break;
              }
              if (!pathShim.isAbsolute(resolved)) {
                const base = "\(escapedGameRootPath)";
                resolved = resolved ? (base + "/" + resolved) : base;
              }
              return pathShim.normalize(resolved);
            },
            relative: (from, to) => {
              const f = pathShim.resolve(from).replace(/\\/$/, "");
              const t = pathShim.resolve(to);
              return (f && t.startsWith(f + "/")) ? t.slice(f.length + 1) : t;
            },
            parse: (p) => {
              const s = String(p || "");
              const ext = pathShim.extname(s);
              const base = pathShim.basename(s);
              const name = ext ? base.slice(0, -ext.length) : base;
              const dir = pathShim.dirname(s);
              return { root: pathShim.isAbsolute(s) ? "/" : "", dir, base, ext, name };
            },
            format: (obj) => {
              const o = obj || {};
              const base = o.base || ((o.name || "") + (o.ext || ""));
              return o.dir ? pathShim.join(o.dir, base) : base;
            }
          };
          pathShim.posix = pathShim;
          pathShim.win32 = pathShim;

          const makeStatObj = (res) => ({
            size: res.size || 0,
            mtimeMs: res.mtimeMs || 0,
            mtime: new Date(res.mtimeMs || 0),
            isDirectory: () => !!res.isDirectory,
            isFile: () => !res.isDirectory,
            isSymbolicLink: () => false
          });

          const makeDirentObj = (d) => ({
            name: String((d && d.name) || ""),
            isDirectory: () => !!(d && d.isDirectory),
            isFile: () => !(d && d.isDirectory),
            isSymbolicLink: () => false,
            isBlockDevice: () => false,
            isCharacterDevice: () => false,
            isFIFO: () => false,
            isSocket: () => false
          });

          const encodeWritePayload = (p, data, opts) => {
            const payload = { path: normalizePathArg(p) };
            const enc = typeof opts === "string" ? opts.toLowerCase() : (opts && typeof opts.encoding === "string" ? opts.encoding.toLowerCase() : null);
            if (typeof data === "string") {
              if (enc === "base64") {
                payload.base64 = data;
              } else if (enc === "hex" || enc === "latin1" || enc === "binary" || enc === "ascii") {
                payload.base64 = uint8ToBase64(HakuBuffer.from(data, enc));
              } else {
                payload.text = data;
              }
            } else if (data instanceof Uint8Array || ArrayBuffer.isView(data)) {
              payload.base64 = uint8ToBase64(new Uint8Array(data.buffer, data.byteOffset, data.byteLength));
            } else {
              payload.text = String(data ?? "");
            }
            return payload;
          };

          const fsShim = {
            constants: { F_OK: 0, R_OK: 4, W_OK: 2, X_OK: 1 },
            existsSync: (p) => !!callSyncFS("existsSync", { path: normalizePathArg(p) }).exists,
            accessSync: (p) => {
              const pathStr = normalizePathArg(p);
              if (!callSyncFS("existsSync", { path: pathStr }).exists) {
                const err = new Error("ENOENT: no such file or directory, access '" + pathStr + "'");
                err.code = "ENOENT";
                throw err;
              }
            },
            realpathSync: (p) => pathShim.resolve(normalizePathArg(p)),
            chmodSync: () => {},
            utimesSync: () => {},
            watch: () => ({ close: () => {}, on: () => {} }),
            watchFile: () => {},
            unwatchFile: () => {},
            mkdirSync: (p) => {
              const res = callSyncFS("mkdirSync", { path: normalizePathArg(p) });
              if (!res.ok) throw new Error(res.error || "mkdirSync failed");
            },
            readdirSync: (p, opts) => {
              const res = callSyncFS("readdirSync", { path: normalizePathArg(p) });
              if (!res.ok) throw new Error(res.error || "readdirSync failed");
              if (opts && typeof opts === "object" && opts.withFileTypes) {
                const list = Array.isArray(res.dirents) ? res.dirents : (res.entries || []).map((name) => ({ name, isDirectory: false }));
                return list.map(makeDirentObj);
              }
              return res.entries || [];
            },
            statSync: (p) => {
              const res = callSyncFS("statSync", { path: normalizePathArg(p) });
              if (!res.ok) {
                const err = new Error(res.error || "statSync failed");
                err.code = "ENOENT";
                throw err;
              }
              return makeStatObj(res);
            },
            lstatSync: (p) => fsShim.statSync(p),
            readFileSync: (p, opts) => {
              const encRaw = typeof opts === "string" ? opts : (opts && opts.encoding) || null;
              const enc = encRaw ? String(encRaw).toLowerCase() : null;
              const res = callSyncFS("readFileSync", { path: normalizePathArg(p), encoding: enc });
              if (!res.ok) {
                const err = new Error(res.error || "readFileSync failed");
                err.code = "ENOENT";
                throw err;
              }
              if (enc === "utf8" || enc === "utf-8") return res.text ?? "";
              if (enc === "base64") return res.base64 ?? "";
              const buf = wrapBuffer(base64ToUint8(res.base64 || ""));
              if (enc) return buf.toString(enc);
              return buf;
            },
            writeFileSync: (p, data, opts) => {
              const res = callSyncFS("writeFileSync", encodeWritePayload(p, data, opts));
              if (!res.ok) throw new Error(res.error || "writeFileSync failed");
            },
            appendFileSync: (p, data, opts) => {
              const res = callSyncFS("appendFileSync", encodeWritePayload(p, data, opts));
              if (!res.ok) throw new Error(res.error || "appendFileSync failed");
            },
            renameSync: (oldP, newP) => {
              const res = callSyncFS("renameSync", { path: normalizePathArg(oldP), dest: normalizePathArg(newP) });
              if (!res.ok) throw new Error(res.error || "renameSync failed");
            },
            copyFileSync: (src, dst) => {
              const res = callSyncFS("copyFileSync", { path: normalizePathArg(src), dest: normalizePathArg(dst) });
              if (!res.ok) throw new Error(res.error || "copyFileSync failed");
            },
            unlinkSync: (p) => {
              const res = callSyncFS("unlinkSync", { path: normalizePathArg(p) });
              if (!res.ok) throw new Error(res.error || "unlinkSync failed");
            },
            rmdirSync: (p) => {
              const res = callSyncFS("rmdirSync", { path: normalizePathArg(p) });
              if (!res.ok) throw new Error(res.error || "rmdirSync failed");
            },
            rmSync: (p) => {
              const res = callSyncFS("rmSync", { path: normalizePathArg(p) });
              if (!res.ok) throw new Error(res.error || "rmSync failed");
            },
            exists: (p, cb) => { Promise.resolve().then(() => cb && cb(fsShim.existsSync(p))); },
            access: (p, mode, cb) => {
              const fn = typeof mode === "function" ? mode : cb;
              Promise.resolve().then(() => {
                try { fsShim.accessSync(p); fn && fn(null); } catch (e) { fn && fn(e); }
              });
            },
            readFile: (p, opts, cb) => {
              const fn = typeof opts === "function" ? opts : cb;
              const o = typeof opts === "function" ? undefined : opts;
              Promise.resolve().then(() => {
                try { fn && fn(null, fsShim.readFileSync(p, o)); } catch (e) { fn && fn(e); }
              });
            },
            writeFile: (p, data, opts, cb) => {
              const fn = typeof opts === "function" ? opts : cb;
              const o = typeof opts === "function" ? undefined : opts;
              Promise.resolve().then(() => {
                try { fsShim.writeFileSync(p, data, o); fn && fn(null); } catch (e) { fn && fn(e); }
              });
            },
            stat: (p, cb) => {
              Promise.resolve().then(() => {
                try { fnCall(cb, null, fsShim.statSync(p)); } catch (e) { fnCall(cb, e); }
              });
            },
            lstat: (p, cb) => fsShim.stat(p, cb),
            readdir: (p, opts, cb) => {
              const fn = typeof opts === "function" ? opts : cb;
              const o = typeof opts === "function" ? undefined : opts;
              Promise.resolve().then(() => {
                try { fn && fn(null, fsShim.readdirSync(p, o)); } catch (e) { fn && fn(e); }
              });
            },
            mkdir: (p, opts, cb) => {
              const fn = typeof opts === "function" ? opts : cb;
              Promise.resolve().then(() => {
                try { fsShim.mkdirSync(p); fn && fn(null); } catch (e) { fn && fn(e); }
              });
            },
            unlink: (p, cb) => {
              Promise.resolve().then(() => {
                try { fsShim.unlinkSync(p); fnCall(cb, null); } catch (e) { fnCall(cb, e); }
              });
            },
            rename: (o, n, cb) => {
              Promise.resolve().then(() => {
                try { fsShim.renameSync(o, n); fnCall(cb, null); } catch (e) { fnCall(cb, e); }
              });
            },
            promises: {
              readFile: (p, o) => new Promise((res, rej) => { try { res(fsShim.readFileSync(p, o)); } catch (e) { rej(e); } }),
              writeFile: (p, d, o) => new Promise((res, rej) => { try { fsShim.writeFileSync(p, d, o); res(); } catch (e) { rej(e); } }),
              stat: (p) => new Promise((res, rej) => { try { res(fsShim.statSync(p)); } catch (e) { rej(e); } }),
              readdir: (p, o) => new Promise((res, rej) => { try { res(fsShim.readdirSync(p, o)); } catch (e) { rej(e); } }),
              mkdir: (p) => new Promise((res, rej) => { try { fsShim.mkdirSync(p); res(); } catch (e) { rej(e); } }),
              unlink: (p) => new Promise((res, rej) => { try { fsShim.unlinkSync(p); res(); } catch (e) { rej(e); } }),
              access: (p) => new Promise((res, rej) => { try { fsShim.accessSync(p); res(); } catch (e) { rej(e); } })
            }
          };
          const fnCall = (fn, ...args) => { if (typeof fn === "function") fn(...args); };

          class HakuEventEmitter {
            constructor() { this._events = Object.create(null); }
            on(ev, fn) { (this._events[ev] = this._events[ev] || []).push(fn); return this; }
            addListener(ev, fn) { return this.on(ev, fn); }
            once(ev, fn) {
              const wrap = (...args) => { this.removeListener(ev, wrap); fn.apply(this, args); };
              return this.on(ev, wrap);
            }
            off(ev, fn) { return this.removeListener(ev, fn); }
            removeListener(ev, fn) {
              const list = this._events[ev];
              if (list) this._events[ev] = list.filter((f) => f !== fn);
              return this;
            }
            removeAllListeners(ev) {
              if (ev) delete this._events[ev]; else this._events = Object.create(null);
              return this;
            }
            emit(ev, ...args) {
              const list = this._events[ev];
              if (!list || !list.length) return false;
              list.slice().forEach((fn) => fn.apply(this, args));
              return true;
            }
          }

          const processShim = {
            platform: "darwin",
            arch: "\(escapedArch)",
            cwd: () => "\(escapedGameRootPath)",
            execPath: "\(escapedEntry)",
            version: "v18.0.0",
            argv: ["nw", "\(escapedEntry)"],
            mainModule: { filename: "\(escapedEntry)" },
            versions: { node: "18.0.0", nw: "0.70.0", "node-webkit": "0.70.0" },
            env: {},
            stdout: { write: () => {} },
            stderr: { write: () => {} },
            memoryUsage: () => ({ rss: 0, heapTotal: 0, heapUsed: 0, external: 0 }),
            uptime: () => origPerfNow() / 1000,
            nextTick: (fn, ...args) => Promise.resolve().then(() => fn(...args)),
            hrtime: (prev) => {
              const now = (typeof performance !== "undefined" && performance.now) ? performance.now() : Date.now();
              const sec = Math.floor(now / 1000);
              const nsec = Math.floor((now % 1000) * 1e6);
              if (!prev) return [sec, nsec];
              let ds = sec - prev[0];
              let dn = nsec - prev[1];
              if (dn < 0) { ds -= 1; dn += 1e9; }
              return [ds, dn];
            },
            exit: () => window.close(),
            on: () => processShim,
            once: () => processShim,
            addListener: () => processShim,
            off: () => processShim,
            emit: () => false,
            removeListener: () => processShim
          };

          class HakuMenu {
            constructor(opts) {
              this.type = (opts && opts.type) || "contextmenu";
              this.items = [];
            }
            append(item) { this.items.push(item); }
            insert(item, i) { this.items.splice(i, 0, item); }
            remove(item) {
              const idx = this.items.indexOf(item);
              if (idx >= 0) this.items.splice(idx, 1);
            }
            removeAt(i) { this.items.splice(i, 1); }
            popup() {}
            createMacBuiltin(appName, opts) { this._macBuiltin = { appName, opts }; }
          }
          class HakuMenuItem {
            constructor(opts) { Object.assign(this, opts || {}); }
          }
          class HakuShortcut extends HakuEventEmitter {
            constructor(opts) { super(); Object.assign(this, opts || {}); }
          }

          let parsedManifest = {};
          try { parsedManifest = \(safeManifestLiteral); } catch (_) { parsedManifest = {}; }

          const nwWin = new HakuEventEmitter();
          nwWin.menu = null;
          nwWin.x = 0;
          nwWin.y = 0;
          nwWin.isFullscreen = false;
          nwWin.isKioskMode = false;
          nwWin.isAlwaysOnTop = false;
          nwWin.isTransparent = false;
          nwWin.zoomLevel = 0;
          nwWin.window = window;
          nwWin.isDevToolsOpen = () => false;
          Object.defineProperties(nwWin, {
            title: {
              configurable: true,
              enumerable: true,
              get() { return document.title || ""; },
              set(v) { document.title = String(v || ""); }
            },
            width: {
              configurable: true,
              enumerable: true,
              get() { return window.innerWidth || 816; },
              set() {}
            },
            height: {
              configurable: true,
              enumerable: true,
              get() { return window.innerHeight || 624; },
              set() {}
            }
          });
          Object.assign(nwWin, {
            showDevTools: () => {},
            closeDevTools: () => {},
            enterFullscreen: () => { nwWin.isFullscreen = true; document.documentElement.requestFullscreen?.(); },
            leaveFullscreen: () => { nwWin.isFullscreen = false; document.exitFullscreen?.(); },
            toggleFullscreen: () => { nwWin.isFullscreen ? nwWin.leaveFullscreen() : nwWin.enterFullscreen(); },
            enterKioskMode: () => { nwWin.isKioskMode = true; nwWin.enterFullscreen(); },
            leaveKioskMode: () => { nwWin.isKioskMode = false; nwWin.leaveFullscreen(); },
            close: () => window.close(),
            reload: () => window.location.reload(),
            reloadIgnoringCache: () => window.location.reload(),
            setMinimumSize: () => {},
            setMaximumSize: () => {},
            setResizable: () => {},
            setAlwaysOnTop: (v) => { nwWin.isAlwaysOnTop = !!v; },
            setShowInTaskbar: () => {},
            setVisibleOnAllWorkspaces: () => {},
            setBadgeLabel: () => {},
            requestAttention: () => {},
            setProgressBar: () => {},
            setShadow: () => {},
            eval: () => {},
            cookies: {
              get: (d, cb) => { if (typeof cb === "function") cb(null); },
              getAll: (d, cb) => { if (typeof cb === "function") cb([]); },
              set: (d, cb) => { if (typeof cb === "function") cb(null); },
              remove: (d, cb) => { if (typeof cb === "function") cb(null); }
            },
            setPosition: () => {},
            resizeTo: () => {},
            resizeBy: () => {},
            moveTo: () => {},
            moveBy: () => {},
            maximize: () => {},
            unmaximize: () => {},
            minimize: () => {},
            restore: () => {},
            focus: () => {},
            blur: () => {},
            show: () => {},
            hide: () => {},
            capturePage: (cb) => { if (typeof cb === "function") cb(""); }
          });

          // Prevent Community_Basic.js / YEP_CoreEngine.js window resize/move calls from throwing or jittering
          window.moveBy = () => {};
          window.resizeBy = () => {};
          window.moveTo = () => {};
          window.resizeTo = () => {};

          const nwScreen = {
            Init: () => {},
            screens: [{
              id: 0,
              bounds: { x: 0, y: 0, width: (window.screen && screen.width) || 1920, height: (window.screen && screen.height) || 1080 },
              work_area: { x: 0, y: 0, width: (window.screen && screen.availWidth) || 1920, height: (window.screen && screen.availHeight) || 1080 },
              scaleFactor: window.devicePixelRatio || 1
            }],
            on: () => {},
            removeListener: () => {}
          };

          const nwClipboard = {
            get: () => ({ get: () => "", set: () => {}, clear: () => {} })
          };

          window.process = window.process || processShim;
          window.nw = window.nw || {
            App: {
              dataPath: "save",
              argv: [],
              fullArgv: [],
              filteredArgv: [],
              manifest: parsedManifest,
              quit: () => window.close(),
              closeAllWindows: () => window.close(),
              clearCache: () => {},
              registerGlobalHotKey: () => {},
              unregisterGlobalHotKey: () => {},
              addOriginAccessWhitelistEntry: () => {},
              removeOriginAccessWhitelistEntry: () => {},
              getProxyForURL: () => "DIRECT",
              on: () => {}
            },
            Window: {
              get: () => nwWin,
              open: (url, opts, cb) => {
                if (typeof cb === "function") cb(nwWin);
                return nwWin;
              }
            },
            Menu: HakuMenu,
            MenuItem: HakuMenuItem,
            Shortcut: HakuShortcut,
            Screen: nwScreen,
            Clipboard: nwClipboard,
            Shell: { openExternal: () => {}, openItem: () => {}, showItemInFolder: () => {} }
          };

          const makeDeterministicHash = () => {
            const state = [0x811c9dc5, 0x01000193, 0x9e3779b9, 0x85ebca6b, 0xc2b2ae35, 0x27d4eb2f, 0x165667b1, 0xd3a2646c];
            const mixByte = (b, idx) => {
              for (let i = 0; i < state.length; i++) {
                let h = (state[i] ^ (b + idx + i * 31)) >>> 0;
                h = Math.imul(h, 0x01000193) >>> 0;
                state[i] = ((h << (i + 3)) | (h >>> (32 - (i + 3)))) >>> 0;
              }
            };
            let count = 0;
            const hasher = {
              update(data, enc) {
                const buf = HakuBuffer.from(data ?? "", enc);
                for (let i = 0; i < buf.length; i++) mixByte(buf[i], count++);
                return hasher;
              },
              digest(outEnc) {
                const out = new Uint8Array(32);
                for (let i = 0; i < 8; i++) {
                  const v = state[i] >>> 0;
                  out[i * 4] = (v >>> 24) & 0xff;
                  out[i * 4 + 1] = (v >>> 16) & 0xff;
                  out[i * 4 + 2] = (v >>> 8) & 0xff;
                  out[i * 4 + 3] = v & 0xff;
                }
                const wrapped = wrapBuffer(out);
                return outEnc ? wrapped.toString(outEnc) : wrapped;
              }
            };
            return hasher;
          };

          const childProcessStub = {
            exec: (cmd, opts, cb) => {
              const fn = typeof opts === "function" ? opts : cb;
              if (typeof fn === "function") Promise.resolve().then(() => fn(null, "", ""));
              return new HakuEventEmitter();
            },
            execSync: () => HakuBuffer.alloc(0),
            execFile: (file, args, opts, cb) => {
              const fn = [args, opts, cb].find((x) => typeof x === "function");
              if (typeof fn === "function") Promise.resolve().then(() => fn(null, "", ""));
              return new HakuEventEmitter();
            },
            spawn: () => {
              const proc = new HakuEventEmitter();
              proc.stdout = new HakuEventEmitter();
              proc.stderr = new HakuEventEmitter();
              proc.stdin = { write: () => {}, end: () => {} };
              proc.kill = () => {};
              return proc;
            },
            fork: () => {
              const proc = new HakuEventEmitter();
              proc.send = () => {};
              proc.kill = () => {};
              return proc;
            }
          };

          const moduleMap = {
            fs: fsShim,
            "fs/promises": fsShim.promises,
            path: pathShim,
            os: {
              platform: () => "darwin",
              arch: () => "\(escapedArch)",
              homedir: () => ".",
              tmpdir: () => "/tmp",
              EOL: "\\n"
            },
            events: Object.assign(HakuEventEmitter, { EventEmitter: HakuEventEmitter }),
            url: {
              parse: (u) => {
                try {
                  const parsed = new URL(String(u), window.location.href);
                  return { href: parsed.href, protocol: parsed.protocol, host: parsed.host, hostname: parsed.hostname, port: parsed.port, pathname: parsed.pathname, search: parsed.search, hash: parsed.hash };
                } catch (_) {
                  return { href: String(u), pathname: String(u) };
                }
              },
              format: (obj) => (obj && obj.href) || "",
              URL: window.URL
            },
            util: {
              format: (...args) => formatLogArgs(args),
              inspect: (v) => String(v),
              promisify: (fn) => (...args) => new Promise((res, rej) => fn(...args, (err, val) => err ? rej(err) : res(val))),
              inherits: (ctor, superCtor) => { ctor.prototype = Object.create(superCtor.prototype); ctor.prototype.constructor = ctor; }
            },
            querystring: {
              parse: (s) => Object.fromEntries(new URLSearchParams(String(s || ""))),
              stringify: (o) => new URLSearchParams(o || {}).toString()
            },
            crypto: {
              randomBytes: (n) => {
                const buf = HakuBuffer.alloc(n);
                if (window.crypto && window.crypto.getRandomValues) window.crypto.getRandomValues(buf);
                return buf;
              },
              createHash: () => makeDeterministicHash()
            },
            child_process: childProcessStub,
            buffer: { Buffer: HakuBuffer },
            process: processShim,
            "nw.gui": window.nw
          };

          if (typeof window.require !== "function") {
            window.require = function(name) {
              const raw = String(name || "");
              const stripped = raw.startsWith("node:") ? raw.slice(5) : raw;
              if (moduleMap[raw]) return moduleMap[raw];
              if (moduleMap[stripped]) return moduleMap[stripped];
              if ((raw.startsWith("./") || raw.startsWith("../") || raw.startsWith("/")) && raw.toLowerCase().endsWith(".json")) {
                try {
                  return JSON.parse(fsShim.readFileSync(raw, "utf8"));
                } catch (e) {
                  postHakuLog("warn", "[WebRuntime] Failed JSON require '" + raw + "': " + ((e && e.message) ? e.message : String(e)));
                  return {};
                }
              }
              postHakuLog("warn", "[WebRuntime] Stubbed unsupported require: " + raw);
              return {};
            };
          }

          // Fractional Speed Controller (0.5x - 5.0x safe cap) + rolling 1s FPS telemetry
          // Covers rAF, performance.now(), Date.now(), setTimeout(), and setInterval() monotonically.
          let speedMult = \(clampedSpeed);
          const origPerfNow = (typeof performance !== "undefined" && performance.now)
            ? performance.now.bind(performance)
            : () => 0;
          const origDateNow = Date.now.bind(Date);
          const origSetTimeout = window.setTimeout.bind(window);
          const origSetInterval = window.setInterval.bind(window);
          const origRAF = window.requestAnimationFrame.bind(window);
          const origCAF = (typeof window.cancelAnimationFrame === "function")
            ? window.cancelAnimationFrame.bind(window)
            : () => {};

          let perfRealBase = origPerfNow();
          let perfVirtBase = perfRealBase;
          let dateRealBase = origDateNow();
          let dateVirtBase = dateRealBase;

          const getVirtualPerfNow = () => {
            const nowR = origPerfNow();
            return perfVirtBase + Math.max(0, nowR - perfRealBase) * speedMult;
          };
          const getVirtualDateNow = () => {
            const nowR = origDateNow();
            return Math.floor(dateVirtBase + Math.max(0, nowR - dateRealBase) * speedMult);
          };
          const rebaseVirtualClocks = (nextSpeed) => {
            const nowPR = origPerfNow();
            const nowDR = origDateNow();
            perfVirtBase = perfVirtBase + Math.max(0, nowPR - perfRealBase) * speedMult;
            perfRealBase = nowPR;
            dateVirtBase = dateVirtBase + Math.max(0, nowDR - dateRealBase) * speedMult;
            dateRealBase = nowDR;
            speedMult = nextSpeed;
          };

          if (typeof performance !== "undefined" && typeof performance.now === "function") {
            performance.now = getVirtualPerfNow;
          }
          Date.now = getVirtualDateNow;

          window.setTimeout = function(fn, delay, ...rest) {
            const d = Number(delay) || 0;
            const scaledDelay = (speedMult !== 1.0 && d >= 4) ? Math.max(1, d / speedMult) : delay;
            return origSetTimeout(fn, scaledDelay, ...rest);
          };
          window.setInterval = function(fn, delay, ...rest) {
            const d = Number(delay) || 0;
            const scaledDelay = (speedMult !== 1.0 && d >= 4) ? Math.max(4, d / speedMult) : delay;
            return origSetInterval(fn, scaledDelay, ...rest);
          };

          let rafAccum = 0;
          let lastStepTs = -1;
          let stepsForTs = 1;
          let suppressNestedRAF = false;
          let fpsWindowStart = origPerfNow();
          let fpsFrameCount = 0;
          let lastFpsTs = -1;
          const recordFrameTelemetry = (ts) => {
            if (ts !== undefined && ts === lastFpsTs) return;
            if (ts !== undefined) lastFpsTs = ts;
            fpsFrameCount += 1;
            const now = origPerfNow();
            const elapsed = now - fpsWindowStart;
            if (elapsed >= 1000) {
              const measured = (fpsFrameCount * 1000) / elapsed;
              fpsFrameCount = 0;
              fpsWindowStart = now;
              try {
                window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.hakuTelemetry && window.webkit.messageHandlers.hakuTelemetry.postMessage({ fps: measured });
              } catch (_) {}
            }
          };

          let nextRafId = 1;
          const rafMap = new Map();
          window.cancelAnimationFrame = function(id) {
            if (rafMap.has(id)) {
              const realId = rafMap.get(id);
              rafMap.delete(id);
              return origCAF(realId);
            }
            return origCAF(id);
          };

          window.requestAnimationFrame = function(cb) {
            if (suppressNestedRAF) return 0;
            const extId = nextRafId++;
            const scheduleNext = () => {
              const realId = origRAF(function hakuTick(ts) {
                if (!rafMap.has(extId)) return;
                recordFrameTelemetry(ts);
                const virtTs = getVirtualPerfNow();
                if (speedMult === 1.0) {
                  rafMap.delete(extId);
                  cb(virtTs);
                  return;
                }
                if (speedMult < 1.0) {
                  if (ts !== lastStepTs) {
                    lastStepTs = ts;
                    rafAccum += speedMult;
                  }
                  if (rafAccum < 1.0) {
                    scheduleNext();
                    return;
                  }
                  if (rafAccum >= 1.0) rafAccum -= 1.0;
                  rafMap.delete(extId);
                  cb(virtTs);
                  return;
                }

                // Fast-forward (> 1.0x up to 5.0x)
                if (ts !== lastStepTs) {
                  lastStepTs = ts;
                  rafAccum += speedMult;
                  stepsForTs = Math.max(1, Math.min(5, Math.floor(rafAccum)));
                  rafAccum = Math.max(0, rafAccum - stepsForTs);
                }
                rafMap.delete(extId);
                cb(virtTs);
                if (stepsForTs > 1) {
                  suppressNestedRAF = true;
                  try {
                    for (let i = 1; i < stepsForTs; i++) {
                      cb(virtTs + i * 3);
                    }
                  } finally {
                    suppressNestedRAF = false;
                  }
                }
              });
              rafMap.set(extId, realId);
            };
            scheduleNext();
            return extId;
          };

          // Audio Volume & Mute Controller (Web Audio API + HTMLAudio/Video + RPG Maker WebAudio)
          let hakuVolume = \(clampedVol);
          let hakuMuted = \(escapedMuted);
          const trackedContexts = [];

          const applyAudioState = () => safeShimCall("applyAudioState", undefined, () => {
            const gainVal = hakuMuted ? 0 : hakuVolume;
            for (const ctx of trackedContexts) {
              try {
                if (ctx.__hakuMasterGain) {
                  ctx.__hakuMasterGain.gain.value = gainVal;
                }
              } catch (_) {}
            }
            try {
              document.querySelectorAll("audio, video").forEach((el) => {
                el.muted = hakuMuted;
                el.volume = hakuVolume;
              });
            } catch (_) {}
            if (trackedContexts.length === 0) {
              try {
                if (typeof WebAudio !== "undefined" && WebAudio !== null && typeof WebAudio._masterVolume !== "undefined") {
                  WebAudio._masterVolume = gainVal;
                }
              } catch (_) {}
            }
          });

          const resumeSuspendedAudioContexts = () => {
            for (const ctx of trackedContexts) {
              try {
                if (ctx && ctx.state === "suspended" && typeof ctx.resume === "function") {
                  ctx.resume().catch(() => {});
                }
              } catch (_) {}
            }
          };
          window.addEventListener("pointerdown", resumeSuspendedAudioContexts, { passive: true });
          window.addEventListener("keydown", resumeSuspendedAudioContexts, { passive: true });

          const wrapAudioContext = (OrigCtx) => {
            if (!OrigCtx || OrigCtx.__hakuWrapped) return OrigCtx;
            const Wrapped = function(...args) {
              const ctx = new OrigCtx(...args);
              try {
                const gain = ctx.createGain();
                gain.gain.value = hakuMuted ? 0 : hakuVolume;
                gain.connect(ctx.destination);
                ctx.__hakuMasterGain = gain;
                trackedContexts.push(ctx);
              } catch (_) {}
              return ctx;
            };
            Wrapped.prototype = OrigCtx.prototype;
            Wrapped.__hakuWrapped = true;
            return Wrapped;
          };

          if (typeof window.AudioContext === "function") {
            window.AudioContext = wrapAudioContext(window.AudioContext);
          }
          if (typeof window.webkitAudioContext === "function") {
            window.webkitAudioContext = wrapAudioContext(window.webkitAudioContext);
          }
          if (typeof AudioNode !== "undefined" && AudioNode.prototype && !AudioNode.prototype.__hakuConnectWrapped) {
            const origConnect = AudioNode.prototype.connect;
            AudioNode.prototype.connect = function(dest, ...rest) {
              if (dest && dest.context && dest === dest.context.destination &&
                  this !== dest.context.__hakuMasterGain && dest.context.__hakuMasterGain) {
                return origConnect.call(this, dest.context.__hakuMasterGain, ...rest);
              }
              return origConnect.call(this, dest, ...rest);
            };
            const origDisconnect = AudioNode.prototype.disconnect;
            if (typeof origDisconnect === "function") {
              AudioNode.prototype.disconnect = function(dest, ...rest) {
                if (dest && dest.context && dest === dest.context.destination &&
                    this !== dest.context.__hakuMasterGain && dest.context.__hakuMasterGain) {
                  try {
                    return origDisconnect.call(this, dest.context.__hakuMasterGain, ...rest);
                  } catch (_) {
                    return undefined;
                  }
                }
                return origDisconnect.call(this, dest, ...rest);
              };
            }
            AudioNode.prototype.__hakuConnectWrapped = true;
          }
          if (typeof HTMLMediaElement !== "undefined" && HTMLMediaElement.prototype && !HTMLMediaElement.prototype.__hakuPlayWrapped) {
            const origPlay = HTMLMediaElement.prototype.play;
            HTMLMediaElement.prototype.play = function(...args) {
              try {
                this.muted = hakuMuted;
                this.volume = hakuVolume;
              } catch (_) {}
              return origPlay.apply(this, args);
            };
            HTMLMediaElement.prototype.__hakuPlayWrapped = true;
          }

          // MTool live dictionary translation hook
          let translateEnabled = \(escapedInit);
          const translateString = (raw) => {
            if (!translateEnabled || typeof raw !== "string" || !raw.trim()) return raw;
            try {
              const xhr = new XMLHttpRequest();
              xhr.open("POST", "haku-game://game/__haku_translate__/lookup", false);
              xhr.setRequestHeader("Content-Type", "application/json");
              xhr.send(JSON.stringify({ text: raw }));
              if (xhr.status >= 200 && xhr.status < 300) {
                const res = JSON.parse(xhr.responseText || "{}");
                if (res.hit && res.translated) return res.translated;
              }
            } catch (_) {}
            return raw;
          };

          // Live dialogue bridge (zero-OCR direct extraction for Playfolio Live Translator 2.0)
          let hakuDialogueQueue = [];
          let hakuDialogueSpeaker = "";
          let hakuDialogueTimer = 0;
          let hakuLastDialogue = "";
          const emitHakuDialogue = (rawText, speaker) => safeShimCall("emitHakuDialogue", undefined, () => {
            if (typeof rawText !== "string") return;
            const cleaned = rawText.trim();
            if (!cleaned) return;
            if (typeof speaker === "string" && speaker.trim()) {
              hakuDialogueSpeaker = speaker.trim();
            }
            hakuDialogueQueue.push(cleaned);
            if (hakuDialogueTimer) clearTimeout(hakuDialogueTimer);
            hakuDialogueTimer = setTimeout(() => {
              hakuDialogueTimer = 0;
              const joined = hakuDialogueQueue.splice(0, hakuDialogueQueue.length).join("\\n").trim();
              const sp = hakuDialogueSpeaker;
              hakuDialogueSpeaker = "";
              if (!joined || joined === hakuLastDialogue) return;
              hakuLastDialogue = joined;
              try {
                const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.hakuDialogue;
                if (handler) {
                  handler.postMessage({ engine: "WKWebView", speaker: sp, text: joined.slice(0, 4000) });
                }
              } catch (_) {}
            }, 120);
          });

          const installRPGMakerHooks = () => safeShimCall("installRPGMakerHooks", undefined, () => {
            if (typeof Game_Message !== "undefined" && Game_Message !== null && Game_Message.prototype && !Game_Message.prototype.__hakuHooked) {
              const origAdd = Game_Message.prototype.add;
              if (typeof origAdd === "function") {
                Game_Message.prototype.add = function(text) {
                  try {
                    const speaker = (typeof this.speakerName === "function") ? String(this.speakerName() || "") : "";
                    emitHakuDialogue(String(text ?? ""), speaker);
                  } catch (_) {}
                  return origAdd.call(this, translateString(text));
                };
              }
              Game_Message.prototype.__hakuHooked = true;
            }
            if (typeof Window_Base !== "undefined" && Window_Base !== null && Window_Base.prototype && !Window_Base.prototype.__hakuHooked) {
              const origDraw = Window_Base.prototype.drawText;
              if (typeof origDraw === "function") {
                Window_Base.prototype.drawText = function(text, x, y, maxWidth, align) {
                  return origDraw.call(this, translateString(text), x, y, maxWidth, align);
                };
              }
              Window_Base.prototype.__hakuHooked = true;
            }
            // Optional TyranoScript live dialogue hook
            const kagText = window.tyrano && window.tyrano.plugin && window.tyrano.plugin.kag && window.tyrano.plugin.kag.tag && window.tyrano.plugin.kag.tag.text;
            if (kagText && typeof kagText.start === "function" && !kagText.__hakuHooked) {
              const origStart = kagText.start;
              kagText.start = function(pm) {
                try {
                  if (pm && typeof pm.val === "string") {
                    const sp = (typeof pm.chara_name === "string") ? pm.chara_name : "";
                    emitHakuDialogue(pm.val, sp);
                  }
                } catch (_) {}
                return origStart.call(this, pm);
              };
              kagText.__hakuHooked = true;
            }
          });

          // Native WebGL2 In-Canvas Upscaler (AMD FSR 1.0 EASU+RCAS & Sharp-Bilinear, Default OFF 1x)
          let upscaleFactor = \(clampedFactor);
          let upscaleMode = "\(escapedFilter)";
          let upscaleOverlay = null;
          let upscaleGL = null;
          let upscaleState = null;
          let upscaleRAF = 0;
          let widthLimit = 0, lastReport = "";
          const reportDisplay = (state, canvas, ww=0, wh=0, dw=0, dh=0) => {
            const modeCode = state === 5 ? 0 : (upscaleMode === "pixel" ? 2 : 1);
            const limitCode = state === 5 ? 0 : widthLimit;
            const payload = [state, modeCode, limitCode,
                             canvas?.width || 0, canvas?.height || 0, ww, wh, dw, dh];
            const key = payload.join(",");
            if (lastReport === key) return;
            lastReport = key;
            window.webkit?.messageHandlers?.hakuTelemetry?.postMessage(payload);
          };

          const findMainGameCanvas = () => {
            const candidates = Array.from(document.querySelectorAll("canvas")).filter((c) => c !== upscaleOverlay && c.width >= 160 && c.height >= 120);
            return candidates.sort((a, b) => (b.width * b.height) - (a.width * a.height))[0] || null;
          };

          const stopWebUpscaler = () => safeShimCall("stopWebUpscaler", undefined, () => {
            lastReport = "";
            if (upscaleRAF) {
              origCAF(upscaleRAF);
              upscaleRAF = 0;
            }
            if (upscaleOverlay && upscaleOverlay.parentNode) {
              upscaleOverlay.parentNode.removeChild(upscaleOverlay);
            }
            const target = findMainGameCanvas();
            if (target) {
              const bounds = target.getBoundingClientRect();
              const dw = Math.round(bounds.width * devicePixelRatio);
              const dh = Math.round(bounds.height * devicePixelRatio);
              reportDisplay(5, target, 0, 0, dw, dh);
            }
          });

          const ensureWebGL2Upscaler = (targetCanvas) => {
            if (!targetCanvas || targetCanvas.width < 160 || targetCanvas.height < 120) return false;
            if (!upscaleOverlay) {
              upscaleOverlay = document.createElement("canvas");
              upscaleOverlay.id = "__haku_webgl2_upscaler__";
              upscaleOverlay.style.pointerEvents = "none";
              upscaleOverlay.style.margin = "0";
              upscaleOverlay.style.padding = "0";
              upscaleOverlay.style.border = "0";
            }
            if (!upscaleGL) {
              const gl = upscaleOverlay.getContext("webgl2", { alpha: true, antialias: false, powerPreference: "high-performance" });
              if (!gl) return false;
              const vsSrc = `#version 300 es
              out vec2 vUV;
              void main() {
                vec2 p = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0);
                vUV = vec2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
                gl_Position = vec4(p, 0.0, 1.0);
              }`;
              const fsCrisp = `#version 300 es
              precision highp float;
              in vec2 vUV;
              uniform sampler2D uTex;
              uniform vec2 uSrcSize;
              uniform float uSharpness;
              out vec4 oColor;
              float hluma(vec3 c) { return c.g * 0.5 + (c.r + c.b) * 0.25; }
              void main() {
                vec2 inv = 1.0 / max(uSrcSize, vec2(1.0));
                vec3 c = texture(uTex, vUV).rgb;
                vec3 n = texture(uTex, clamp(vUV + vec2(0.0, -inv.y), vec2(0.0), vec2(1.0))).rgb;
                vec3 s = texture(uTex, clamp(vUV + vec2(0.0,  inv.y), vec2(0.0), vec2(1.0))).rgb;
                vec3 w = texture(uTex, clamp(vUV + vec2(-inv.x, 0.0), vec2(0.0), vec2(1.0))).rgb;
                vec3 e = texture(uTex, clamp(vUV + vec2( inv.x, 0.0), vec2(0.0), vec2(1.0))).rgb;
                vec3 mn = min(min(min(n, s), min(w, e)), c);
                vec3 mx = max(max(max(n, s), max(w, e)), c);
                vec3 hMn = mn / max(4.0 * mx, vec3(1e-4));
                vec3 hMx = (1.0 - mx) / max(4.0 * (1.0 - mn), vec3(1e-4));
                vec3 lRGB = max(-hMn, -hMx);
                float lobe = max(-0.1875 * clamp(uSharpness, 0.0, 1.0), min(max(lRGB.r, max(lRGB.g, lRGB.b)), 0.0));
                vec3 res = (c + (n + s + w + e) * lobe) / max(1.0 + 4.0 * lobe, 1e-4);
                float a = texture(uTex, vUV).a;
                oColor = vec4(clamp(res, 0.0, 1.0), a);
              }`;
              const fsPixel = `#version 300 es
              precision highp float;
              in vec2 vUV;
              uniform sampler2D uTex;
              uniform vec2 uSrcSize;
              uniform vec2 uDstSize;
              out vec4 oColor;
              void main() {
                vec2 pix = vUV * max(uSrcSize, vec2(1.0));
                vec2 p = pix - vec2(0.5);
                vec2 base = floor(p);
                vec2 frac = p - base;
                vec2 scale = max(uDstSize / max(uSrcSize, vec2(1.0)), vec2(1.0));
                vec2 sf = clamp((frac - 0.5) * scale + 0.5, 0.0, 1.0);
                vec2 uv = clamp((base + vec2(0.5) + sf) / max(uSrcSize, vec2(1.0)), vec2(0.0), vec2(1.0));
                oColor = texture(uTex, uv);
              }`;
              const compile = (type, src) => {
                const sh = gl.createShader(type);
                gl.shaderSource(sh, src);
                gl.compileShader(sh);
                return gl.getShaderParameter(sh, gl.COMPILE_STATUS) ? sh : null;
              };
              const link = (vs, fsSrc) => {
                const fs = compile(gl.FRAGMENT_SHADER, fsSrc);
                if (!fs) return null;
                const p = gl.createProgram();
                gl.attachShader(p, vs);
                gl.attachShader(p, fs);
                gl.linkProgram(p);
                gl.deleteShader(fs);
                return gl.getProgramParameter(p, gl.LINK_STATUS) ? p : null;
              };
              const vs = compile(gl.VERTEX_SHADER, vsSrc);
              if (!vs) return false;
              const pCrisp = link(vs, fsCrisp);
              const pPixel = link(vs, fsPixel);
              gl.deleteShader(vs);
              if (!pCrisp || !pPixel) return false;
              const tex = gl.createTexture();
              gl.bindTexture(gl.TEXTURE_2D, tex);
              gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
              gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
              gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
              gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
              const vao = gl.createVertexArray();
              upscaleGL = gl;
              upscaleState = { pCrisp, pPixel, tex, vao, maxSize: gl.getParameter(gl.MAX_TEXTURE_SIZE) };
            }
            const parent = targetCanvas.parentElement;
            if (parent) {
              const pStyle = getComputedStyle(parent);
              if (pStyle.position === "static") parent.style.position = "relative";
              if (upscaleOverlay.parentElement !== parent) {
                if (targetCanvas.nextSibling) parent.insertBefore(upscaleOverlay, targetCanvas.nextSibling);
                else parent.appendChild(upscaleOverlay);
              }
              upscaleOverlay.style.position = "absolute";
              upscaleOverlay.style.left = targetCanvas.offsetLeft + "px";
              upscaleOverlay.style.top = targetCanvas.offsetTop + "px";
              upscaleOverlay.style.width = targetCanvas.offsetWidth + "px";
              upscaleOverlay.style.height = targetCanvas.offsetHeight + "px";
            }
            return true;
          };

          const renderWebUpscalerFrame = () => safeShimCall("renderWebUpscalerFrame", undefined, () => {
            upscaleRAF = 0;
            if (!upscaleMode || upscaleMode === "off" || upscaleFactor === 1) {
              stopWebUpscaler();
              return;
            }
            const target = findMainGameCanvas();
            if (target && ensureWebGL2Upscaler(target) && upscaleGL && upscaleState) {
              const bounds = target.getBoundingClientRect();
              const dw = Math.round(bounds.width * devicePixelRatio);
              const dh = Math.round(bounds.height * devicePixelRatio);
              const gpuLimit = upscaleState.maxSize;
              const requested = upscaleFactor || Math.min(dw / target.width, dh / target.height);
              const cap = upscaleMode === "pixel" || upscaleFactor ? 0 : widthLimit;
              const ratio = Math.min(requested, Math.min(cap || 3840, 3840, gpuLimit) / target.width,
                                     Math.min(3200, gpuLimit) / target.height);
              const outW = Math.max(1, Math.round(target.width * ratio));
              const outH = Math.max(1, Math.round(target.height * ratio));
              if (ratio <= 1.001 || outW <= target.width || outH <= target.height) {
                upscaleOverlay.hidden = true;
                reportDisplay(2, target, 0, 0, dw, dh);
                upscaleRAF = origRAF(renderWebUpscalerFrame);
                return;
              }
              const changed = upscaleOverlay.width !== outW || upscaleOverlay.height !== outH;
              if (changed) {
                upscaleOverlay.width = outW;
                upscaleOverlay.height = outH;
              }
              const gl = upscaleGL;
              gl.viewport(0, 0, outW, outH);
              gl.activeTexture(gl.TEXTURE0);
              gl.bindTexture(gl.TEXTURE_2D, upscaleState.tex);
              try {
                gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, target);
                const prog = (upscaleMode === "pixel") ? upscaleState.pPixel : upscaleState.pCrisp;
                gl.useProgram(prog);
                gl.uniform1i(gl.getUniformLocation(prog, "uTex"), 0);
                gl.uniform2f(gl.getUniformLocation(prog, "uSrcSize"), target.width, target.height);
                if (upscaleMode === "pixel") {
                  gl.uniform2f(gl.getUniformLocation(prog, "uDstSize"), outW, outH);
                } else {
                  gl.uniform1f(gl.getUniformLocation(prog, "uSharpness"), 0.55);
                }
                gl.bindVertexArray(upscaleState.vao);
                gl.drawArrays(gl.TRIANGLES, 0, 3);
                upscaleOverlay.hidden = gl.isContextLost() || ((changed || !lastReport || upscaleOverlay.hidden) && gl.getError() !== gl.NO_ERROR);
                reportDisplay(upscaleOverlay.hidden ? 4 : 1, target, outW, outH, dw, dh);
              } catch (_) {
                upscaleOverlay.hidden = true;
                reportDisplay(4, target);
              }
            } else {
              if (upscaleOverlay) upscaleOverlay.hidden = true;
              reportDisplay(4, target);
            }
            upscaleRAF = origRAF(renderWebUpscalerFrame);
          });

          const applyUpscaleFilter = (mode, factor) => safeShimCall("applyUpscaleFilter", undefined, () => {
            if (factor !== undefined) upscaleFactor = factor === 0 ? 0 : Math.max(1, Math.min(6, Number(factor) || 1));
            upscaleMode = (upscaleFactor === 1) ? "off" : (mode || "crisp");
            if (!upscaleMode || upscaleMode === "off" || upscaleFactor === 1) {
              stopWebUpscaler();
              return;
            }
            if (!upscaleRAF) {
              upscaleRAF = origRAF(renderWebUpscalerFrame);
            }
          });

          document.addEventListener("DOMContentLoaded", () => safeShimCall("DOMContentLoaded", undefined, () => {
            installRPGMakerHooks();
            applyAudioState();
            applyUpscaleFilter(upscaleMode, upscaleFactor);
            origSetTimeout(() => {
              installRPGMakerHooks();
              applyAudioState();
              applyUpscaleFilter(upscaleMode, upscaleFactor);
            }, 600);
            origSetTimeout(() => {
              if (lastReport === "") {
                installRPGMakerHooks();
                applyUpscaleFilter(upscaleMode, upscaleFactor);
              }
            }, 2000);
            \(userScriptBlock)
          }));

          window.__HAKU__ = {
            setUpscale: (factor, styleToken, limit = 0) => safeShimCall("setUpscale", undefined, () => {
              widthLimit = limit;
              applyUpscaleFilter(styleToken, factor);
            }),
            setSpeed: (m) => safeShimCall("setSpeed", undefined, () => {
              const clamped = Math.max(0.5, Math.min(5.0, Number(m) || 1.0));
              rebaseVirtualClocks(clamped);
              rafAccum = 0;
              window.dispatchEvent(new CustomEvent("haku-speed-changed", { detail: { speed: speedMult } }));
            }),
            setAudio: (volume, muted) => safeShimCall("setAudio", undefined, () => {
              hakuVolume = Math.max(0.0, Math.min(1.0, Number(volume ?? hakuVolume)));
              hakuMuted = !!muted;
              applyAudioState();
              window.dispatchEvent(new CustomEvent("haku-audio-changed", { detail: { volume: hakuVolume, muted: hakuMuted } }));
            }),
            setTranslationEnabled: (b) => safeShimCall("setTranslationEnabled", undefined, () => {
              translateEnabled = !!b;
              document.querySelectorAll("[data-haku-orig]").forEach((el) => {
                const orig = el.getAttribute("data-haku-orig");
                if (orig != null) {
                  el.textContent = translateEnabled ? translateString(orig) : orig;
                }
              });
              window.dispatchEvent(new CustomEvent("haku-translation-toggled", { detail: { enabled: translateEnabled } }));
            }),
            translateText: (raw) => safeShimCall("translateText", raw, () => translateString(raw)),
            getTrainerState: (varId, switchId) => safeShimCall("getTrainerState", {
              supported: false,
              gold: 0,
              varId: Number(varId) || 1,
              varValue: 0,
              switchId: Number(switchId) || 1,
              switchValue: false,
              noClip: false,
              partyHP: "—"
            }, () => {
              const hasParty = typeof $gameParty !== "undefined" && $gameParty !== null && typeof $gameParty === "object";
              const hasVars = typeof $gameVariables !== "undefined" && $gameVariables !== null && typeof $gameVariables === "object";
              const hasSwitches = typeof $gameSwitches !== "undefined" && $gameSwitches !== null && typeof $gameSwitches === "object";
              const hasPlayer = typeof $gamePlayer !== "undefined" && $gamePlayer !== null && typeof $gamePlayer === "object";
              const vid = Number(varId) || 1;
              const sid = Number(switchId) || 1;
              let hpSummary = "—";
              if (hasParty && typeof $gameParty.members === "function") {
                const members = $gameParty.members() || [];
                const first = members[0];
                if (first && typeof first === "object") {
                  const hp = first.hp !== undefined ? first.hp : (first._hp ?? 0);
                  const mhp = first.mhp !== undefined ? first.mhp : (first._mhp ?? 100);
                  hpSummary = `${hp}/${mhp}`;
                }
              }
              return {
                supported: hasParty || hasVars || hasSwitches || hasPlayer,
                gold: hasParty ? (typeof $gameParty.gold === "function" ? $gameParty.gold() : ($gameParty._gold ?? 0)) : 0,
                varId: vid,
                varValue: hasVars && typeof $gameVariables.value === "function" ? $gameVariables.value(vid) : 0,
                switchId: sid,
                switchValue: hasSwitches && typeof $gameSwitches.value === "function" ? !!$gameSwitches.value(sid) : false,
                noClip: hasPlayer ? !!$gamePlayer._through : false,
                partyHP: hpSummary
              };
            }),
            setGold: (amount) => safeShimCall("setGold", false, () => {
              if (typeof $gameParty !== "undefined" && $gameParty !== null && typeof $gameParty === "object") {
                trainerFlags.inTrainerGoldWrite = true;
                try {
                  $gameParty._gold = Math.max(0, Math.floor(Number(amount) || 0));
                } finally {
                  trainerFlags.inTrainerGoldWrite = false;
                }
                refreshActiveSceneWindows();
                window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
                return true;
              }
              return false;
            }),
            setVariable: (id, value) => safeShimCall("setVariable", false, () => {
              if (typeof $gameVariables !== "undefined" && $gameVariables !== null && typeof $gameVariables === "object" && typeof $gameVariables.setValue === "function") {
                $gameVariables.setValue(Number(id), Number(value));
                if (typeof $gameMap !== "undefined" && $gameMap && typeof $gameMap.requestRefresh === "function") $gameMap.requestRefresh();
                refreshActiveSceneWindows();
                window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
                return true;
              }
              return false;
            }),
            setSwitch: (id, value) => safeShimCall("setSwitch", false, () => {
              if (typeof $gameSwitches !== "undefined" && $gameSwitches !== null && typeof $gameSwitches === "object" && typeof $gameSwitches.setValue === "function") {
                $gameSwitches.setValue(Number(id), !!value);
                if (typeof $gameMap !== "undefined" && $gameMap && typeof $gameMap.requestRefresh === "function") $gameMap.requestRefresh();
                refreshActiveSceneWindows();
                window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
                return true;
              }
              return false;
            }),
            healParty: () => safeShimCall("healParty", false, () => {
              if (typeof $gameParty !== "undefined" && $gameParty !== null && typeof $gameParty === "object" && typeof $gameParty.members === "function") {
                ($gameParty.members() || []).forEach((actor) => {
                  if (!actor || typeof actor !== "object") return;
                  if (typeof actor.recoverAll === "function") {
                    actor.recoverAll();
                  } else {
                    if (actor.mhp !== undefined) actor._hp = actor.mhp;
                    if (actor.mmp !== undefined) actor._mp = actor.mmp;
                  }
                });
                refreshActiveSceneWindows();
                window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
                return true;
              }
              return false;
            }),
            setNoClip: (enabled) => safeShimCall("setNoClip", false, () => {
              trainerFlags.noClip = !!enabled;
              ensureTrainerHooks();
              if (typeof $gamePlayer !== "undefined" && $gamePlayer !== null && typeof $gamePlayer === "object") {
                $gamePlayer._through = !!enabled;
                window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
                return true;
              }
              return false;
            }),
            getTrainerSnapshot: () => safeShimCall("getTrainerSnapshot", {
              supported: false,
              inTitleOrLoading: true,
              gold: 0,
              flags: {
                godMode: !!trainerFlags.godMode,
                oneHitKill: !!trainerFlags.oneHitKill,
                noClip: !!trainerFlags.noClip,
                noEncounter: !!trainerFlags.noEncounter,
                forceSave: !!trainerFlags.forceSave,
                goldMult: trainerFlags.goldMult,
                expMult: trainerFlags.expMult
              },
              canOpenDebug: false,
              currentMapId: 0,
              playerX: 0,
              playerY: 0,
              actors: [],
              switches: [],
              variables: [],
              totalSwitches: 0,
              totalVariables: 0,
              items: [],
              maps: []
            }, () => {
              const hasParty = typeof $gameParty !== "undefined" && $gameParty !== null && typeof $gameParty === "object";
              const hasVars = typeof $gameVariables !== "undefined" && $gameVariables !== null && typeof $gameVariables === "object";
              const hasSwitches = typeof $gameSwitches !== "undefined" && $gameSwitches !== null && typeof $gameSwitches === "object";
              const hasPlayer = typeof $gamePlayer !== "undefined" && $gamePlayer !== null && typeof $gamePlayer === "object";
              const hasMap = typeof $gameMap !== "undefined" && $gameMap !== null && typeof $gameMap === "object";
              const hasSceneMgr = typeof SceneManager !== "undefined" && SceneManager !== null;
              const isTitleScene = hasSceneMgr && typeof Scene_Title !== "undefined" && (SceneManager._scene instanceof Scene_Title);
              const members = hasParty && typeof $gameParty.members === "function" ? ($gameParty.members() || []) : [];
              const supported = (hasParty && members.length > 0) || hasVars || hasSwitches || hasPlayer;
              const inTitleOrLoading = isTitleScene || !supported;

              const sysSwitches = (typeof $dataSystem !== "undefined" && $dataSystem && Array.isArray($dataSystem.switches)) ? $dataSystem.switches : [];
              const sysVars = (typeof $dataSystem !== "undefined" && $dataSystem && Array.isArray($dataSystem.variables)) ? $dataSystem.variables : [];

              const switches = [];
              const switchLimit = Math.min(2000, Math.max(sysSwitches.length - 1, 50));
              for (let i = 1; i <= switchLimit; i++) {
                const nm = sysSwitches[i] ? String(sysSwitches[i]) : "";
                const val = hasSwitches && typeof $gameSwitches.value === "function" ? !!$gameSwitches.value(i) : false;
                if (nm.length > 0 || val || i <= 50) {
                  switches.push({ id: i, name: nm, value: val });
                }
              }

              const variables = [];
              const varLimit = Math.min(2000, Math.max(sysVars.length - 1, 50));
              for (let i = 1; i <= varLimit; i++) {
                const nm = sysVars[i] ? String(sysVars[i]) : "";
                const val = hasVars && typeof $gameVariables.value === "function" ? Number($gameVariables.value(i) || 0) : 0;
                if (nm.length > 0 || val !== 0 || i <= 50) {
                  variables.push({ id: i, name: nm, value: val });
                }
              }

              const actors = members.filter((a) => a && typeof a === "object").map((a, idx) => {
                const actorId = (typeof a.actorId === "function" ? a.actorId() : (a._actorId ?? (idx + 1)));
                const name = typeof a.name === "function" ? String(a.name()) : String(a.name || a._name || `Actor ${actorId}`);
                return {
                  id: Number(actorId) || (idx + 1),
                  name,
                  level: Number(a.level !== undefined ? a.level : (a._level ?? 1)),
                  hp: Number(a.hp !== undefined ? a.hp : (a._hp ?? 0)),
                  mhp: Number(a.mhp !== undefined ? a.mhp : (a._mhp ?? 100)),
                  mp: Number(a.mp !== undefined ? a.mp : (a._mp ?? 0)),
                  mmp: Number(a.mmp !== undefined ? a.mmp : (a._mmp ?? 0)),
                  atk: Number(a.atk !== undefined ? a.atk : (a._atk ?? 10)),
                  def: Number(a.def !== undefined ? a.def : (a._def ?? 10)),
                  mat: Number(a.mat !== undefined ? a.mat : (a._mat ?? 10)),
                  mdf: Number(a.mdf !== undefined ? a.mdf : (a._mdf ?? 10)),
                  agi: Number(a.agi !== undefined ? a.agi : (a._agi ?? 10)),
                  luk: Number(a.luk !== undefined ? a.luk : (a._luk ?? 10)),
                  exp: Number(typeof a.currentExp === "function" ? a.currentExp() : (a._exp ?? 0))
                };
              });

              const items = [];
              const collectItems = (arr, kind) => {
                if (!Array.isArray(arr)) return;
                for (let i = 1; i < arr.length && items.length < 2500; i++) {
                  const obj = arr[i];
                  if (!obj || !obj.name) continue;
                  const count = hasParty && typeof $gameParty.numItems === "function" ? Number($gameParty.numItems(obj) || 0) : 0;
                  items.push({ id: i, name: String(obj.name), count, kind });
                }
              };
              if (typeof $dataItems !== "undefined") collectItems($dataItems, "item");
              if (typeof $dataWeapons !== "undefined") collectItems($dataWeapons, "weapon");
              if (typeof $dataArmors !== "undefined") collectItems($dataArmors, "armor");

              const maps = [];
              if (typeof $dataMapInfos !== "undefined" && Array.isArray($dataMapInfos)) {
                for (let i = 1; i < $dataMapInfos.length; i++) {
                  const info = $dataMapInfos[i];
                  if (info && info.name) {
                    maps.push({ id: i, name: String(info.name) });
                  }
                }
              }

              return {
                supported,
                inTitleOrLoading,
                gold: hasParty ? (typeof $gameParty.gold === "function" ? Number($gameParty.gold() || 0) : Number($gameParty._gold || 0)) : 0,
                flags: {
                  godMode: !!trainerFlags.godMode,
                  oneHitKill: !!trainerFlags.oneHitKill,
                  noClip: hasPlayer ? !!(trainerFlags.noClip || $gamePlayer._through) : !!trainerFlags.noClip,
                  noEncounter: !!trainerFlags.noEncounter,
                  forceSave: !!trainerFlags.forceSave,
                  goldMult: trainerFlags.goldMult,
                  expMult: trainerFlags.expMult
                },
                canOpenDebug: typeof Scene_Debug !== "undefined" && hasSceneMgr && typeof SceneManager.push === "function",
                currentMapId: hasMap && typeof $gameMap.mapId === "function" ? Number($gameMap.mapId() || 0) : Number((hasMap && $gameMap._mapId) || 0),
                playerX: hasPlayer ? Number($gamePlayer.x !== undefined ? $gamePlayer.x : ($gamePlayer._x || 0)) : 0,
                playerY: hasPlayer ? Number($gamePlayer.y !== undefined ? $gamePlayer.y : ($gamePlayer._y || 0)) : 0,
                actors,
                switches,
                variables,
                totalSwitches: Math.max(0, sysSwitches.length - 1),
                totalVariables: Math.max(0, sysVars.length - 1),
                items,
                maps
              };
            }),
            setTrainerFlag: (name, value) => safeShimCall("setTrainerFlag", { ok: false, message: "Internal error" }, () => {
              ensureTrainerHooks();
              switch (String(name)) {
                case "godMode":
                  trainerFlags.godMode = !!value;
                  if (trainerFlags.godMode && typeof $gameParty !== "undefined" && $gameParty && typeof $gameParty.members === "function") {
                    ($gameParty.members() || []).forEach((a) => {
                      if (a && typeof a.recoverAll === "function") a.recoverAll();
                    });
                  }
                  break;
                case "oneHitKill":
                  trainerFlags.oneHitKill = !!value;
                  break;
                case "noClip":
                  trainerFlags.noClip = !!value;
                  if (typeof $gamePlayer !== "undefined" && $gamePlayer) {
                    $gamePlayer._through = !!value;
                  }
                  break;
                case "noEncounter":
                  trainerFlags.noEncounter = !!value;
                  break;
                case "forceSave":
                  trainerFlags.forceSave = !!value;
                  if (trainerFlags.forceSave && typeof $gameSystem !== "undefined" && $gameSystem) {
                    $gameSystem._saveEnabled = true;
                  }
                  break;
                case "goldMult":
                  trainerFlags.goldMult = Math.max(1, Math.min(10, Math.floor(Number(value) || 1)));
                  break;
                case "expMult":
                  trainerFlags.expMult = Math.max(1, Math.min(10, Math.floor(Number(value) || 1)));
                  break;
                default:
                  return { ok: false, message: "Unknown flag: " + String(name) };
              }
              refreshActiveSceneWindows();
              window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
              return { ok: true, message: "Updated " + String(name) };
            }),
            openNativeDebug: () => safeShimCall("openNativeDebug", { ok: false, message: "Debug scene unavailable" }, () => {
              if (typeof Scene_Debug === "undefined" || typeof SceneManager === "undefined" || typeof SceneManager.push !== "function") {
                return { ok: false, message: "Scene_Debug is not available in this game." };
              }
              SceneManager.push(Scene_Debug);
              return { ok: true, message: "Opened native Scene_Debug (F9)." };
            }),
            editActor: (actorId, op, payload) => safeShimCall("editActor", { ok: false, message: "Actor edit failed" }, () => {
              if (typeof $gameParty === "undefined" || !$gameParty || typeof $gameParty.members !== "function") {
                return { ok: false, message: "Party is not active yet." };
              }
              const targetId = Number(actorId);
              const members = $gameParty.members() || [];
              const actor = members.find((a, idx) => a && ((typeof a.actorId === "function" ? a.actorId() : (a._actorId ?? (idx + 1))) === targetId));
              if (!actor) {
                return { ok: false, message: "Actor #" + targetId + " not found in party." };
              }
              if (op === "heal") {
                if (typeof actor.recoverAll === "function") actor.recoverAll();
                else {
                  if (actor.mhp !== undefined) actor._hp = actor.mhp;
                  if (actor.mmp !== undefined) actor._mp = actor.mmp;
                }
              } else if (op === "setLevel") {
                const lvl = Math.max(1, Math.min(999, Math.floor(Number(payload && payload.level) || 1)));
                if (typeof actor.changeLevel === "function") {
                  actor.changeLevel(lvl, false);
                } else {
                  actor._level = lvl;
                }
              } else if (op === "addParam") {
                const paramId = Math.max(0, Math.min(7, Math.floor(Number(payload && payload.paramId) || 0)));
                const delta = Math.floor(Number(payload && payload.delta) || 0);
                if (typeof actor.addParam === "function") {
                  actor.addParam(paramId, delta);
                } else {
                  const keys = ["_mhp", "_mmp", "_atk", "_def", "_mat", "_mdf", "_agi", "_luk"];
                  const k = keys[paramId];
                  if (k && typeof actor[k] === "number") actor[k] = Math.max(1, actor[k] + delta);
                }
              } else if (op === "setParam") {
                const paramId = Math.max(0, Math.min(7, Math.floor(Number(payload && payload.paramId) || 0)));
                const targetVal = Math.max(1, Math.floor(Number(payload && payload.value) || 1));
                const props = ["mhp", "mmp", "atk", "def", "mat", "mdf", "agi", "luk"];
                const cur = Number(actor[props[paramId]] ?? 0);
                if (typeof actor.addParam === "function") {
                  actor.addParam(paramId, targetVal - cur);
                } else {
                  actor["_" + props[paramId]] = targetVal;
                }
              } else {
                return { ok: false, message: "Unknown actor op: " + String(op) };
              }
              refreshActiveSceneWindows();
              window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
              return { ok: true, message: "Updated actor #" + targetId };
            }),
            giveItem: (kind, itemId, delta) => safeShimCall("giveItem", { ok: false, message: "Item edit failed" }, () => {
              if (typeof $gameParty === "undefined" || !$gameParty || typeof $gameParty.gainItem !== "function") {
                return { ok: false, message: "Party inventory API unavailable." };
              }
              const db = kind === "weapon" ? (typeof $dataWeapons !== "undefined" ? $dataWeapons : null)
                : (kind === "armor" ? (typeof $dataArmors !== "undefined" ? $dataArmors : null)
                : (typeof $dataItems !== "undefined" ? $dataItems : null));
              if (!Array.isArray(db)) return { ok: false, message: "Database not loaded yet." };
              const obj = db[Number(itemId)];
              if (!obj) return { ok: false, message: "Item #" + itemId + " not found." };
              const amount = Math.floor(Number(delta) || 0);
              $gameParty.gainItem(obj, amount);
              refreshActiveSceneWindows();
              window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
              return { ok: true, message: (amount >= 0 ? "+" : "") + amount + " " + String(obj.name || ("#" + itemId)) };
            }),
            teleportToMap: (mapId, x, y) => safeShimCall("teleportToMap", { ok: false, message: "Teleport failed" }, () => {
              if (typeof $gamePlayer === "undefined" || !$gamePlayer || typeof $gamePlayer.reserveTransfer !== "function") {
                return { ok: false, message: "Player transfer API unavailable." };
              }
              const mid = Math.max(1, Math.floor(Number(mapId) || 1));
              const tx = Math.max(0, Math.floor(Number(x) || 0));
              const ty = Math.max(0, Math.floor(Number(y) || 0));
              $gamePlayer.reserveTransfer(mid, tx, ty, 2, 0);
              if (typeof SceneManager !== "undefined" && SceneManager && typeof Scene_Map !== "undefined" && typeof SceneManager.goto === "function") {
                if (!(SceneManager._scene instanceof Scene_Map)) {
                  SceneManager.goto(Scene_Map);
                }
              }
              window.dispatchEvent(new CustomEvent("haku-trainer-updated"));
              return { ok: true, message: `Teleported to Map ${mid} (${tx}, ${ty})` };
            })
          };
          const trainerFlags = {
            godMode: false,
            oneHitKill: false,
            noClip: false,
            noEncounter: false,
            forceSave: false,
            goldMult: 1,
            expMult: 1,
            hooksInstalled: false,
            inTrainerGoldWrite: false
          };
          const ensureTrainerHooks = () => safeShimCall("ensureTrainerHooks", undefined, () => {
            if (trainerFlags.hooksInstalled) return;
            if (typeof Game_BattlerBase !== "undefined" && Game_BattlerBase.prototype && typeof Game_BattlerBase.prototype.setHp === "function" && !Game_BattlerBase.prototype.__hakuSetHpHooked) {
              Game_BattlerBase.prototype.__hakuSetHpHooked = true;
              const origSetHp = Game_BattlerBase.prototype.setHp;
              Game_BattlerBase.prototype.setHp = function(hp) {
                if (trainerFlags.godMode && typeof this.isActor === "function" && this.isActor()) {
                  const floor = Math.max(1, this.mhp || 1);
                  if (hp < floor) hp = floor;
                }
                return origSetHp.call(this, hp);
              };
            }
            if (typeof Game_Battler !== "undefined" && Game_Battler.prototype && typeof Game_Battler.prototype.gainHp === "function" && !Game_Battler.prototype.__hakuGainHpHooked) {
              Game_Battler.prototype.__hakuGainHpHooked = true;
              const origGainHp = Game_Battler.prototype.gainHp;
              Game_Battler.prototype.gainHp = function(value) {
                if (trainerFlags.godMode && value < 0 && typeof this.isActor === "function" && this.isActor()) {
                  value = 0;
                }
                return origGainHp.call(this, value);
              };
            }
            if (typeof Game_Action !== "undefined" && Game_Action.prototype && typeof Game_Action.prototype.executeDamage === "function" && !Game_Action.prototype.__hakuExecDmgHooked) {
              Game_Action.prototype.__hakuExecDmgHooked = true;
              const origExecDmg = Game_Action.prototype.executeDamage;
              Game_Action.prototype.executeDamage = function(target, value) {
                if (trainerFlags.oneHitKill && value > 0 && this.subject && typeof this.subject === "function") {
                  const subj = this.subject();
                  if (subj && typeof subj.isActor === "function" && subj.isActor() && target && typeof target.isEnemy === "function" && target.isEnemy()) {
                    value = Math.max(value, target.hp || 999999);
                  }
                }
                return origExecDmg.call(this, target, value);
              };
            }
            if (typeof Game_Player !== "undefined" && Game_Player.prototype) {
              if (typeof Game_Player.prototype.isDebugThrough === "function" && !Game_Player.prototype.__hakuDbgThroughHooked) {
                Game_Player.prototype.__hakuDbgThroughHooked = true;
                const origDbgThrough = Game_Player.prototype.isDebugThrough;
                Game_Player.prototype.isDebugThrough = function() {
                  if (trainerFlags.noClip) return true;
                  return origDbgThrough.call(this);
                };
              }
              if (typeof Game_Player.prototype.encounterProgressValue === "function" && !Game_Player.prototype.__hakuEncHooked) {
                Game_Player.prototype.__hakuEncHooked = true;
                const origEnc = Game_Player.prototype.encounterProgressValue;
                Game_Player.prototype.encounterProgressValue = function() {
                  if (trainerFlags.noEncounter) return 0;
                  return origEnc.call(this);
                };
              }
            }
            if (typeof Game_System !== "undefined" && Game_System.prototype && typeof Game_System.prototype.isSaveEnabled === "function" && !Game_System.prototype.__hakuSaveHooked) {
              Game_System.prototype.__hakuSaveHooked = true;
              const origSaveEnabled = Game_System.prototype.isSaveEnabled;
              Game_System.prototype.isSaveEnabled = function() {
                if (trainerFlags.forceSave) return true;
                return origSaveEnabled.call(this);
              };
            }
            if (typeof Game_Party !== "undefined" && Game_Party.prototype && typeof Game_Party.prototype.gainGold === "function" && !Game_Party.prototype.__hakuGainGoldHooked) {
              Game_Party.prototype.__hakuGainGoldHooked = true;
              const origGainGold = Game_Party.prototype.gainGold;
              Game_Party.prototype.gainGold = function(amount) {
                if (trainerFlags.goldMult > 1 && amount > 0 && !trainerFlags.inTrainerGoldWrite) {
                  amount = Math.floor(amount * trainerFlags.goldMult);
                }
                return origGainGold.call(this, amount);
              };
            }
            if (typeof Game_Actor !== "undefined" && Game_Actor.prototype && typeof Game_Actor.prototype.gainExp === "function" && !Game_Actor.prototype.__hakuGainExpHooked) {
              Game_Actor.prototype.__hakuGainExpHooked = true;
              const origGainExp = Game_Actor.prototype.gainExp;
              Game_Actor.prototype.gainExp = function(exp) {
                if (trainerFlags.expMult > 1 && exp > 0) {
                  exp = Math.floor(exp * trainerFlags.expMult);
                }
                return origGainExp.call(this, exp);
              };
            }
            if (typeof Game_BattlerBase !== "undefined" || typeof Game_Player !== "undefined") {
              trainerFlags.hooksInstalled = true;
            }
          });
          const refreshActiveSceneWindows = () => safeShimCall("refreshActiveSceneWindows", undefined, () => {
            if (typeof SceneManager === "undefined" || !SceneManager || !SceneManager._scene) return;
            const s = SceneManager._scene;
            ["_goldWindow", "_statusWindow", "_actorWindow", "_itemWindow", "_commandWindow"].forEach((k) => {
              if (s[k] && typeof s[k].refresh === "function") s[k].refresh();
            });
          });
          // Re-check lazy trainer hooks cleanly once document loads if user enabled flags early.
          window.addEventListener("load", () => {
            if (trainerFlags.godMode || trainerFlags.oneHitKill || trainerFlags.noClip || trainerFlags.noEncounter || trainerFlags.forceSave || trainerFlags.goldMult > 1 || trainerFlags.expMult > 1) {
              trainerFlags.hooksInstalled = false;
              ensureTrainerHooks();
            }
          });
        \(mountedScriptsBlock)
        })();
        """
    }
}
