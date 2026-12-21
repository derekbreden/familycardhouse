/**
 * Invitation deep-link parser, saved house bookmarks, and strict origin confinement
 * for Family Card House Android. Mirrors `mobile/ios/Packages/FCHMobileCore`.
 */

import type { KeyValueStorageAdapter } from "./prefs.js";

export type InviteSourceKind =
  | "app_link"
  | "direct_https"
  | "local_network_http"
  | "loopback_http"
  | "custom_scheme";

export interface HouseOrigin {
  scheme: "https" | "http";
  host: string;
  port: number;
  displayString: string;
  isLoopback: boolean;
  isLocalNetwork: boolean;
}

export interface ParsedInviteLink {
  origin: HouseOrigin;
  housePath: string;
  inviteCode: string;
  seatFragment: string | null;
  destinationURL: string;
  sourceKind: InviteSourceKind;
}

export interface HouseBookmark {
  id: string;
  name: string;
  origin: HouseOrigin;
  housePath: string;
  lastInviteCode: string | null;
  relayHouseID?: string;
  seatFragment: string | null;
  lastVisitedAt: string;
}

export class InviteLinkError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.name = "InviteLinkError";
    this.code = code;
  }
}

export const DEFAULT_APP_LINK_HOST = "familycardhouse.com";
export const CUSTOM_SCHEME = "familycardhouse";
export const SAVED_HOUSES_STORAGE_KEY = "com.familycardhouse.android.saved_houses.v1";

function stripBrackets(host: string): string {
  const cleaned = host.trim().toLowerCase();
  if (cleaned.startsWith("[") && cleaned.endsWith("]")) {
    return cleaned.slice(1, -1);
  }
  return cleaned;
}

function parseIPv4Octets(host: string): number[] | null {
  const parts = host.split(".");
  if (parts.length !== 4) return null;
  const octets: number[] = [];
  for (const part of parts) {
    if (!/^\d{1,3}$/.test(part)) return null;
    const val = Number(part);
    if (!Number.isInteger(val) || val < 0 || val > 255) return null;
    octets.push(val);
  }
  return octets;
}

export function isLoopbackHost(host: string): boolean {
  const normalized = stripBrackets(host);
  return (
    normalized === "localhost" ||
    normalized === "127.0.0.1" ||
    normalized === "10.0.2.2" ||
    normalized === "::1" ||
    normalized === "0:0:0:0:0:0:0:1"
  );
}

export function isLocalNetworkHost(host: string): boolean {
  const normalized = stripBrackets(host);
  if (!normalized || isLoopbackHost(normalized)) return false;

  const octets = parseIPv4Octets(normalized);
  if (octets) {
    if (
      (octets[0] === 0 && octets[1] === 0 && octets[2] === 0 && octets[3] === 0) ||
      (octets[0] === 255 && octets[1] === 255 && octets[2] === 255 && octets[3] === 255)
    ) {
      return false;
    }
    if (octets[0] === 10) return true;
    if (octets[0] === 172 && octets[1] >= 16 && octets[1] <= 31) return true;
    if (octets[0] === 192 && octets[1] === 168) return true;
    if (octets[0] === 169 && octets[1] === 254) return true;
    if (octets[0] === 100 && octets[1] >= 64 && octets[1] <= 127) return true;
    return false;
  }

  if (normalized.includes(":")) {
    const first = normalized.split(":", 1)[0];
    const value = Number.parseInt(first, 16);
    if (!Number.isNaN(value)) {
      if ((value & 0xfe00) === 0xfc00) return true;
      if ((value & 0xffc0) === 0xfe80) return true;
    }
    return false;
  }

  const trimmedDot = normalized.endsWith(".") ? normalized.slice(0, -1) : normalized;
  for (const suffix of [".local", ".lan", ".home.arpa"]) {
    if (trimmedDot.endsWith(suffix)) {
      const prefix = trimmedDot.slice(0, -suffix.length);
      if (
        prefix.length > 0 &&
        !prefix.startsWith(".") &&
        !prefix.endsWith(".") &&
        !prefix.includes("..")
      ) {
        return true;
      }
    }
  }
  return false;
}

