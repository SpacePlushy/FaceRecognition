// Copy the Human model files needed for face detect + mesh + description from
// the installed package into web/public/models so they're served same-origin.
import { mkdirSync, copyFileSync, existsSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";

const SRC = fileURLToPath(new URL("../node_modules/@vladmandic/human/models/", import.meta.url));
const OUT = fileURLToPath(new URL("../public/models/", import.meta.url));

// detector (blazeface) + mesh (facemesh) + description/embedding (faceres)
const FILES = [
  "blazeface.json",
  "blazeface.bin",
  "facemesh.json",
  "facemesh.bin",
  "faceres.json",
  "faceres.bin",
];

if (!existsSync(SRC)) {
  console.error(`Source models not found at ${SRC}. Is @vladmandic/human installed?`);
  process.exit(1);
}

mkdirSync(OUT, { recursive: true });
let copied = 0;
for (const f of FILES) {
  const src = SRC + f;
  if (!existsSync(src)) {
    console.error(`MISSING in package: ${f}`);
    process.exitCode = 1;
    continue;
  }
  copyFileSync(src, OUT + f);
  copied++;
  console.log(`copied ${f} (${(statSync(OUT + f).size / 1e6).toFixed(1)} MB)`);
}
console.log(`\n${copied}/${FILES.length} model files in public/models/`);
