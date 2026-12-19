//! 视频尺寸、帧计数与平台纹理状态查询，Linux 从独立的 RGBA 接口取帧。
#[cfg(any(target_os = "macos", all(windows, feature = "airplay-uxplay")))]
use crate::c_api_airplay;
use crate::{recording, session};
#[cfg(target_os = "macos")]
use std::ffi::c_void;
use std::sync::atomic::Ordering;

/// 状态：0 启动中、1 运行、2 已停止、3 失败。查询不阻塞 UI。
#[no_mangle]
pub extern "C" fn anydeck_status(id: u64) -> u8 {
    if let Some(status) = recording::status(id) {
        return status;
    }
    session(id)
        .map(|s| s.status.load(Ordering::Acquire))
        .unwrap_or(2)
}
#[no_mangle]
pub extern "C" fn anydeck_mute(id: u64, muted: u8) {
    if let Some(s) = session(id) {
        s.muted.store(muted != 0, Ordering::Release);
    }
}

#[no_mangle]
pub extern "C" fn anydeck_video_size(id: u64) -> u64 {
    if let Some(s) = session(id) {
        let (width, height) = s.frame.dimensions();
        return ((width as u64) << 32) | height as u64;
    }
    #[cfg(not(any(target_os = "macos", all(windows, feature = "airplay-uxplay"))))]
    return 0;
    #[cfg(any(target_os = "macos", all(windows, feature = "airplay-uxplay")))]
    {
        let mut w = 0u32;
        let mut h = 0u32;
        if unsafe { c_api_airplay::anydeck_airplay_get_dimensions(id, &mut w, &mut h) } {
            ((w as u64) << 32) | h as u64
        } else {
            0
        }
    }
}
/// 返回当前投屏会话累计产出的可渲染帧数；Flutter 每秒做差计算 FPS。
#[no_mangle]
pub extern "C" fn anydeck_decoded_frames(id: u64) -> u64 {
    if let Some(s) = session(id) {
        return s.frame.produced();
    }
    #[cfg(not(any(target_os = "macos", all(windows, feature = "airplay-uxplay"))))]
    return 0;
    #[cfg(any(target_os = "macos", all(windows, feature = "airplay-uxplay")))]
    c_api_airplay::anydeck_airplay_decoded_frames(id)
}
/// 返回 retain 后的 CVPixelBuffer，由 Flutter Texture 协议接管 release。
#[cfg(target_os = "macos")]
#[no_mangle]
pub extern "C" fn anydeck_copy_pixel_buffer(id: u64) -> *mut c_void {
    if let Some(s) = session(id) {
        return s.frame.copy();
    }
    c_api_airplay::anydeck_airplay_get_frame(id)
}
/// 检查当前解码帧是否已绑定 IOSurface（确保 Metal Texture 可用）。
#[no_mangle]
pub extern "C" fn anydeck_has_surface(id: u64) -> bool {
    if let Some(s) = session(id) {
        return s.frame.has_surface();
    }
    #[cfg(not(any(target_os = "macos", all(windows, feature = "airplay-uxplay"))))]
    return false;
    #[cfg(any(target_os = "macos", all(windows, feature = "airplay-uxplay")))]
    c_api_airplay::anydeck_airplay_has_surface(id)
}
