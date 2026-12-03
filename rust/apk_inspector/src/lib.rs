//! AnyDeck 的 APK 静态分析。详情窗口和 Quick Look 共用 Manifest、资源及签名语义。
pub mod archive;
pub mod manifest;
#[cfg(unix)]
mod preview;
pub mod signatures;

use apk_info::{ARSC, AXML};
use archive::{Archive, Result};
use base64::{Engine, engine::general_purpose::STANDARD};
use serde_json::{Value, json};
use std::{collections::BTreeSet, fs::File, path::Path};

fn resource_value(resources: Option<&ARSC>, reference: &str) -> Option<String> {
    resources?.get_resource_value_by_name(reference.strip_prefix('@')?)
}

/// 自适应图标优先取解析到的位图，XML 图标尝试同名的位图变体。
fn icon_data(zip: &mut Archive, path: &str, limit: u64) -> Option<String> {
    let bitmap = |name: &str| {
        [".png", ".webp", ".jpg", ".jpeg"]
            .iter()
            .any(|ext| name.ends_with(ext))
    };
    if bitmap(path)
        && let Ok(bytes) = archive::read(zip, path, limit)
    {
        return Some(STANDARD.encode(bytes));
    }
    let stem = Path::new(path).file_stem()?;
    let candidates: Vec<_> = zip
        .file_names()
        .filter(|name| *name != path && bitmap(name) && Path::new(name).file_stem() == Some(stem))
        .map(str::to_owned)
        .collect();
    candidates.into_iter().find_map(|name| {
        archive::read(zip, &name, limit)
            .ok()
            .map(|bytes| STANDARD.encode(bytes))
    })
}

/// 完整详情在 Activity 列表中展示位图，预览只使用顶层应用图标。
fn resolve_activity_icon(
    row: &mut Value,
    resources: Option<&ARSC>,
    zip: &mut Archive,
    include: bool,
) {
    let Some(fields) = row.as_object_mut() else {
        return;
    };
    if !include {
        fields.remove("icon");
        return;
    }
    let Some(reference) = fields
        .get("icon")
        .and_then(Value::as_str)
        .filter(|value| value.starts_with('@'))
        .map(str::to_owned)
    else {
        return;
    };
    let data =
        resource_value(resources, &reference).and_then(|path| icon_data(zip, &path, 1024 * 1024));
    fields.insert("rawIcon".into(), json!(reference));
    if let Some(data) = data {
        fields.insert("icon".into(), json!(data));
    } else {
        fields.remove("icon");
    }
}

pub fn inspect_apk(path: &Path) -> Result<Value> {
    read_apk(path, true, &|| Ok(()))
}

