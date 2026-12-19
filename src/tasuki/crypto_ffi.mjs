import { schnorr } from "@noble/curves/secp256k1.js";
import { sha256 } from "@noble/hashes/sha2.js";
import { bytesToHex, hexToBytes } from "@noble/hashes/utils.js";

const encoder = new TextEncoder();

export function sha256Hex(text) {
  return bytesToHex(sha256(encoder.encode(text)));
}

export function schnorrVerify(sigHex, msgHex, pubkeyHex) {
  try {
    return schnorr.verify(hexToBytes(sigHex), hexToBytes(msgHex), hexToBytes(pubkeyHex));
  } catch {
    return false;
  }
}

// 以下はテストとツール用。relay 本体では使わない。
export function schnorrSign(msgHex, secretKeyHex) {
  return bytesToHex(schnorr.sign(hexToBytes(msgHex), hexToBytes(secretKeyHex)));
}

export function schnorrPublicKey(secretKeyHex) {
  return bytesToHex(schnorr.getPublicKey(hexToBytes(secretKeyHex)));
}
