// 動いている relay に、独立した実装 (@noble/curves) で署名した event を送って確かめる。
//
// 使い方: bun scripts/smoke.mjs [ポート] (既定値 7777)
// 確認用の event が保存されるので、普段使うデータベースでは実行しない。
import assert from "node:assert/strict";
import { schnorr } from "@noble/curves/secp256k1.js";
import { sha256 } from "@noble/hashes/sha2.js";
import { bytesToHex } from "@noble/hashes/utils.js";

const port = process.argv[2] ?? "7777";
const http = `http://127.0.0.1:${port}`;

function sign(fields, key) {
  const event = {
    pubkey: bytesToHex(schnorr.getPublicKey(key)),
    created_at: Math.floor(Date.now() / 1000),
    kind: 1,
    tags: [],
    content: "",
    ...fields,
  };
  const { pubkey, created_at, kind, tags, content } = event;
  const hash = sha256(
    new TextEncoder().encode(JSON.stringify([0, pubkey, created_at, kind, tags, content])),
  );
  return { ...event, id: bytesToHex(hash), sig: bytesToHex(schnorr.sign(hash, key)) };
}

async function connect() {
  const socket = new WebSocket(`ws://127.0.0.1:${port}`);
  const messages = [];
  const waiting = [];
  socket.onmessage = ({ data }) => {
    messages.push(JSON.parse(data));
    waiting.splice(0).forEach((resolve) => resolve());
  };
  await new Promise((resolve, reject) => {
    socket.onopen = resolve;
    socket.onerror = () => reject(new Error("could not connect"));
  });
  return {
    socket,
    send: (...message) => socket.send(JSON.stringify(message)),
    async next() {
      const deadline = Date.now() + 10_000;
      while (messages.length === 0) {
        const left = deadline - Date.now();
        assert(left > 0, "timed out waiting for a message");
        await new Promise((resolve) => {
          waiting.push(resolve);
          setTimeout(resolve, left);
        });
      }
      return messages.shift();
    },
  };
}

const newKey = () => schnorr.utils.randomSecretKey();

// --- HTTP ---
{
  const info = await fetch(http, { headers: { accept: "application/nostr+json" } });
  assert.equal(info.status, 200);
  assert.equal(info.headers.get("content-type"), "application/nostr+json");
  assert.equal(info.headers.get("access-control-allow-origin"), "*");
  assert.equal((await info.json()).name, "tasuki");
  assert.equal((await fetch(http)).status, 200);
  assert.equal((await fetch(http, { method: "OPTIONS" })).status, 204);
  assert.equal((await fetch(http, { method: "POST", body: "x" })).status, 405);
}

// --- 保存、取得、配信 ---
{
  const key = newKey();
  const [alice, bob] = await Promise.all([connect(), connect()]);
  const control = String.fromCharCode(...Array(32).keys());
  const event = sign({ content: `${control}"\\/é😀\u2028`, tags: [["t", "smoke"]] }, key);

  bob.send("REQ", "live", { authors: [event.pubkey] });
  assert.deepEqual(await bob.next(), ["EOSE", "live"]);

  alice.send("EVENT", event);
  assert.deepEqual(await alice.next(), ["OK", event.id, true, ""]);
  assert.deepEqual(await bob.next(), ["EVENT", "live", event]);

  alice.send("EVENT", event);
  assert.match((await alice.next())[3], /^duplicate:/);
  alice.send("EVENT", { ...event, content: "tampered" });
  assert.equal((await alice.next())[2], false);
  alice.socket.send("not json");
  assert.equal((await alice.next())[0], "NOTICE");
  alice.socket.send(new Uint8Array([1, 2, 3]));
  assert.equal((await alice.next())[0], "NOTICE");

  alice.send("REQ", "stored", { ids: [event.id], "#t": ["smoke"] });
  assert.deepEqual(await alice.next(), ["EVENT", "stored", event]);
  assert.deepEqual(await alice.next(), ["EOSE", "stored"]);
  alice.socket.close();
  bob.socket.close();
}

// --- 同時に接続したクライアントの全員に、全員の event が届く ---
{
  const CLIENTS = 20;
  const EVENTS = 5;
  const clients = await Promise.all(Array.from({ length: CLIENTS }, connect));
  const keys = clients.map(newKey);
  const authors = keys.map((key) => bytesToHex(schnorr.getPublicKey(key)));
  await Promise.all(
    clients.map(async (client) => {
      client.send("REQ", "all", { authors });
      assert.deepEqual(await client.next(), ["EOSE", "all"]);
    }),
  );
  clients.forEach((client, i) => {
    for (let n = 0; n < EVENTS; n++) {
      client.send("EVENT", sign({ content: `${n}` }, keys[i]));
    }
  });
  await Promise.all(
    clients.map(async (client) => {
      const delivered = new Set();
      let accepted = 0;
      while (delivered.size < CLIENTS * EVENTS || accepted < EVENTS) {
        const message = await client.next();
        if (message[0] === "OK") {
          assert.equal(message[2], true, message[3]);
          accepted++;
        } else {
          delivered.add(message[2].id);
        }
      }
      client.socket.close();
    }),
  );
}

console.log("smoke test passed");
process.exit(0);
