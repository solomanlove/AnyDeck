//! AirPlay Server 屏幕镜像 C-ABI 导出层
//! 供 Dart FFI 及 macOS Flutter 外部纹理直接获取 CVPixelBuffer

use std::collections::HashMap;
use std::ffi::{c_char, CStr};
#[cfg(not(windows))]
use std::ffi::c_void;
use std::ptr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use crate::airplay::audio::set_global_airplay_audio_enabled;
use crate::airplay::{AirPlayServer, AirPlayStatus};

static AIRPLAY_SERVERS: OnceLock<Mutex<HashMap<u64, Arc<AirPlayServer>>>> = OnceLock::new();
// Windows 纹理使用高位区分借用的 AirPlay 会话与自有设备会话。
#[cfg(windows)]
static NEXT_AIRPLAY_ID: AtomicU64 = AtomicU64::new(1 << 48);
#[cfg(not(windows))]
static NEXT_AIRPLAY_ID: AtomicU64 = AtomicU64::new(1000);

fn servers() -> &'static Mutex<HashMap<u64, Arc<AirPlayServer>>> {
    AIRPLAY_SERVERS.get_or_init(|| Mutex::new(HashMap::new()))
}

pub(crate) fn get_server(id: u64) -> Option<Arc<AirPlayServer>> {
    servers().lock().ok()?.get(&id).cloned()
}

pub(crate) fn list_registered_servers() -> Vec<Arc<AirPlayServer>> {
    let Ok(map) = servers().lock() else { return Vec::new(); };
    let mut list: Vec<Arc<AirPlayServer>> = map.values().cloned().collect();
    list.sort_by_key(|s| s.id);
    list
}

/// 启动 AirPlay 屏幕镜像服务
/// - `name`: 设备名 (如 "AnyDeck-Mac")
/// - `rtsp_port`: RTSP 控制端口 (通常 7000，传 0 则默认 7000)
/// - `video_port`: 视频流端口 (通常 7100，传 0 则默认 7100)
/// 返回服务会话 ID (失败返回 0)
///
/// # Safety
/// `name` 必须是指向有效 NUL 结尾 UTF-8 字符串的指针。
#[no_mangle]
pub unsafe extern "C" fn anydeck_airplay_start(
    name: *const c_char,
    rtsp_port: u16,
    video_port: u16,
) -> u64 {
    if name.is_null() {
        return 0;
    }

    let Ok(name_str) = CStr::from_ptr(name).to_str() else {
        return 0;
    };

    let p_rtsp = if rtsp_port == 0 { 7000 } else { rtsp_port };
    let id = NEXT_AIRPLAY_ID.fetch_add(1, Ordering::Relaxed);

    match AirPlayServer::start(id, name_str, p_rtsp, video_port) {
        Ok(server) => {
            if let Ok(mut map) = servers().lock() {
                map.insert(id, server);
                id
            } else {
                0
            }
        }
        Err(e) => {
            eprintln!("anydeck_airplay_start error: {e}");
            0
        }
    }
}

/// 新 ABI 同时提供稳定后备名；旧入口保留，供旧调用方兼容。
/// # Safety
/// 请求名和三个后备名均须指向有效 NUL 结尾 UTF-8 字符串。
#[no_mangle]
pub unsafe extern "C" fn anydeck_airplay_start_with_fallbacks(
    name: *const c_char, fallback: *const c_char, fallback_long: *const c_char,
    fallback_full: *const c_char, rtsp_port: u16, video_port: u16,
) -> u64 {
    if name.is_null() || fallback.is_null() || fallback_long.is_null() || fallback_full.is_null() { return 0; }
    let (Ok(name), Ok(fallback)) = (CStr::from_ptr(name).to_str(), CStr::from_ptr(fallback).to_str()) else { return 0; };
    let (Ok(fallback_long), Ok(fallback_full)) = (CStr::from_ptr(fallback_long).to_str(), CStr::from_ptr(fallback_full).to_str()) else { return 0; };
    if name.is_empty() || fallback.is_empty() { return 0; }
    let id = NEXT_AIRPLAY_ID.fetch_add(1, Ordering::Relaxed);
    let port = if rtsp_port == 0 { 7000 } else { rtsp_port };
    match AirPlayServer::start_with_fallback(id, name, Some([fallback, fallback_long, fallback_full]), port, video_port) {
        Ok(server) => {
            if let Ok(mut map) = servers().lock() { map.insert(id, server); id } else { 0 }
        }
        Err(error) => { eprintln!("anydeck_airplay_start_with_fallbacks error: {error}"); 0 }
    }
}

/// 0 等待确认，1 广播已确认，2 发布失败；不影响活跃媒体连接。
#[no_mangle]
pub extern "C" fn anydeck_airplay_publication_status(id: u64) -> u8 {
    get_server(id).map(|server| server.publication_status()).unwrap_or(2)
}

/// 复制系统确认的实际发布名；等待或失败时返回 0。
/// # Safety
/// out 须指向至少 capacity 字节的可写缓冲区。
#[no_mangle]
pub unsafe extern "C" fn anydeck_airplay_copy_published_name(id: u64, out: *mut u8, capacity: usize) -> usize {
    if out.is_null() || capacity == 0 { return 0; }
    let Some(name) = get_server(id).and_then(|server| server.published_name()) else { return 0; };
    if name.len() > capacity { return 0; }
    ptr::copy_nonoverlapping(name.as_ptr(), out, name.len());
    name.len()
}

/// 停止并销毁指定的 AirPlay 投屏服务
#[no_mangle]
pub extern "C" fn anydeck_airplay_stop(id: u64) {
    // join native 线程前释放全局表锁，避免 Texture/状态轮询被停止操作卡住。
    let server = servers().lock().ok().and_then(|mut map| map.remove(&id));
    if let Some(server) = server {
        #[cfg(windows)]
        server.frame.detach();
        server.stop();
    }
}

