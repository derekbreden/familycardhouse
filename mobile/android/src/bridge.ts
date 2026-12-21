/**
 * Android WebView bridge for Family Card House.
 *
 * Exposes `window.__FCH_NATIVE_PREFS__` and `window.fchNative`, synchronizes personal
 * preferences across local views, and routes Android App Links
 * (`https://familycardhouse.com/join/...`) and `familycardhouse://` URLs directly back
 * to the player's seat.
 */

import {
  type HouseBookmark,
  type ParsedInviteLink,
  loadSavedHouses,
  parseInviteLink,
  recordHouseVisit,
  removeSavedHouse,
} from "./invite.js";
import {
  type KeyValueStorageAdapter,
  type PersonalPrefs,
  DEFAULT_PERSONAL_PREFS,
  loadPersonalPrefs,
  resetPersonalPrefs,
  savePersonalPrefs,
} from "./prefs.js";

export const BRIDGE_VERSION = 1;
export const CLOUD_HOUSE_PRODUCT_ID = "fch_cloud_house_monthly";
export const DEFAULT_MANAGED_PROVISION_URL =
  "https://relay.familycardhouse.com/v1/managed/google/provision";
export const ANDROID_PACKAGE_NAME = "com.familycardhouse.android";

export interface AppUrlOpenEvent {
  url: string;
}

export interface AppPluginLike {
  addListener(
    eventName: "appUrlOpen",
    listenerFunc: (event: AppUrlOpenEvent) => void,
  ): Promise<{ remove: () => Promise<void> }>;
  getLaunchUrl?: () => Promise<{ url?: string } | undefined>;
}

export interface PlayBillingPurchaseResult {
  purchaseToken?: string;
  orderId?: string;
  packageName?: string;
  productId?: string;
  cancelled?: boolean;
}

export interface PlayBillingOfferDetails {
  productId: string;
  formattedPrice: string;
  currencyCode?: string;
}

export interface PlayBillingPluginLike {
  purchaseSubscription(options: {
    productId: string;
  }): Promise<PlayBillingPurchaseResult>;
  getSubscriptionOffer?(options: {
    productId: string;
  }): Promise<PlayBillingOfferDetails | null | undefined>;
}

export interface CloudHouseSubscribeResult {
  status: "provisioned" | "cancelled" | "unavailable" | "error";
  message: string;
  houseId?: string;
  inviteUrl?: string;
  adminToken?: string;
}

export interface PlatformInfo {
  platform: "android";
  isNative: true;
  bridgeVersion: number;
  appVersion: string;
  pictureInPictureSupported: boolean;
}

export interface FchNativeBridge {
  readonly platform: "android";
  readonly bridgeVersion: number;
  getPlatformInfo(): Promise<PlatformInfo>;
  getPersonalPrefs(): Promise<PersonalPrefs>;
  savePersonalPrefs(nextPrefs: Partial<Record<string, unknown>>): Promise<PersonalPrefs>;
  resetPersonalPrefs(): Promise<PersonalPrefs>;
  listSavedHouses(): Promise<HouseBookmark[]>;
  openInviteLink(rawUrl: string, name?: string): Promise<{ invite: ParsedInviteLink; bookmark: HouseBookmark }>;
  removeSavedHouse(bookmarkId: string): Promise<HouseBookmark[]>;
  getCloudProductOffer(options?: { productId?: string }): Promise<PlayBillingOfferDetails>;
  subscribeCloudHouse(options?: { productId?: string }): Promise<CloudHouseSubscribeResult>;
  dispose(): Promise<void>;
}

export interface BridgeWindowLike {
  __FCH_NATIVE_PREFS__?: Readonly<PersonalPrefs>;
  fchNative?: FchNativeBridge;
  location?: { href: string; hash: string; assign?: (url: string) => void };
  matchMedia?: (query: string) => { matches: boolean };
  document?: {
    documentElement?: {
      setAttribute(name: string, value: string): void;
    };
  };
  dispatchEvent?: (event: unknown) => boolean;
}

export interface AndroidBridgeDependencies {
  storage: KeyValueStorageAdapter;
  app?: AppPluginLike;
  billing?: PlayBillingPluginLike;
  provisionUrl?: string;
  fetchImpl?: typeof fetch;
  appVersion?: string;
  onNavigateToHouse?: (invite: ParsedInviteLink, bookmark: HouseBookmark) => void;
  onInvalidDeepLink?: (rawUrl: string, error: Error) => void;
  now?: () => Date;
}