function buildOrigin(scheme: "https" | "http", rawHost: string, explicitPort?: string): HouseOrigin {
  const host = stripBrackets(rawHost);
  if (!host) {
    throw new InviteLinkError("MISSING_HOST", "The invite link is missing a host address.");
  }
  const defaultPort = scheme === "https" ? 443 : 80;
  const port = explicitPort ? Number(explicitPort) : defaultPort;
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new InviteLinkError("INVALID_PORT", "Port must be between 1 and 65535.");
  }
  const loopback = isLoopbackHost(host);
  const localNetwork = isLocalNetworkHost(host);
  if (scheme === "http" && !loopback && !localNetwork) {
    throw new InviteLinkError(
      "INSECURE_PUBLIC_HTTP",
      `Plain HTTP is only allowed for home Wi-Fi or loopback hosts. Use https:// for '${host}'.`,
    );
  }
  const formattedHost = host.includes(":") ? `[${host}]` : host;
  const displayString =
    port === defaultPort ? `${scheme}://${formattedHost}` : `${scheme}://${formattedHost}:${port}`;
  return {
    scheme,
    host,
    port,
    displayString,
    isLoopback: loopback,
    isLocalNetwork: localNetwork,
  };
}

export function validateHouseOrigin(rawOrigin: string): HouseOrigin {
  const trimmed = rawOrigin.trim();
  if (!trimmed || /[\s\x00-\x1f\x7f]/.test(trimmed)) {
    throw new InviteLinkError("INVALID_URL", "Enter a valid house origin URL.");
  }
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    throw new InviteLinkError("INVALID_URL", "Enter a valid https:// or local Wi-Fi http:// origin.");
  }
  const scheme = parsed.protocol.replace(/:$/, "").toLowerCase();
  if (scheme !== "https" && scheme !== "http") {
    throw new InviteLinkError("UNTRUSTED_SCHEME", `Unsupported link scheme '${scheme}'.`);
  }
  if (parsed.username || parsed.password) {
    throw new InviteLinkError(
      "EMBEDDED_CREDENTIALS",
      "Invite links must not include embedded usernames or passwords.",
    );
  }
  return buildOrigin(scheme, parsed.hostname, parsed.port);
}

function validateInviteCode(raw: string): string {
  const trimmed = raw.trim();
  if (!trimmed) {
    throw new InviteLinkError("MISSING_INVITE_CODE", "The invite link does not include a join code.");
  }
  if (!/^[A-Za-z0-9_-]{4,128}$/.test(trimmed)) {
    throw new InviteLinkError(
      "INVALID_INVITE_CODE",
      "The invite join code contains unsupported characters.",
    );
  }
  return trimmed;
}

function validateHousePath(raw: string): string {
  let cleaned = raw.trim().replace(/\/{2,}/g, "/");
  while (cleaned.length > 1 && cleaned.endsWith("/")) {
    cleaned = cleaned.slice(0, -1);
  }
  if (!cleaned || cleaned === "/") return "";
  if (!cleaned.startsWith("/")) {
    cleaned = `/${cleaned}`;
  }
  const segments = cleaned.split("/").filter(Boolean);
  for (const seg of segments) {
    if (seg === "." || seg === ".." || !/^[A-Za-z0-9_-]+$/.test(seg)) {
      throw new InviteLinkError("INVALID_HOUSE_PATH", "The invite link contains an invalid house path.");
    }
  }
  return `/${segments.join("/")}`;
}

function sanitizeFragment(rawHash: string): string | null {
  const stripped = rawHash.startsWith("#") ? rawHash.slice(1) : rawHash;
  const trimmed = stripped.trim();
  if (!trimmed || trimmed.length > 512 || /[\x00-\x1f\x7f]/.test(trimmed)) {
    return null;
  }
  return trimmed;
}

function buildDestinationURL(
  origin: HouseOrigin,
  housePath: string,
  inviteCode: string,
  seatFragment: string | null,
): string {
  const suffix = seatFragment ? `#${seatFragment}` : "";
  const path = inviteCode ? `/join/${inviteCode}` : "/";
  return `${origin.displayString}${housePath}${path}${suffix}`;
}

