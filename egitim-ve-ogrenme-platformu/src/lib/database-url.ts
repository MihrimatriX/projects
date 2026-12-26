import path from "node:path";

/**
 * libsql icin SQLite adresi. DATABASE_URL verilirse (testler, masaustu surumu) o dosya, yoksa prisma/dev.db.
 * Goreli yollar Prisma 6'daki gibi prisma/ klasorune goredir; libsql adresi URI olarak cozdugu icin % ve # kacislanir.
 */
export function databaseUrl(url = process.env.DATABASE_URL || "file:./dev.db"): string {
  const file = path.resolve(/* turbopackIgnore: true */ process.cwd(), "prisma", url.replace(/^file:/, ""));
  return `file:${file.replace(/\\/g, "/").replace(/%/g, "%25").replace(/#/g, "%23")}`;
}