export function createMemoryStorageAdapter(): KeyValueStorageAdapter {
  const map = new Map<string, string>();
  return {
    async get({ key }) {
      return { value: map.has(key) ? (map.get(key) ?? null) : null };
    },
    async set({ key, value }) {
      map.set(key, value);
    },
    async remove({ key }) {
      map.delete(key);
    },
  };
}

function applyPrefsToWindow(targetWindow: BridgeWindowLike | undefined, prefs: PersonalPrefs): void {
  if (!targetWindow) return;
  const frozen = Object.freeze({ ...prefs });
  targetWindow.__FCH_NATIVE_PREFS__ = frozen;
  const root = targetWindow.document?.documentElement;
  if (root) {
    root.setAttribute("data-native-shell", "android");
    root.setAttribute("data-handedness", prefs.handedness);
    root.setAttribute("data-index-size", prefs.index_size);
    root.setAttribute("data-contrast", String(prefs.high_contrast));
    root.setAttribute("data-appearance", prefs.appearance);
    const system = targetWindow.matchMedia?.("(prefers-color-scheme: dark)")?.matches ? "dark" : "light";
    root.setAttribute("data-theme", prefs.appearance === "system" ? system : prefs.appearance);
  }
  if (typeof targetWindow.dispatchEvent === "function") {
    const event =
      typeof CustomEvent === "function"
        ? new CustomEvent("fch:native-prefs", { detail: frozen })
        : { type: "fch:native-prefs", detail: frozen };
    targetWindow.dispatchEvent(event);
  }
}