export function parseInviteLink(rawInput: string): ParsedInviteLink {
  const trimmed = rawInput.trim();
  if (!trimmed) {
    throw new InviteLinkError("EMPTY", "Paste a Family Card House invite link.");
  }
  if (/[\s\x00-\x1f\x7f]/.test(trimmed)) {
    throw new InviteLinkError("INVALID_URL", "Invite links cannot contain spaces or control characters.");
  }

  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    throw new InviteLinkError("INVALID_URL", "That does not look like a valid invite link.");
  }

  const scheme = parsed.protocol.replace(/:$/, "").toLowerCase();
  if (parsed.username || parsed.password) {
    throw new InviteLinkError(
      "EMBEDDED_CREDENTIALS",
      "Invite links must not include embedded usernames or passwords.",
    );
  }

  if (scheme === CUSTOM_SCHEME) {
    const wrapped = parsed.searchParams.get("url");
    if (wrapped) {
      const inner = parseInviteLink(wrapped);
      const overrideFrag = sanitizeFragment(parsed.hash) ?? inner.seatFragment;
      return {
        ...inner,
        seatFragment: overrideFrag,
        destinationURL: inner.destinationURL.split("#")[0] + (overrideFrag ? "#" + overrideFrag : ""),
        sourceKind: "custom_scheme",
      };
    }

    const hostToken = parsed.hostname.toLowerCase();
    const segments = parsed.pathname.split("/").filter(Boolean);
    if (hostToken !== "join" && segments[0]?.toLowerCase() !== "join") {
      throw new InviteLinkError("INVALID_URL", "Custom scheme links must use familycardhouse://join.");
    }

    const pathCode = hostToken === "join" ? segments[0] : segments[1];
    const inviteCode = validateInviteCode(parsed.searchParams.get("code") ?? pathCode ?? "");
    const rawOrigin =
      parsed.searchParams.get("host") ??
      parsed.searchParams.get("origin") ??
      `https://${DEFAULT_APP_LINK_HOST}`;
    const origin = validateHouseOrigin(rawOrigin);
    const housePath = validateHousePath(parsed.searchParams.get("house") ?? "");
    const seatFragment = sanitizeFragment(parsed.hash);
    return {
      origin,
      housePath,
      inviteCode,
      seatFragment,
      destinationURL: buildDestinationURL(origin, housePath, inviteCode, seatFragment),
      sourceKind: "custom_scheme",
    };
  }

  if (scheme !== "https" && scheme !== "http") {
    throw new InviteLinkError("UNTRUSTED_SCHEME", `Unsupported link scheme '${scheme}'.`);
  }

  const origin = buildOrigin(scheme, parsed.hostname, parsed.port);
  let sourceKind: InviteSourceKind;
  if (scheme === "https") {
    sourceKind =
      origin.host === DEFAULT_APP_LINK_HOST || origin.host.endsWith(`.${DEFAULT_APP_LINK_HOST}`)
        ? "app_link"
        : "direct_https";
  } else if (origin.isLoopback) {
    sourceKind = "loopback_http";
  } else {
    sourceKind = "local_network_http";
  }

  const segments = parsed.pathname.split("/").filter(Boolean);
  const seatFragment = sanitizeFragment(parsed.hash);
  const managed = /^\/v1\/managed\/[A-Za-z0-9_-]{16,64}\/?$/.test(parsed.pathname);
  if ((!segments.length || managed) && /^seat=[a-fA-F0-9]{32}$/.test(seatFragment ?? "")) {
    const housePath = validateHousePath(parsed.pathname);
    return {
      origin,
      housePath,
      inviteCode: "",
      seatFragment,
      destinationURL: buildDestinationURL(origin, housePath, "", seatFragment),
      sourceKind,
    };
  }
  const joinIndex = segments.findIndex((seg) => seg.toLowerCase() === "join");
  if (joinIndex === -1) {
    throw new InviteLinkError("MISSING_INVITE_CODE", "The invite link does not include a /join path.");
  }

  const prefixSegments = segments.slice(0, joinIndex);
  const housePath = validateHousePath(prefixSegments.length > 0 ? `/${prefixSegments.join("/")}` : "");
  const trailing = segments.slice(joinIndex + 1);
  if (trailing.length > 1) {
    throw new InviteLinkError("INVALID_INVITE_CODE", "Unexpected path segments after /join/.");
  }

  const relayCode = parsed.searchParams.get("invite");
  const inviteCode = validateInviteCode(relayCode ?? trailing[0] ?? parsed.searchParams.get("code") ?? "");
  const destinationURL = relayCode && trailing[0]
    ? buildDestinationURL(origin, housePath, validateInviteCode(trailing[0]), null) +
      "?invite=" + inviteCode + (seatFragment ? "#" + seatFragment : "")
    : buildDestinationURL(origin, housePath, inviteCode, seatFragment);
  return {
    origin,
    housePath,
    inviteCode,
    seatFragment,
    destinationURL,
    sourceKind,
  };
}

