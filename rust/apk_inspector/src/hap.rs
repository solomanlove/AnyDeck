//! Windows 鸿蒙图标回退。只读指定资源，永远不把 HAP 内部路径作为本地输出路径。
use anydeck_apk_inspector::archive;
use base64::{Engine, engine::general_purpose::STANDARD};
use serde_json::{Value, json};
use std::path::Path;

pub fn icon(path: &Path) -> archive::Result<Value> {
    if path.metadata()?.len() > 64 * 1024 * 1024 {
        return Err("hapInputLimit".into());
    }
    let mut zip = archive::open(path)?;
    let mut modules = zip
        .file_names()
        .filter(|name| *name == "module.json" || name.ends_with("/module.json"))
        .filter(|name| {
            !name.contains(['\\', ':']) && name.split('/').all(|s| !matches!(s, "." | ".." | ""))
        })
        .map(str::to_owned)
        .collect::<Vec<_>>();
    modules.sort_by_key(String::len);
    for module in modules.into_iter().take(8) {
        let manifest: Value =
            serde_json::from_slice(&archive::read(&mut zip, &module, 1024 * 1024)?)?;
        let root = module.strip_suffix("module.json").unwrap();
        let candidates = manifest
            .pointer("/module/abilities")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .flat_map(|a| [&a["iconResource"], &a["icon"]])
            .chain([&manifest["app"]["icon"]]);
        for value in candidates.take(64) {
            let Some(name) = value.as_str().and_then(|s| s.strip_prefix("$media:")) else {
                continue;
            };
            if name.is_empty()
                || name.len() > 128
                || !name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
            {
                continue;
            }
            for dir in ["base", "phone", "default"] {
                for ext in ["png", "webp"] {
                    let entry = format!("{root}resources/{dir}/media/{name}.{ext}");
                    let Ok(data) = archive::read(&mut zip, &entry, 4 * 1024 * 1024) else {
                        continue;
                    };
                    if data.starts_with(b"\x89PNG\r\n\x1a\n")
                        || (data.starts_with(b"RIFF") && data.get(8..12) == Some(b"WEBP"))
                    {
                        return Ok(json!({"icon":STANDARD.encode(data)}));
                    }
                }
            }
        }
    }
    Err("hapIconMissing".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    #[test]
    fn only_named_resource_in_same_module() {
        let dir = archive::Workspace::new().unwrap();
        let path = dir.apk_path().with_file_name("测试.hap");
        let mut zip = zip::ZipWriter::new(std::fs::File::create(&path).unwrap());
        for (file, bytes) in [
            (
                "entry/module.json",
                br#"{"module":{"abilities":[{"icon":"$media:logo"}]}}"#.as_slice(),
            ),
            ("../entry/resources/base/media/logo.png", b"not an icon"),
            (
                "entry/resources/base/media/logo.png",
                b"\x89PNG\r\n\x1a\nimage",
            ),
        ] {
            zip.start_file(file, zip::write::SimpleFileOptions::default())
                .unwrap();
            zip.write_all(bytes).unwrap();
        }
        drop(zip.finish().unwrap());
        assert_eq!(
            icon(&path).unwrap()["icon"],
            STANDARD.encode(b"\x89PNG\r\n\x1a\nimage")
        );
    }
}
