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

export const MAX_PLAYER_NAME_LENGTH = 16;

export const PLAYER_NAME_TIERS = Object.freeze([
  Object.freeze({ index: 0, max: 5, size: 16 }),
  Object.freeze({ index: 1, max: 8, size: 14 }),
  Object.freeze({ index: 2, max: 12, size: 12 }),
  Object.freeze({ index: 3, max: 16, size: 10 }),
]);

export function sanitizeDisplayName(raw: unknown): string {
  if (typeof raw !== "string") return "";
  const cleaned = raw
    .replace(/[\r\n\t]+/g, " ")
    .replace(/[\x00-\x1f\x7f]/g, "")
    .trim();
  return Array.from(cleaned).slice(0, MAX_PLAYER_NAME_LENGTH).join("").trim();
}

export function playerNameFontSize(raw: unknown): number {
  const len = Array.from(sanitizeDisplayName(raw)).length;
  for (const tier of PLAYER_NAME_TIERS) {
    if (len <= tier.max) return tier.size;
  }
  return PLAYER_NAME_TIERS[PLAYER_NAME_TIERS.length - 1].size;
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
