//! Windows 蓝牙入口。只连接确认框选定的已配对地址，传输过程由独立 Dart Isolate 调用。
use std::{
    ffi::{c_char, c_void, CStr, CString},
    fs::File,
    net::TcpStream,
    os::windows::io::FromRawSocket,
    path::Path,
    time::Duration,
};

type Devices = Vec<serde_json::Value>;
extern "C" {
    fn win_bluetooth_list(
        data: *mut c_void,
        visit: unsafe extern "C" fn(*mut c_void, u64, *const u16, usize),
    ) -> bool;
    fn win_bluetooth_connect(address: u64) -> usize;
}

unsafe extern "C" fn append(data: *mut c_void, id: u64, text: *const u16, count: usize) {
    let name = String::from_utf16_lossy(std::slice::from_raw_parts(text, count));
    let devices = &mut *data.cast::<Devices>();
    devices.push(serde_json::json!({"id":id.to_string(),"name":name}));
}

#[no_mangle]
pub extern "C" fn anydeck_windows_bluetooth_list() -> *mut c_char {
    let mut devices = Devices::new();
    if !unsafe { win_bluetooth_list((&mut devices as *mut Devices).cast(), append) } {
        return std::ptr::null_mut();
    }
    serde_json::to_vec(&devices)
        .ok()
        .and_then(|json| CString::new(json).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}

/// path 必须是调用期间有效的 UTF-8 文件绝对路径。
#[no_mangle]
pub unsafe extern "C" fn anydeck_windows_bluetooth_send(
    address: u64,
    path: *const c_char,
    size: u64,
) -> bool {
    if path.is_null() || address == 0 || address >> 48 != 0 || size == 0 || size > u32::MAX as u64 {
        return false;
    }
    let Ok(text) = CStr::from_ptr(path).to_str() else {
        return false;
    };
    let path = Path::new(text);
    if !path.is_absolute() || path.is_symlink() {
        return false;
    }
    let Some(name) = path.file_name().and_then(|v| v.to_str()) else {
        return false;
    };
    let Ok(mut file) = File::open(path) else {
        return false;
    };
    if !file
        .metadata()
        .is_ok_and(|m| m.is_file() && m.len() == size)
    {
        return false;
    }
    let handle = win_bluetooth_connect(address);
    if handle == usize::MAX {
        return false;
    }
    let mut socket = TcpStream::from_raw_socket(handle as _);
    let timeout = Some(Duration::from_secs(45));
    if socket.set_read_timeout(timeout).is_err() || socket.set_write_timeout(timeout).is_err() {
        return false;
    }
    crate::obex::send(&mut socket, &mut file, name, size as u32).is_ok()
}
