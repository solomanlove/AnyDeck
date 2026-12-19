//! Windows DAL 只执行明确指定的工具或绝对搜索目录里的 EXE，不回退到工作目录。
use std::{env, path::PathBuf};

pub fn resolve(ios: bool) -> Result<PathBuf, String> {
    let names: &[&str] = if ios {
        &["ios.exe", "go-ios.exe"]
    } else {
        &["hdc.exe"]
    };
    let overrides: &[&str] = if ios {
        &["GO_IOS_PATH", "IOS_PATH"]
    } else {
        &["HDC_PATH"]
    };
    for key in overrides {
        if let Some(path) = env::var_os(key).map(PathBuf::from) {
            if path.is_absolute()
                && path.is_file()
                && path
                    .extension()
                    .is_some_and(|e| e.eq_ignore_ascii_case("exe"))
            {
                return Ok(path);
            }
        }
    }
    let mut dirs = Vec::new();
    if ios {
        for key in ["GOBIN", "GOPATH", "USERPROFILE"] {
            if let Some(root) = env::var_os(key).map(PathBuf::from) {
                dirs.push(match key {
                    "GOBIN" => root,
                    "GOPATH" => root.join("bin"),
                    _ => root.join("go/bin"),
                });
            }
        }
    } else {
        for key in ["OHOS_SDK_HOME", "HUAWEI_SDK_HOME"] {
            if let Some(root) = env::var_os(key).map(PathBuf::from) {
                dirs.push(root.join("toolchains"));
                dirs.push(root.join("openharmony/toolchains"));
            }
        }
        if let Some(local) = env::var_os("LOCALAPPDATA").map(PathBuf::from) {
            dirs.push(local.join("Huawei/Sdk/openharmony/toolchains"));
        }
        if let Some(programs) = env::var_os("ProgramFiles").map(PathBuf::from) {
            dirs.push(programs.join("Huawei/DevEco Studio/sdk/default/openharmony/toolchains"));
        }
    }
    if let Some(path) = env::var_os("PATH") {
        dirs.extend(env::split_paths(&path))
    }
    find(&dirs, names).ok_or_else(|| format!("Missing Windows tool: {}", names[0]))
}

fn find(dirs: &[PathBuf], names: &[&str]) -> Option<PathBuf> {
    dirs.iter()
        .filter(|d| d.is_absolute())
        .flat_map(|dir| names.iter().map(move |name| dir.join(name)))
        .find(|p| p.is_file())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn paths_with_spaces_and_cli_aliases() {
        let dir = env::temp_dir().join(format!("AnyDeck 工具 {}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("go-ios.exe"), []).unwrap();
        assert_eq!(
            find(
                &[PathBuf::from("."), dir.clone()],
                &["ios.exe", "go-ios.exe"]
            ),
            Some(dir.join("go-ios.exe"))
        );
        assert_eq!(find(&[dir.clone()], &["hdc.exe"]), None);
        std::fs::remove_file(dir.join("go-ios.exe")).unwrap();
        std::fs::remove_dir(dir).unwrap();
    }
}
