//! 安装包详情窗口使用的离线 CLI，stdout 为一个 JSON 对象。
mod bundle;
#[cfg(any(windows, test))]
mod hap;
#[cfg(test)]
mod container_tests;
mod containers;
mod proto;
use anydeck_apk_inspector::{archive, inspect_apk, manifest, signatures};
use serde_json::{Value, json};
use std::path::Path;

/// 扩展名只决定容器解码器，包名及应用信息始终从真实 Manifest 读取。
fn inspect(path: &Path) -> archive::Result<Value> {
    let format = path
        .extension()
        .and_then(|v| v.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    let mut result = match format.as_str() {
        "apk" => inspect_apk(path)?,
        "apks" | "xapk" => containers::inspect(path)?,
        "aab" => bundle::inspect(path)?,
        _ => return Err("apkInvalidFile".into()),
    };
    result["format"] = json!(format.to_ascii_uppercase());
    Ok(result)
}

fn main() {
    let result = std::panic::catch_unwind(|| {
        let path = std::env::args_os().nth(1).ok_or("apkInvalidFile")?;
        #[cfg(windows)]
        if path == "--hap-icon" {
            let hap = std::env::args_os().nth(2).ok_or("hapInvalidFile")?;
            return hap::icon(Path::new(&hap));
        }
        inspect(Path::new(&path))
    });
    match result {
        Ok(Ok(value)) => {
            let output = value.to_string();
            if output.len() > 16 * 1024 * 1024 {
                println!("{}", json!({"error": "apkOutputLimit"}));
                std::process::exit(1);
            }
            println!("{output}");
        }
        error => {
            let message = match error {
                Ok(Err(e)) => e.to_string(),
                _ => "apkParseFailed".to_owned(),
            };
            println!("{}", json!({"error": message}));
            std::process::exit(1);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use apk_info::Apk;
    use std::fs::File;
    #[test]
    fn real_companion_apk() {
        let path =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../../assets/android/usage_companion.apk");
        let info = inspect(&path).unwrap();
        assert_eq!(info["packageName"], "com.adbmanage.companion");
        assert!(!info["permissions"].as_array().unwrap().is_empty());
        assert!(!info["dex"].as_array().unwrap().is_empty());
        let signatures = info["signatures"].as_array().unwrap();
        for scheme in ["v1", "v2", "v3"] {
            let certificate = signatures.iter().find(|s| s["scheme"] == scheme).unwrap();
            assert!(!certificate["SHA-256"].as_str().unwrap().is_empty());
            assert!(!certificate["MD5"].as_str().unwrap().is_empty());
        }
        let services = info["services"].as_array().unwrap();
        let service = services
            .iter()
            .find(|s| s["name"] == "com.adbmanage.companion.NotificationForwardingService")
            .unwrap();
        assert_eq!(service["label"], "通知共享");
        assert_eq!(service["rawLabel"], "@string/notification_title");
    }
    #[test]
    fn broken_resources_keep_manifest_and_multi_abi_dex_inventory() {
        use std::io::Write;
        let original =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../../assets/android/usage_companion.apk");
        let apk = Apk::new(original).unwrap();
        let path =
            std::env::temp_dir().join(format!("anydeck-test-{} 中文.apk", std::process::id()));
        let mut writer = zip::ZipWriter::new(File::create(&path).unwrap());
        let options = zip::write::SimpleFileOptions::default();
        for (name, bytes) in [
            (
                "AndroidManifest.xml",
                apk.read("AndroidManifest.xml").unwrap().0,
            ),
            ("resources.arsc", b"broken resources".to_vec()),
            ("classes.dex", b"dex1".to_vec()),
            ("classes2.dex", b"dex2".to_vec()),
            ("lib/arm64-v8a/libsample.so", b"arm64".to_vec()),
            ("lib/x86_64/libsample.so", b"x86_64".to_vec()),
        ] {
            writer.start_file(name, options).unwrap();
            writer.write_all(&bytes).unwrap();
        }
        writer.finish().unwrap();
        let result = inspect(&path);
        std::fs::remove_file(path).unwrap();
        let info = result.unwrap();
        assert_eq!(info["packageName"], "com.adbmanage.companion");
        assert_eq!(info["dex"].as_array().unwrap().len(), 2);
        assert_eq!(info["libs"].as_array().unwrap().len(), 2);
        assert_eq!(info["abis"], "arm64-v8a, x86_64");
        assert!(!info["warnings"].as_array().unwrap().is_empty());
    }
    #[test]
    fn rejects_invalid_file() {
        assert!(inspect(Path::new("Cargo.toml")).is_err());
    }
}
