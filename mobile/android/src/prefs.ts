/**
 * Personal display and call preferences kept on the player's own Android device.
 * Matches Settings in the shared Web table and offline practice games.
 */

export type Handedness = "right" | "left";
export type Appearance = "system" | "light" | "dark";
export type IndexSize = "standard" | "large" | "extra_large";
export type VideoLayoutPref =
  | "around_table"
  | "top_strip"
  | "side_dock"
  | "floating_tiles"
  | "audio_only"
  | "external_call";

export interface PersonalPrefs {
  display_name: string;
  handedness: Handedness;
  appearance: Appearance;
  index_size: IndexSize;
  high_contrast: boolean;
  video_layout: VideoLayoutPref;
  auto_join_audio: boolean;
  auto_join_camera: boolean;
  prefer_low_bandwidth: boolean;
}

export interface KeyValueStorageAdapter {
  get(options: { key: string }): Promise<{ value: string | null }>;
  set(options: { key: string; value: string }): Promise<void>;
  remove(options: { key: string }): Promise<void>;
}

export const PERSONAL_PREFS_STORAGE_KEY = "com.familycardhouse.android.personal_prefs.v1";

export const DEFAULT_PERSONAL_PREFS: Readonly<PersonalPrefs> = Object.freeze({
  display_name: "",
  handedness: "right",
  appearance: "system",
  index_size: "large",
  high_contrast: false,
  video_layout: "around_table",
  auto_join_audio: true,
  auto_join_camera: true,
  prefer_low_bandwidth: false,
});

const VALID_HANDEDNESS = new Set<Handedness>(["right", "left"]);
const VALID_APPEARANCES = new Set<Appearance>(["system", "light", "dark"]);
const VALID_INDEX_SIZES = new Set<IndexSize>(["standard", "large", "extra_large"]);
const VALID_VIDEO_LAYOUTS = new Set<VideoLayoutPref>([
  "around_table",
  "top_strip",
  "side_dock",
  "floating_tiles",
  "audio_only",
  "external_call",
]);

export const PLAYER_NAME_INK_WIDTH = 72;
export const PLAYER_NAME_TIER1_SIZE = 16;
export const PLAYER_NAME_TIER2_SIZE = 12;
export const MAX_PLAYER_NAME_LENGTH = 24;

export const PLAYER_NAME_TIERS = Object.freeze([
  Object.freeze({ index: 0, tier: 1, maxEm: 4.5, size: PLAYER_NAME_TIER1_SIZE }),
  Object.freeze({ index: 1, tier: 2, maxEm: 6.0, size: PLAYER_NAME_TIER2_SIZE }),
]);

const CHAR_EM_ADVANCE: Readonly<Record<string, number>> = {
  " ": 0.246, "!": 0.322, "'": 0.311, "\u2019": 0.311, "-": 0.46, ".": 0.311, "&": 0.714, "_": 0.593,
  "0": 0.647, "1": 0.476, "2": 0.61, "3": 0.635, "4": 0.653,
  "5": 0.629, "6": 0.648, "7": 0.573, "8": 0.656, "9": 0.648,
  A: 0.693, B: 0.662, C: 0.713, D: 0.721, E: 0.594, F: 0.569, G: 0.736,
  H: 0.75, I: 0.282, J: 0.561, K: 0.673, L: 0.566, M: 0.876, N: 0.74,
  O: 0.762, P: 0.641, Q: 0.762, R: 0.661, S: 0.643, T: 0.632, U: 0.733,
  V: 0.686, W: 0.976, X: 0.693, Y: 0.671, Z: 0.651,
  a: 0.558, b: 0.62, c: 0.559, d: 0.62, e: 0.571, f: 0.373, g: 0.614,
  h: 0.598, i: 0.254, j: 0.254, k: 0.563, l: 0.261, m: 0.892, n: 0.593,
  o: 0.59, p: 0.615, q: 0.615, r: 0.397, s: 0.533, t: 0.376, u: 0.593,
  v: 0.55, w: 0.803, x: 0.542, y: 0.56, z: 0.538,
};

function charEmAdvance(ch: string): number {
  const known = CHAR_EM_ADVANCE[ch];
  if (known !== undefined) return known;
  const cp = ch.codePointAt(0) ?? 0;
  if ((cp >= 0x0300 && cp <= 0x036f) || cp === 0xfe0f || cp === 0x200d) return 0;
  if (cp >= 0x2e80) return 1.0;
  return ch === ch.toUpperCase() && ch !== ch.toLowerCase() ? 0.68 : 0.58;
}

export function measureDisplayNameEm(raw: string): number {
  let em = 0;
  for (const ch of raw) em += charEmAdvance(ch);
  return em;
}

