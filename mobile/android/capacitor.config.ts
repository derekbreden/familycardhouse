import type { CapacitorConfig } from "@capacitor/cli";

/**
 * Family Card House Android Companion Configuration (Capacitor 6).
 *
 * - Runs the local shell under `https://app.familycardhouse.local` (`androidScheme: "https"`)
 *   so WebRTC camera/microphone access, WebCrypto, and persistent storage operate in a
 *   Secure Context.
 * - External hosts strictly enforce HTTPS (`cleartext: false` + `network_security_config.xml`),
 *   while home Wi-Fi / loopback hosts remain reachable when opening a local invitation link.
 */
const config: CapacitorConfig = {
  appId: "com.familycardhouse.android",
  appName: "Family Card House",
  webDir: "web",
  server: {
    androidScheme: "https",
    hostname: "app.familycardhouse.local",
    cleartext: false,
    allowNavigation: [
      "familycardhouse.com",
      "*.familycardhouse.com",
      "fch-relay.derekbreden.workers.dev",
      "*.local",
      "*.lan",
      "*.home.arpa",
      "localhost",
      "127.0.0.1",
      "10.0.2.2",
      "10.*.*.*",
      "192.168.*.*",
    ],
  },
  android: {
    allowMixedContent: true,
    captureInput: false,
    webContentsDebuggingEnabled: false,
    appendUserAgent: "FamilyCardHouseAndroid/0.3.6",
  },
};

export default config;
