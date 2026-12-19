import { Ok, Error } from "./gleam.mjs";

export function getEnv(name) {
  const value = process.env[name];
  return value === undefined ? new Error(undefined) : new Ok(value);
}
