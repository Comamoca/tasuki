import { DatabaseSync } from "node:sqlite";
import { Ok, Error, List } from "../gleam.mjs";

function attempt(f) {
  try {
    return new Ok(f());
  } catch (e) {
    return new Error(String(e?.message ?? e));
  }
}

// 準備済みの文を SQL 文字列ごとにキャッシュする。
function prepare(connection, sql) {
  let statement = connection.statements.get(sql);
  if (statement === undefined) {
    statement = connection.db.prepare(sql);
    statement.setReturnArrays(true);
    connection.statements.set(sql, statement);
  }
  return statement;
}

export function open(path) {
  return attempt(() => ({ db: new DatabaseSync(path), statements: new Map() }));
}

export function close(connection) {
  connection.statements.clear();
  connection.db.close();
}

export function exec(connection, sql) {
  return attempt(() => {
    connection.db.exec(sql);
    return undefined;
  });
}

export function run(connection, sql, params) {
  return attempt(() => Number(prepare(connection, sql).run(...params.toArray()).changes));
}

export function values(connection, sql, params) {
  return attempt(() => List.fromArray(prepare(connection, sql).all(...params.toArray())));
}

export function identity(x) {
  return x;
}

export function nullValue() {
  return null;
}
