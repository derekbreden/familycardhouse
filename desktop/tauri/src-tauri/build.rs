use std::env;
use std::fs;
use std::path::PathBuf;

fn main() {
    let target = env::var("TARGET").unwrap_or_default();
    let profile = env::var("PROFILE").unwrap_or_default();
    if !target.is_empty() {
        let ext = if target.contains("windows") { ".exe" } else { "" };
        let sidecar = PathBuf::from("binaries").join(format!("family-card-house-{target}{ext}"));
        if profile == "release" {
            if let Ok(meta) = fs::metadata(&sidecar) {
                if meta.len() == 0 {
                    panic!(
                        "Refusing to bundle 0-byte debug placeholder at {}; stage the compiled release `family-card-house` binary first.",
                        sidecar.display()
                    );
                }
            }
        } else if !sidecar.exists() {
            if let Some(parent) = sidecar.parent() {
                let _ = fs::create_dir_all(parent);
            }
            let _ = fs::File::create(&sidecar);
        }
    }

    tauri_build::build();
}