export function isSameHouseOrigin(candidateURL: string, allowedOrigin: HouseOrigin): boolean {
  try {
    const parsed = new URL(candidateURL);
    const scheme = parsed.protocol.replace(/:$/, "").toLowerCase();
    if (scheme !== "https" && scheme !== "http") return false;
    const defaultPort = scheme === "https" ? 443 : 80;
    const port = parsed.port ? Number(parsed.port) : defaultPort;
    return (
      scheme === allowedOrigin.scheme &&
      stripBrackets(parsed.hostname) === allowedOrigin.host &&
      port === allowedOrigin.port
    );
  } catch {
    return false;
  }
}

export function isAllowedNavigationURL(candidateURL: string, allowedOrigin: HouseOrigin): boolean {
  if (candidateURL === "about:blank") return true;
  return isSameHouseOrigin(candidateURL, allowedOrigin);
}

/** A saved table reopens this device's seat. Its last game link is only a fallback. */
export function savedHouseURL(house: HouseBookmark): string {
  const origin = validateHouseOrigin(house.origin.displayString).displayString;
  const path = validateHousePath(house.housePath);
  const relay = house.relayHouseID ? "join/" + validateInviteCode(house.relayHouseID) : "";
  const fallback = house.lastInviteCode ? "#return=" + validateInviteCode(house.lastInviteCode) : "";
  return `${origin}${path}/${relay}${fallback}`;
}

export async function loadSavedHouses(storage: KeyValueStorageAdapter): Promise<HouseBookmark[]> {
  const { value } = await storage.get({ key: SAVED_HOUSES_STORAGE_KEY });
  if (!value) return [];
  try {
    const parsed = JSON.parse(value);
    if (!Array.isArray(parsed)) return [];
    return (parsed as HouseBookmark[]).sort((a, b) =>
      b.lastVisitedAt.localeCompare(a.lastVisitedAt),
    );
  } catch {
    return [];
  }
}

export async function recordHouseVisit(
  storage: KeyValueStorageAdapter,
  invite: ParsedInviteLink,
  options: { name?: string; visitedAt?: Date } = {},
): Promise<HouseBookmark> {
  const existing = await loadSavedHouses(storage);
  const id = `${invite.origin.displayString}${invite.housePath}`;
  const prior = existing.find((item) => item.id === id);
  const defaultName =
    invite.origin.host === "demo.familycardhouse.com"
      ? "Live Demo House"
      : invite.origin.host === DEFAULT_APP_LINK_HOST
        ? "Family Card House"
        : invite.origin.host;
  const resolvedName = options.name?.trim() || prior?.name || defaultName;

  const target = new URL(invite.destinationURL);
  const updated: HouseBookmark = {
    id,
    name: resolvedName.slice(0, 64),
    origin: invite.origin,
    housePath: invite.housePath,
    lastInviteCode: invite.inviteCode || null,
    relayHouseID: target.searchParams.has("invite") ? target.pathname.split("/").pop() : undefined,
    seatFragment: /^seat=(north|east|south|west)$/.test(invite.seatFragment ?? "")
      ? invite.seatFragment : null,
    lastVisitedAt: (options.visitedAt ?? new Date()).toISOString(),
  };

  const next = [updated, ...existing.filter((item) => item.id !== id)];
  await storage.set({
    key: SAVED_HOUSES_STORAGE_KEY,
    value: JSON.stringify(next),
  });
  return updated;
}

export async function removeSavedHouse(
  storage: KeyValueStorageAdapter,
  bookmarkId: string,
): Promise<HouseBookmark[]> {
  const existing = await loadSavedHouses(storage);
  const next = existing.filter((item) => item.id !== bookmarkId);
  await storage.set({
    key: SAVED_HOUSES_STORAGE_KEY,
    value: JSON.stringify(next),
  });
  return next;
}