export function sanitizeDisplayName(raw: unknown): string {
  if (typeof raw !== "string") return "";
  let normalized = "";
  let prevSpace = false;
  for (const ch of raw) {
    const code = ch.codePointAt(0) ?? 0;
    if (code < 32 || code === 127) {
      if ((ch === "\r" || ch === "\n" || ch === "\t") && normalized.length && !prevSpace) {
        normalized += " ";
        prevSpace = true;
      }
      continue;
    }
    if (/\s/.test(ch)) {
      if (!normalized.length || prevSpace) continue;
      normalized += " ";
      prevSpace = true;
    } else {
      normalized += ch;
      prevSpace = false;
    }
  }
  const trimmed = normalized.trim();
  let out = "";
  let em = 0;
  let count = 0;
  for (const ch of trimmed) {
    const w = charEmAdvance(ch);
    if (count + 1 > MAX_PLAYER_NAME_LENGTH || em + w > 6.0 + 0.005) break;
    out += ch;
    em += w;
    count += 1;
  }
  return out.trim();
}

export function playerNameFontSize(raw: unknown): number {
  const clean = sanitizeDisplayName(raw);
  return measureDisplayNameEm(clean) <= 4.5 + 0.005
    ? PLAYER_NAME_TIER1_SIZE
    : PLAYER_NAME_TIER2_SIZE;
}

/**
 * Normalizes partial or untrusted preference input into a complete, schema-safe `PersonalPrefs`.
 * Accepts both canonical snake_case keys (matching Rust/iOS JSON) and camelCase aliases.
 */
export function normalizePersonalPrefs(input?: Partial<Record<string, unknown>> | null): PersonalPrefs {
  if (!input || typeof input !== "object") {
    return { ...DEFAULT_PERSONAL_PREFS };
  }

  const pick = (snake: string, camel?: string): unknown =>
    input[snake] !== undefined ? input[snake] : camel ? input[camel] : undefined;

  const handedness = pick("handedness");
  const appearance = pick("appearance");
  const indexSize = pick("index_size", "indexSize");
  const highContrast = pick("high_contrast", "highContrast");
  const videoLayout = pick("video_layout", "videoLayout");
  const autoJoinAudio = pick("auto_join_audio", "autoJoinAudio");
  const autoJoinCamera = pick("auto_join_camera", "autoJoinCamera");
  const preferLowBandwidth = pick("prefer_low_bandwidth", "preferLowBandwidth");
  const displayName = pick("display_name", "displayName");

  return {
    display_name: sanitizeDisplayName(displayName),
    handedness:
      typeof handedness === "string" && VALID_HANDEDNESS.has(handedness as Handedness)
        ? (handedness as Handedness)
        : DEFAULT_PERSONAL_PREFS.handedness,
    appearance:
      typeof appearance === "string" && VALID_APPEARANCES.has(appearance as Appearance)
        ? (appearance as Appearance)
        : DEFAULT_PERSONAL_PREFS.appearance,
    index_size:
      typeof indexSize === "string" && VALID_INDEX_SIZES.has(indexSize as IndexSize)
        ? (indexSize as IndexSize)
        : DEFAULT_PERSONAL_PREFS.index_size,
    high_contrast:
      typeof highContrast === "boolean" ? highContrast : DEFAULT_PERSONAL_PREFS.high_contrast,
    video_layout:
      typeof videoLayout === "string" && VALID_VIDEO_LAYOUTS.has(videoLayout as VideoLayoutPref)
        ? (videoLayout as VideoLayoutPref)
        : DEFAULT_PERSONAL_PREFS.video_layout,
    auto_join_audio:
      typeof autoJoinAudio === "boolean" ? autoJoinAudio : DEFAULT_PERSONAL_PREFS.auto_join_audio,
    auto_join_camera:
      typeof autoJoinCamera === "boolean"
        ? autoJoinCamera
        : DEFAULT_PERSONAL_PREFS.auto_join_camera,
    prefer_low_bandwidth:
      typeof preferLowBandwidth === "boolean"
        ? preferLowBandwidth
        : DEFAULT_PERSONAL_PREFS.prefer_low_bandwidth,
  };
}

export async function loadPersonalPrefs(storage: KeyValueStorageAdapter): Promise<PersonalPrefs> {
  const { value } = await storage.get({ key: PERSONAL_PREFS_STORAGE_KEY });
  if (!value) {
    return { ...DEFAULT_PERSONAL_PREFS };
  }
  try {
    const parsed = JSON.parse(value) as Record<string, unknown>;
    return normalizePersonalPrefs(parsed);
  } catch {
    return { ...DEFAULT_PERSONAL_PREFS };
  }
}

export async function savePersonalPrefs(
  storage: KeyValueStorageAdapter,
  prefs: Partial<Record<string, unknown>>,
): Promise<PersonalPrefs> {
  const normalized = normalizePersonalPrefs(prefs);
  await storage.set({
    key: PERSONAL_PREFS_STORAGE_KEY,
    value: JSON.stringify(normalized),
  });
  return normalized;
}

export async function resetPersonalPrefs(storage: KeyValueStorageAdapter): Promise<PersonalPrefs> {
  await storage.remove({ key: PERSONAL_PREFS_STORAGE_KEY });
  return { ...DEFAULT_PERSONAL_PREFS };
}