/// 仅断开指定会话槽位上的客户端连接并重置为空闲，不销毁底层广播监听
#[no_mangle]
pub extern "C" fn anydeck_airplay_disconnect(id: u64) {
    let all = list_registered_servers();
    if let Some(server) = get_server(id) {
        server.disconnect_client(&all);
    }
}

#[cfg(not(windows))]
/// 获取当前最新的 CVPixelBufferRef 视频帧指针 (引用计数 +1)
/// 调用方通过 CFRelease 释放。
#[no_mangle]
pub extern "C" fn anydeck_airplay_get_frame(id: u64) -> *mut c_void {
    get_server(id).map(|s| s.frame.copy()).unwrap_or(ptr::null_mut())
}

/// 检查当前帧是否具备 IOSurface 硬件加速表面
#[no_mangle]
pub extern "C" fn anydeck_airplay_has_surface(id: u64) -> bool {
    get_server(id).map(|s| s.frame.has_surface()).unwrap_or(false)
}

/// 返回 AirPlay 会话累计产出的可渲染帧数。
pub fn anydeck_airplay_decoded_frames(id: u64) -> u64 {
    get_server(id).map(|s| s.frame.produced()).unwrap_or(0)
}

/// 读取当前投屏分辨率宽度和高度
#[no_mangle]
pub unsafe extern "C" fn anydeck_airplay_get_dimensions(
    id: u64,
    out_width: *mut u32,
    out_height: *mut u32,
) -> bool {
    if out_width.is_null() || out_height.is_null() {
        return false;
    }

    let Some(server) = get_server(id) else {
        return false;
    };

    let (w, h) = server.frame.dimensions();
    *out_width = w;
    *out_height = h;
    w > 0 && h > 0
}

/// 获取 AirPlay 当前状态
/// 0: Idle, 1: Mirroring（已有首帧）, 2: Stopped, 3: MirrorStarting（镜像等待首帧）
#[no_mangle]
pub extern "C" fn anydeck_airplay_get_status(id: u64) -> u8 {
    get_server(id)
        .map(|s| {
            // 异步解码可能在最后一个视频包返回后才产生首帧，轮询也需推进状态。
            if s.frame.has_surface() {
                let _ = s.status.compare_exchange(
                    AirPlayStatus::MirrorStarting as u8, AirPlayStatus::Mirroring as u8,
                    Ordering::AcqRel, Ordering::Acquire);
            }
            s.status.load(Ordering::Acquire)
        })
        .unwrap_or(AirPlayStatus::Stopped as u8)
}

/// 复制最近一次 AirPlay 错误的 UTF-8 字节，无 NUL 结尾，返回写入长度。
///
/// # Safety
/// `out` 须指向至少 `capacity` 字节的可写区域。
#[no_mangle]
pub unsafe extern "C" fn anydeck_airplay_copy_last_error(id: u64, out: *mut u8, capacity: usize) -> usize {
    if out.is_null() || capacity == 0 { return 0; }
    let Some(server) = get_server(id) else { return 0; };
    let Ok(error) = server.last_error.lock() else { return 0; };
    let length = error.len().min(capacity);
    ptr::copy_nonoverlapping(error.as_ptr(), out, length);
    length
}

/// 设置 AirPlay 音频转发开关（`enabled != 0` 开启音频，`0` 静音）
#[no_mangle]
pub extern "C" fn anydeck_airplay_set_audio_enabled(enabled: u8) {
    set_global_airplay_audio_enabled(enabled != 0);
}

/// 复制当前连接的 AirPlay 客户端元数据 (`device_id\tmodel\tname`) UTF-8 字节，返回写入长度。
///
/// # Safety
/// `out` 须指向至少 `capacity` 字节的可写区域。
#[no_mangle]
pub unsafe extern "C" fn anydeck_airplay_copy_client_info(id: u64, out: *mut u8, capacity: usize) -> usize {
    if out.is_null() || capacity == 0 { return 0; }
    let Some(server) = get_server(id) else { return 0; };
    let Ok(info) = server.client_info.lock() else { return 0; };
    if info.0.is_empty() && info.1.is_empty() && info.2.is_empty() {
        return 0;
    }
    let formatted = format!("{}\t{}\t{}", info.0, info.1, info.2);
    let length = formatted.len().min(capacity);
    ptr::copy_nonoverlapping(formatted.as_ptr(), out, length);
    length
}

/// 复制媒体命令 JSON；容量不足返回 0，绝不把截断的 URL 当成有效命令。
/// # Safety
/// out 必须指向 capacity 字节可写区域。
#[no_mangle]
pub unsafe extern "C" fn anydeck_airplay_copy_media_state(id: u64, out: *mut u8, capacity: usize) -> usize {
    if out.is_null() { return 0; }
    let Some(server) = get_server(id) else { return 0; };
    let Ok(media) = server.media.lock() else { return 0; };
    let Ok(json) = serde_json::to_vec(&*media) else { return 0; };
    if json.len() > capacity { return 0; }
    ptr::copy_nonoverlapping(json.as_ptr(), out, json.len());
    json.len()
}

/// 回写原生播放器实际进度，旧代次回调由 MediaState 丢弃。
#[no_mangle]
pub extern "C" fn anydeck_airplay_update_media_state(
    id: u64, generation: u64, duration: f64, position: f64, rate: f64, state: u8,
) {
    if let Some(server) = get_server(id) {
        if let Ok(mut media) = server.media.lock() {
            media.update(generation, duration, position, rate, state);
        };
    }
}
