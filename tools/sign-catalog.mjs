// Signs launcher/catalog/launcher-catalog.toml with XDTools' own Ed25519 key.
//
//   node sign-catalog.mjs <xdcraft-root>
//
// The private key is created on first use and kept outside the source tree, in
// %USERPROFILE%\.xdtools\keys\catalog-signing-key.pem. Only the public key goes into the
// launcher (launcher/crates/core/assets/launcher-catalog-public-key.pem), replacing upstream's,
// so the launcher's existing signature checks accept this catalog and nothing else.
import { generateKeyPairSync, createPrivateKey, createPublicKey, sign } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const root = process.argv[2];
if (!root) {
  console.error("usage: node sign-catalog.mjs <xdcraft-root>");
  process.exit(2);
}
const keyDir = join(homedir(), ".xdtools", "keys");
const keyPath = join(keyDir, "catalog-signing-key.pem");
if (!existsSync(keyPath)) {
  mkdirSync(keyDir, { recursive: true });
  const { privateKey } = generateKeyPairSync("ed25519");
  writeFileSync(keyPath, privateKey.export({ type: "pkcs8", format: "pem" }), { mode: 0o600 });
  console.log(`created signing key at ${keyPath}`);
}
const privateKey = createPrivateKey(readFileSync(keyPath));
const publicPem = createPublicKey(privateKey).export({ type: "spki", format: "pem" });
writeFileSync(join(root, "launcher", "crates", "core", "assets", "launcher-catalog-public-key.pem"), publicPem);

const catalogDir = join(root, "launcher", "catalog");
for (const name of ["launcher-catalog.toml"]) {
  const bytes = readFileSync(join(catalogDir, name));
  writeFileSync(join(catalogDir, `${name}.sig`), sign(null, bytes, privateKey).toString("base64") + "\n");
  console.log(`signed ${name} (${bytes.length} bytes)`);
}
