import { createRequire } from "node:module";

const { app, shell } = createRequire(import.meta.url)("electron") as typeof import("electron");

/**
 * Pencereler yalnızca uygulamanın kendi sayfasını gösterir: yeni pencere açılmaz, dış http(s)
 * bağlantıları varsayılan tarayıcıya gider, uygulama içi gezinme engellenir.
 */
export function guardNavigation(devServerUrl = process.env.VITE_DEV_SERVER_URL): void {
  const openInBrowser = (url: string) => {
    if (/^https?:/i.test(url)) void shell.openExternal(url);
  };
  app.on("web-contents-created", (_event, contents) => {
    contents.setWindowOpenHandler(({ url }) => {
      openInBrowser(url);
      return { action: "deny" };
    });
    contents.on("will-frame-navigate", (event) => {
      if (!/^(https?|file):/i.test(event.url)) return;
      if (devServerUrl && event.url.startsWith(devServerUrl)) return;
      event.preventDefault();
      openInBrowser(event.url);
    });
  });
}
