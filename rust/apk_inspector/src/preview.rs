//! Quick Look 的窄 C 接口。路径使用文件系统字节，结果由同一 Rust 分配器释放。
use crate::read_apk;
use serde_json::json;
use std::{
    ffi::{CStr, CString, OsStr, c_char, c_void},
    os::unix::ffi::OsStrExt,
    path::Path,
};

/// Swift 在解析期间持有取消状态。所有错误（包括内部 panic）都在 FFI 边界转换为 JSON。
#[unsafe(no_mangle)]
unsafe extern "C" fn anydeck_apk_preview_json(
    path: *const c_char,
    stopped: extern "C" fn(*const c_void) -> bool,
    context: *const c_void,
) -> *mut c_char {
    let result = std::panic::catch_unwind(|| {
        if path.is_null() {
            return Err("apkInvalidFile".into());
        }
        let path = OsStr::from_bytes(unsafe { CStr::from_ptr(path) }.to_bytes());
        read_apk(Path::new(path), false, &|| {
            if stopped(context) {
                Err("apkCancelled".into())
            } else {
                Ok(())
            }
        })
    });
    let output = match result {
        Ok(Ok(value)) => value.to_string(),
        Ok(Err(error)) => json!({"error": error.to_string()}).to_string(),
        Err(_) => json!({"error": "apkParseFailed"}).to_string(),
    };
    let output = if output.len() > 16 * 1024 * 1024 {
        r#"{"error":"apkOutputLimit"}"#.to_owned()
    } else {
        output
    };
    // JSON 序列化会转义字符串内的 NUL。
    CString::new(output).unwrap().into_raw()
}

#[unsafe(no_mangle)]
unsafe extern "C" fn anydeck_apk_preview_free(json: *mut c_char) {
    if !json.is_null() {
        drop(unsafe { CString::from_raw(json) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    extern "C" fn stopped(context: *const c_void) -> bool {
        !context.is_null()
    }

    fn request(path: *const c_char, cancel: bool) -> Value {
        let context = if cancel {
            std::ptr::dangling()
        } else {
            std::ptr::null()
        };
        let output = unsafe { anydeck_apk_preview_json(path, stopped, context) };
        let bytes = unsafe { CStr::from_ptr(output) }.to_bytes();
        let result = serde_json::from_slice(bytes).unwrap();
        unsafe { anydeck_apk_preview_free(output) };
        result
    }

    #[test]
    fn preview_matches_cli_lists_and_keeps_the_application_icon() {
        let path =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../../assets/android/usage_companion.apk");
        let full = crate::inspect_apk(&path).unwrap();
        let path = CString::new(path.as_os_str().as_bytes()).unwrap();
        let preview = request(path.as_ptr(), false);
        for key in [
            "label",
            "packageName",
            "minSdk",
            "targetSdk",
            "versionName",
            "versionCode",
            "abis",
            "icon",
            "permissions",
            "libs",
            "dex",
            "signatures",
            "services",
            "receivers",
            "providers",
            "metadata",
        ] {
            assert_eq!(preview[key], full[key], "{key}");
        }
        let activities = preview["activities"].as_array().unwrap();
        assert_eq!(
            activities.len(),
            full["activities"].as_array().unwrap().len()
        );
        assert!(activities.iter().all(|row| row.get("icon").is_none()));
    }

    #[test]
    fn cancelled_request_and_invalid_path_return_structured_errors() {
        assert_eq!(
            request(c"example.apk".as_ptr(), true)["error"],
            "apkCancelled"
        );
        assert_eq!(request(std::ptr::null(), false)["error"], "apkInvalidFile");
        assert_eq!(
            request(c"example.aab".as_ptr(), false)["error"],
            "apkInvalidFile"
        );
    }
}
