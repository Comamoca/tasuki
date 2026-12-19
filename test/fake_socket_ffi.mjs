import { List } from "./gleam.mjs";

// hinoto の WebSocket ラッパーと同じ形 ({ inner }) で、送信内容を記録する。
export function create() {
  const sent = [];
  return { inner: { sent, send(text) { sent.push(text); } } };
}

export function sent(socket) {
  return List.fromArray(socket.inner.sent);
}
