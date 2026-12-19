import { List } from "../gleam.mjs";

// connection id -> { socket, subscriptions: Map<subscription id, filters> }
export function create() {
  return new Map();
}

export function newConnectionId() {
  return crypto.randomUUID();
}

export function register(hub, id, socket) {
  hub.set(id, { socket, subscriptions: new Map() });
}

export function unregister(hub, id) {
  hub.delete(id);
}

export function subscriptionCount(hub, id) {
  return hub.get(id)?.subscriptions.size ?? 0;
}

export function hasSubscription(hub, id, subscriptionId) {
  return hub.get(id)?.subscriptions.has(subscriptionId) ?? false;
}

export function subscribe(hub, id, subscriptionId, filters) {
  hub.get(id)?.subscriptions.set(subscriptionId, filters);
}

export function unsubscribe(hub, id, subscriptionId) {
  hub.get(id)?.subscriptions.delete(subscriptionId);
}

export function connectionCount(hub) {
  return hub.size;
}

// [#(socket, [#(subscription id, filters)])]
export function entries(hub) {
  const result = [];
  for (const { socket, subscriptions } of hub.values()) {
    result.push([socket, List.fromArray([...subscriptions.entries()])]);
  }
  return List.fromArray(result);
}
