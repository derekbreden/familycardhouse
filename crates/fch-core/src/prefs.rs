//! Personal guest/player display preferences.
//!
//! Stored on the player's own device (browser localStorage or mobile app),
//! carried across every house they visit without ever mutating house rules.

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Handedness {
    #[default]
    Right,
    Left,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CardSortPref {
    #[default]
    SuitThenRank,
    RankThenSuit,
    TrumpFirst,
    Manual,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IndexSize {
    Standard,
    #[default]
    Large,
    ExtraLarge,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VideoLayoutPref {
    #[default]
    AroundTable,
    TopStrip,
    SideDock,
    FloatingTiles,
    AudioOnly,
    ExternalCall,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PersonalPrefs {
    pub display_name: String,
    pub handedness: Handedness,
    pub card_sort: CardSortPref,
    pub index_size: IndexSize,
    pub high_contrast: bool,
    pub video_layout: VideoLayoutPref,
    pub auto_join_audio: bool,
    pub auto_join_camera: bool,
    pub prefer_low_bandwidth: bool,
    pub opt_in_local_telemetry: bool,
}

impl Default for PersonalPrefs {
    fn default() -> Self {
        Self {
            display_name: String::new(),
            handedness: Handedness::Right,
            card_sort: CardSortPref::TrumpFirst,
            index_size: IndexSize::Large,
            high_contrast: false,
            video_layout: VideoLayoutPref::AroundTable,
            auto_join_audio: true,
            auto_join_camera: true,
            prefer_low_bandwidth: false,
            opt_in_local_telemetry: false,
        }
    }
}