/// 按 ZIP 条目读取。预览保留应用图标以及组件清单，省去逐个 Activity 的位图。
fn read_apk(
    path: &Path,
    component_icons: bool,
    checkpoint: &dyn Fn() -> Result<()>,
) -> Result<Value> {
    checkpoint()?;
    if !path
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("apk"))
    {
        return Err("apkInvalidFile".into());
    }
    if path.metadata()?.len() > archive::MAX_FILE {
        return Err("apkInputLimit".into());
    }
    let mut zip = Archive::new(File::open(path)?)?;
    if zip.len() > 100_000 {
        return Err("apkInputLimit".into());
    }
    let mut libs = vec![];
    let mut dex = vec![];
    let mut abis = BTreeSet::new();
    for i in 0..zip.len() {
        if i % 256 == 0 {
            checkpoint()?;
        }
        let entry = zip.by_index_raw(i)?;
        let name = entry.name();
        let protected_entry = name == "AndroidManifest.xml" || name.starts_with("META-INF/");
        if (name == "resources.arsc" && entry.size() > archive::MAX_RESOURCES)
            || (protected_entry && entry.size() > archive::MAX_MANIFEST)
        {
            return Err("apkInputLimit".into());
        }
        if name.starts_with("lib/") && name.ends_with(".so") {
            abis.insert(name.split('/').nth(1).unwrap_or("").to_owned());
            libs.push(json!({"name": name, "size": entry.size()}));
        }
        if !name.contains('/') && name.ends_with(".dex") {
            dex.push(json!({"name": name, "size": entry.size()}));
        }
    }

    let mut warnings = vec![];
    checkpoint()?;
    let resources = if zip.index_for_name("resources.arsc").is_some() {
        match archive::read(&mut zip, "resources.arsc", archive::MAX_RESOURCES)
            .and_then(|bytes| Ok(ARSC::new(&mut &bytes[..])?))
        {
            Ok(resources) => Some(resources),
            Err(error) => {
                warnings.push(format!("apkResourceWarning: {error}"));
                None
            }
        }
    } else {
        None
    };
    checkpoint()?;
    let bytes = archive::read(&mut zip, "AndroidManifest.xml", archive::MAX_MANIFEST)?;
    let axml = match AXML::new(&mut &bytes[..], resources.as_ref()) {
        Ok(xml) => xml,
        Err(error) if resources.is_some() => {
            warnings.push(format!("apkResourceWarning: {error}"));
            AXML::new(&mut &bytes[..], None)?
        }
        Err(error) => return Err(error.into()),
    };
    let mut result = manifest::parse(&axml.get_xml_string())?;
    if let Some(label) = axml.get_attribute_value("application", "label", resources.as_ref()) {
        result["label"] = json!(label);
    }
    if let Some(icon) = axml.get_attribute_value("application", "icon", resources.as_ref()) {
        let path = resource_value(resources.as_ref(), &icon).unwrap_or(icon);
        if let Some(data) = icon_data(&mut zip, &path, 4 * 1024 * 1024) {
            result["icon"] = json!(data);
        }
    }

    for key in ["activities", "services", "receivers", "providers"] {
        if let Some(rows) = result[key].as_array_mut() {
            for row in rows {
                checkpoint()?;
                if let Some(label) = row["label"]
                    .as_str()
                    .filter(|v| v.starts_with('@'))
                    .map(str::to_owned)
                {
                    row["rawLabel"] = json!(label);
                    if let Some(value) = resource_value(resources.as_ref(), &label) {
                        row["label"] = json!(value);
                    }
                }
                if key == "activities" {
                    resolve_activity_icon(row, resources.as_ref(), &mut zip, component_icons);
                }
            }
        }
    }

    checkpoint()?;
    match signatures::apk(path) {
        Ok(rows) => result["signatures"] = json!(rows),
        Err(error) => warnings.push(format!("apkSignatureWarning: {error}")),
    }
    checkpoint()?;
    result["libs"] = json!(libs);
    result["dex"] = json!(dex);
    result["abis"] = json!(abis.into_iter().collect::<Vec<_>>().join(", "));
    result["warnings"] = json!(warnings);
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn adaptive_icon_resolves_bitmap_and_respects_read_limit() {
        let workspace = archive::Workspace::new().unwrap();
        let file = workspace.apk_path();
        let mut writer = zip::ZipWriter::new(File::create(&file).unwrap());
        let name = "res/mipmap-hdpi/launcher.png";
        writer
            .start_file(name, zip::write::SimpleFileOptions::default())
            .unwrap();
        let icon = include_bytes!("../../../assets/brand/android_default_app_icon.png");
        writer.write_all(icon).unwrap();
        writer.finish().unwrap();
        let mut zip = Archive::new(File::open(file).unwrap()).unwrap();
        let xml = "res/mipmap-anydpi-v26/launcher.xml";
        assert_eq!(
            icon_data(&mut zip, xml, 1024 * 1024),
            Some(STANDARD.encode(icon))
        );
        assert_eq!(
            icon_data(&mut zip, name, 1024 * 1024),
            Some(STANDARD.encode(icon))
        );
        assert_eq!(icon_data(&mut zip, xml, 4), None);
    }
}
