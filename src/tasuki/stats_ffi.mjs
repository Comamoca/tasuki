import { List } from "../gleam.mjs";

// "day\tmetric" -> count
export function create() {
  return new Map();
}

export function today() {
  return new Date().toISOString().slice(0, 10);
}

export function add(stats, day, metric, count) {
  const key = `${day}\t${metric}`;
  stats.set(key, (stats.get(key) ?? 0) + count);
}

// 溜まったカウンタをすべて取り出し、空にする。
// [#(day, metric, count)]
export function take(stats) {
  const entries = [];
  for (const [key, count] of stats) {
    const [day, metric] = key.split("\t");
    entries.push([day, metric, count]);
  }
  stats.clear();
  return List.fromArray(entries);
}

export function setInterval_(ms, f) {
  setInterval(f, ms);
}

// 終了時に f を同期的に呼ぶ。シグナルで止まる場合はその後に終了する。
export function onExit(f) {
  let done = false;
  const once = () => {
    if (!done) {
      done = true;
      f();
    }
  };
  process.on("beforeExit", once);
  for (const signal of ["SIGINT", "SIGTERM"]) {
    process.on(signal, () => {
      once();
      process.exit(0);
    });
  }
}
