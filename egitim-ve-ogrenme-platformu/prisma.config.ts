import path from "node:path";
import { defineConfig } from "prisma/config";

// Prisma 7 .env dosyasini kendisi okumaz; ortamda zaten tanimli degiskenler ezilmez.
try {
  process.loadEnvFile();
} catch {
  // .env yok
}

// Goreli yollar Prisma 6'daki gibi prisma/ klasorune goredir (src/lib/database-url.ts ile ayni kural).
const file = (process.env.DATABASE_URL || "file:./dev.db").replace(/^file:/, "");

export default defineConfig({
  schema: "prisma/schema.prisma",
  datasource: { url: `file:${path.resolve("prisma", file).replace(/\\/g, "/")}` },
});