export async function installFchAndroidBridge(
  targetWindow: BridgeWindowLike,
  deps: AndroidBridgeDependencies,
): Promise<FchNativeBridge> {
  const appVersion = deps.appVersion ?? "0.3.5";
  const now = deps.now ?? (() => new Date());
  let listenerHandle: { remove: () => Promise<void> } | null = null;

  const initialPrefs = await loadPersonalPrefs(deps.storage);
  applyPrefsToWindow(targetWindow, initialPrefs);

  async function handleIncomingInvite(
    rawUrl: string,
    name?: string,
  ): Promise<{ invite: ParsedInviteLink; bookmark: HouseBookmark }> {
    const invite = parseInviteLink(rawUrl);
    const bookmark = await recordHouseVisit(deps.storage, invite, {
      name,
      visitedAt: now(),
    });
    if (deps.onNavigateToHouse) {
      deps.onNavigateToHouse(invite, bookmark);
    } else if (targetWindow.location) {
      if (typeof targetWindow.location.assign === "function") {
        targetWindow.location.assign(invite.destinationURL);
      } else {
        targetWindow.location.href = invite.destinationURL;
      }
    }
    return { invite, bookmark };
  }

  const bridge: FchNativeBridge = Object.freeze({
    platform: "android",
    bridgeVersion: BRIDGE_VERSION,

    async getPlatformInfo(): Promise<PlatformInfo> {
      return {
        platform: "android",
        isNative: true,
        bridgeVersion: BRIDGE_VERSION,
        appVersion,
        pictureInPictureSupported: true,
      };
    },

    async getPersonalPrefs(): Promise<PersonalPrefs> {
      const prefs = await loadPersonalPrefs(deps.storage);
      applyPrefsToWindow(targetWindow, prefs);
      return prefs;
    },

    async savePersonalPrefs(nextPrefs: Partial<Record<string, unknown>>): Promise<PersonalPrefs> {
      const saved = await savePersonalPrefs(deps.storage, nextPrefs);
      applyPrefsToWindow(targetWindow, saved);
      return saved;
    },

    async resetPersonalPrefs(): Promise<PersonalPrefs> {
      const reset = await resetPersonalPrefs(deps.storage);
      applyPrefsToWindow(targetWindow, reset);
      return reset;
    },

    async listSavedHouses(): Promise<HouseBookmark[]> {
      return loadSavedHouses(deps.storage);
    },

    async openInviteLink(
      rawUrl: string,
      name?: string,
    ): Promise<{ invite: ParsedInviteLink; bookmark: HouseBookmark }> {
      return handleIncomingInvite(rawUrl, name);
    },

    async removeSavedHouse(bookmarkId: string): Promise<HouseBookmark[]> {
      return removeSavedHouse(deps.storage, bookmarkId);
    },

    async getCloudProductOffer(options?: { productId?: string }): Promise<PlayBillingOfferDetails> {
      const productId = options?.productId ?? CLOUD_HOUSE_PRODUCT_ID;
      if (deps.billing && typeof deps.billing.getSubscriptionOffer === "function") {
        try {
          const offer = await deps.billing.getSubscriptionOffer({ productId });
          if (offer && typeof offer.formattedPrice === "string" && offer.formattedPrice.trim()) {
            return {
              productId,
              formattedPrice: offer.formattedPrice.trim(),
              currencyCode: offer.currencyCode,
            };
          }
        } catch {
          // Fall back to default USD display label when Play Billing query is unavailable offline.
        }
      }
      return { productId, formattedPrice: "$20 / month", currencyCode: "USD" };
    },

    async subscribeCloudHouse(options?: { productId?: string }): Promise<CloudHouseSubscribeResult> {
      const productId = options?.productId ?? CLOUD_HOUSE_PRODUCT_ID;
      if (!deps.billing || typeof deps.billing.purchaseSubscription !== "function") {
        return {
          status: "unavailable",
          message:
            "Google Play subscriptions open once Always-on house is active in Google Play. Play all six games offline right now, or join a family invite link for free.",
        };
      }

      let purchase: PlayBillingPurchaseResult;
      try {
        purchase = await deps.billing.purchaseSubscription({ productId });
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        if (/cancel/i.test(msg)) {
          return {
            status: "cancelled",
            message: "Subscription canceled. No charge was made.",
          };
        }
        return {
          status: "error",
          message: msg || "Google Play could not start your subscription. Try again in a moment.",
        };
      }

      if (purchase?.cancelled) {
        return {
          status: "cancelled",
          message: "Subscription canceled. No charge was made.",
        };
      }

      if (!purchase?.purchaseToken) {
        return {
          status: "error",
          message:
            "Google Play did not return a purchase token. Check Google Play Subscriptions before trying again.",
        };
      }

      const fetchFn = deps.fetchImpl ?? globalThis.fetch;
      if (typeof fetchFn !== "function") {
        return {
          status: "error",
          message: "Network setup is unavailable on this device. Try again when online.",
        };
      }

      const provisionUrl = deps.provisionUrl ?? DEFAULT_MANAGED_PROVISION_URL;
      const resolvedProductId = purchase.productId ?? productId;
      try {
        const res = await fetchFn(provisionUrl, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            subscription_id: resolvedProductId,
            purchase_token: purchase.purchaseToken,
            package_name: purchase.packageName ?? ANDROID_PACKAGE_NAME,
            order_id: purchase.orderId ?? null,
          }),
        });
        const data = (await res.json().catch(() => ({}))) as {
          house_id?: string;
          invite_url?: string;
          invite_link?: string;
          invite_code?: string;
          admin_token?: string;
          name?: string;
          message?: string;
        };
        if (res.ok && data.house_id) {
          const inviteUrl =
            typeof data.invite_url === "string"
              ? data.invite_url
              : typeof data.invite_link === "string"
                ? data.invite_link
                : undefined;
          if (inviteUrl) {
            try {
              const invite = parseInviteLink(inviteUrl);
              await recordHouseVisit(deps.storage, invite, {
                name: typeof data.name === "string" ? data.name : "Always-on house",
                visitedAt: now(),
              });
            } catch {
              // Provision succeeded even if the returned invite URL cannot be bookmarked locally.
            }
          }
          return {
            status: "provisioned",
            houseId: String(data.house_id),
            inviteUrl,
            adminToken: typeof data.admin_token === "string" ? data.admin_token : undefined,
            message: "Your Always-on house is ready.",
          };
        }
        return {
          status: "error",
          message:
            (typeof data.message === "string" && data.message) ||
            "Couldn’t finish setting up your Always-on house. Your Google Play receipt is safe — try again in a moment.",
        };
      } catch {
        return {
          status: "error",
          message:
            "Couldn’t reach the server to finish setting up your house. Check your connection and try again.",
        };
      }
    },

    async dispose(): Promise<void> {
      if (listenerHandle) {
        await listenerHandle.remove();
        listenerHandle = null;
      }
    },
  });

  targetWindow.fchNative = bridge;
  if (!targetWindow.__FCH_NATIVE_PREFS__) {
    applyPrefsToWindow(targetWindow, { ...DEFAULT_PERSONAL_PREFS });
  }

  if (deps.app) {
    listenerHandle = await deps.app.addListener("appUrlOpen", (event) => {
      void handleIncomingInvite(event.url).catch((err) => {
        deps.onInvalidDeepLink?.(event.url, err instanceof Error ? err : new Error(String(err)));
      });
    });

    if (typeof deps.app.getLaunchUrl === "function") {
      const launch = await deps.app.getLaunchUrl();
      if (launch?.url) {
        try {
          await handleIncomingInvite(launch.url);
        } catch (err) {
          deps.onInvalidDeepLink?.(
            launch.url,
            err instanceof Error ? err : new Error(String(err)),
          );
        }
      }
    }
  }

  return bridge;
}
