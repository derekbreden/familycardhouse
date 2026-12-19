/**
 * Personal display and call preferences kept on the player's own Android device.
 * Mirrors `crates/fch-core/src/prefs.rs` and `mobile/ios/.../PersonalPrefs.swift` so
 * preferences travel across every house visited without mutating house rules.
 */

export type Handedness = "right" | "left";
export type CardSortPref = "suit_then_rank" | "rank_then_suit" | "trump_first" | "manual";
export type IndexSize = "standard" | "large" | "extra_large";
export type VideoLayoutPref =
  | "top_strip"
  | "side_dock"
  | "floating_tiles"
  | "audio_only"
  | "external_call";

export interface PersonalPrefs {
  display_name: string;
  handedness: Handedness;
  card_sort: CardSortPref;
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
  card_sort: "trump_first",
  index_size: "large",
  high_contrast: false,
  video_layout: "top_strip",
  auto_join_audio: true,
  auto_join_camera: true,
  prefer_low_bandwidth: false,
});

const VALID_HANDEDNESS = new Set<Handedness>(["right", "left"]);
const VALID_CARD_SORTS = new Set<CardSortPref>([
  "suit_then_rank",
  "rank_then_suit",
  "trump_first",
  "manual",
]);
const VALID_INDEX_SIZES = new Set<IndexSize>(["standard", "large", "extra_large"]);
const VALID_VIDEO_LAYOUTS = new Set<VideoLayoutPref>([
  "top_strip",
  "side_dock",
  "floating_tiles",
  "audio_only",
  "external_call",
]);

export function sanitizeDisplayName(raw: unknown): string {
  if (typeof raw !== "string") return "";
  return raw
    .replace(/[\r\n\t]+/g, " ")
    .trim()
    .slice(0, 32);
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
  const cardSort = pick("card_sort", "cardSort");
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
    card_sort:
      typeof cardSort === "string" && VALID_CARD_SORTS.has(cardSort as CardSortPref)
        ? (cardSort as CardSortPref)
        : DEFAULT_PERSONAL_PREFS.card_sort,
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
