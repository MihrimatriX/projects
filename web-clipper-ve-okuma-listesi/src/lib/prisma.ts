import { PrismaLibSql } from "@prisma/adapter-libsql";
import { PrismaClient } from "@prisma/client";
import { databaseUrl } from "@/lib/database-url";

const globalForPrisma = globalThis as unknown as { prisma: PrismaClient | undefined };

function createPrismaClient() {
  return new PrismaClient({
    // unixepoch-ms: Prisma 6'nin yazdigi mevcut veritabanlariyla ayni tarih bicimi. Varsayilan (iso8601)
    // eski ve yeni kayitlari ayni sutunda karistirir, tarihe gore siralama bozulur.
    adapter: new PrismaLibSql({ url: databaseUrl() }, { timestampFormat: "unixepoch-ms" }),
    log: process.env.NODE_ENV === "development" ? ["error", "warn"] : ["error"],
  });
}

export const prisma = globalForPrisma.prisma ?? createPrismaClient();

if (process.env.NODE_ENV !== "production") globalForPrisma.prisma = prisma;
