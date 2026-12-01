import { createHash } from "node:crypto";
import { createServer } from "node:http";

/**
 * Lightweight zero-dependency WebSocket relay for AgyPager.
 * Connects via: ws://host:port/?role=bridge|phone&serviceId=<id>
 * Forwards opaque text frames between the paired bridge and connected phones.
 */
export function createRelayServer() {
  const rooms = new Map(); // serviceId -> { bridge: Set<socket>, phone: Set<socket> }

  const server = createServer((req, res) => {
    if (req.url === "/health") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ ok: true, rooms: rooms.size }));
      return;
    }
    res.writeHead(404);
    res.end();
  });

  server.on("upgrade", (req, socket) => {
    const key = req.headers["sec-websocket-key"];
    if (!key) {
      socket.destroy();
      return;
    }

    const url = new URL(req.url ?? "/", "http://localhost");
    const role = url.searchParams.get("role");
    const serviceId = url.searchParams.get("serviceId");
    if ((role !== "bridge" && role !== "phone") || !serviceId) {
      socket.destroy();
      return;
    }

    const accept = createHash("sha1")
      .update(`${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`)
      .digest("base64");

    socket.write(
      [
        "HTTP/1.1 101 Switching Protocols",
        "Upgrade: websocket",
        "Connection: Upgrade",
        `Sec-WebSocket-Accept: ${accept}`,
        "",
        "",
      ].join("\r\n")
    );

    if (!rooms.has(serviceId)) {
      rooms.set(serviceId, { bridge: new Set(), phone: new Set() });
    }
    const room = rooms.get(serviceId);
    room[role].add(socket);

    const targetRole = role === "bridge" ? "phone" : "bridge";
    let buffer = Buffer.alloc(0);

    socket.on("data", (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      while (true) {
        const frame = decodeClientFrame(buffer);
        if (!frame) break;
        buffer = buffer.subarray(frame.consumed);
        if (frame.opcode === 0x8) {
          socket.end(encodeServerFrame(0x8, Buffer.alloc(0)));
          return;
        }
        if (frame.opcode === 0x9) {
          socket.write(encodeServerFrame(0xa, frame.payload));
          continue;
        }
        if (frame.opcode === 0x1) {
          const out = encodeServerFrame(0x1, frame.payload);
          for (const peer of room[targetRole]) {
            if (!peer.destroyed) peer.write(out);
          }
        }
      }
    });

    const cleanup = () => {
      room[role].delete(socket);
      if (room.bridge.size === 0 && room.phone.size === 0) {
        rooms.delete(serviceId);
      }
    };
    socket.on("close", cleanup);
    socket.on("error", cleanup);
  });

  return server;
}

function decodeClientFrame(buf) {
  if (buf.length < 2) return null;
  const opcode = buf[0] & 0x0f;
  const masked = (buf[1] & 0x80) !== 0;
  let len = buf[1] & 0x7f;
  let offset = 2;

  if (len === 126) {
    if (buf.length < offset + 2) return null;
    len = buf.readUInt16BE(offset);
    offset += 2;
  } else if (len === 127) {
    if (buf.length < offset + 8) return null;
    const bigLen = buf.readBigUInt64BE(offset);
    if (bigLen > 1_048_576n) return null;
    len = Number(bigLen);
    offset += 8;
  }

  const maskLen = masked ? 4 : 0;
  if (buf.length < offset + maskLen + len) return null;

  let payload = buf.subarray(offset + maskLen, offset + maskLen + len);
  if (masked) {
    const mask = buf.subarray(offset, offset + 4);
    const unmasked = Buffer.allocUnsafe(len);
    for (let i = 0; i < len; i++) {
      unmasked[i] = payload[i] ^ mask[i % 4];
    }
    payload = unmasked;
  }

  return { opcode, payload, consumed: offset + maskLen + len };
}

function encodeServerFrame(opcode, payload) {
  const len = payload.length;
  let header;
  if (len < 126) {
    header = Buffer.from([0x80 | opcode, len]);
  } else if (len <= 0xffff) {
    header = Buffer.allocUnsafe(4);
    header[0] = 0x80 | opcode;
    header[1] = 126;
    header.writeUInt16BE(len, 2);
  } else {
    header = Buffer.allocUnsafe(10);
    header[0] = 0x80 | opcode;
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(len), 2);
  }
  return Buffer.concat([header, payload]);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.PORT ?? 49363);
  const server = createRelayServer();
  server.listen(port, "0.0.0.0", () => {
    console.log(`AgyPager Relay listening on :${port}`);
  });
}
