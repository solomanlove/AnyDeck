//! Windows H.264 解码和 Flutter RGBA 租约。每个会话仅保存最新帧。
#[path = "camera.rs"]
mod camera;
#[cfg(feature = "airplay-uxplay")]
#[path = "ios_recording.rs"]
pub(crate) mod ios_recording;
use crate::recording::protocol;
use std::{
    ffi::c_void,
    ptr,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Mutex,
    },
};

type Publish =
    unsafe extern "C" fn(*const c_void, *const u8, usize, usize, usize, usize, usize) -> bool;
type Notify = extern "C" fn(usize, i64);

extern "C" {
    fn win_decoder_open(decoder: *mut *mut c_void) -> i32;
    fn win_decoder_submit(
        decoder: *mut c_void,
        data: *const u8,
        len: u32,
        time: i64,
        publish: Publish,
        frame: *const c_void,
    ) -> i32;
    fn win_decoder_close(decoder: *mut c_void);
}

struct Pixels {
    rgba: Vec<u8>,
    width: usize,
    height: usize,
}

#[derive(Default)]
pub struct Frame {
    pub(crate) usb_audio: crate::ios_usb::Audio,
    #[cfg(feature = "airplay-uxplay")]
    pub(crate) capture: Mutex<ios_recording::Capture>,
    camera: Mutex<Option<camera::Output>>,
    latest: Mutex<Option<Arc<Pixels>>>,
    produced: AtomicU64,
    listeners: Mutex<Vec<(Notify, usize, i64)>>,
}

impl Frame {
    pub fn dimensions(&self) -> (u32, u32) {
        self.copy()
            .map(|p| (p.width as u32, p.height as u32))
            .unwrap_or_default()
    }

    pub fn has_surface(&self) -> bool {
        self.copy().is_some()
    }
    pub fn produced(&self) -> u64 {
        self.produced.load(Ordering::Acquire)
    }

    fn copy(&self) -> Option<Arc<Pixels>> {
        self.latest.lock().ok()?.clone()
    }

    #[cfg(feature = "airplay-uxplay")]
    pub fn clear(&self) {
        if let Ok(mut latest) = self.latest.lock() {
            *latest = None;
        }
    }

    pub fn detach(&self) {
        if let Ok(mut listeners) = self.listeners.lock() {
            listeners.clear();
        }
    }

    fn update(&self, pixels: Pixels) -> bool {
        let pixels = self.camera.lock().ok()
            .and_then(|mut slot| slot.as_mut().map(|output| output.render(&pixels)))
            .unwrap_or(pixels);
        let Ok(mut latest) = self.latest.lock() else {
            return false;
        };
        *latest = Some(Arc::new(pixels));
        drop(latest);
        self.produced.fetch_add(1, Ordering::Release);
        // 同步解绑会等待在途回调，Flutter 引擎销毁后不会再访问 registrar。
        if let Ok(guard) = self.listeners.lock() {
            for &(notify, context, id) in guard.iter() {
                notify(context, id);
            }
        }
        true
    }
}

/// 在系统输出缓冲仍被锁定时完成 NV12 到 RGBA 的转换，处理宏块对齐和可见区裁切。
unsafe extern "C" fn publish(
    frame: *const c_void,
    data: *const u8,
    len: usize,
    width: usize,
    height: usize,
    stride: usize,
    rows: usize,
) -> bool {
    if frame.is_null()
        || data.is_null()
        || width == 0
        || height == 0
        || stride > 16384
        || rows > 8192
        || width > 8192
        || width > stride
        || height > rows
        || stride % 2 != 0
        || rows % 2 != 0
        || width * height > 16777216
        || len < stride * rows * 3 / 2
    {
        return false;
    }
    let bytes = std::slice::from_raw_parts(data, len);
    let (y, uv) = bytes.split_at(stride * rows);
    let mut rgba = vec![0; width * height * 4];
    for (row, out) in rgba.chunks_exact_mut(width * 4).enumerate() {
        let luma = &y[row * stride..][..width];
        let chroma = &uv[(row / 2) * stride..][..stride];
        for (col, (pixel, value)) in out.chunks_exact_mut(4).zip(luma).enumerate() {
            let c = (*value as i32 - 16) * 298 + 128;
            let u = chroma[col & !1] as i32 - 128;
            let v = chroma[col | 1] as i32 - 128;
            let channel = |val: i32| (val >> 8).clamp(0, 255) as u8;
            pixel.copy_from_slice(&[
                channel(c + 409 * v),
                channel(c - 100 * u - 208 * v),
                channel(c + 516 * u),
                255,
            ]);
        }
    }
    (&*frame.cast::<Frame>()).update(Pixels {
        rgba,
        width,
        height,
    })
}

pub struct Decoder {
    frame: Arc<Frame>,
    native: *mut c_void,
    pending: Vec<u8>,
}

impl Decoder {
    pub fn new(frame: Arc<Frame>) -> Self {
        Self {
            frame,
            native: ptr::null_mut(),
            pending: Vec::new(),
        }
    }

    pub fn decode(&mut self, packet: &[u8], pts: u64) -> Result<(), String> {
        if packet.len() > protocol::MAX_PACKET {
            return Err("Oversized H.264 packet".into());
        }
        let nals = protocol::nals(packet)?;
        #[cfg(feature = "airplay-uxplay")]
        if let Ok(mut capture) = self.frame.capture.lock() {
            capture.video(&nals, packet, self.frame.dimensions());
        }
        let picture = nals.iter().any(|nal| matches!(nal[0] & 31, 1..=5));
        // scrcpy 将 SPS/PPS 作为独立配置包发送，MFT 需要将其与下一张图像合并。
        if !picture {
            if self.pending.len() + packet.len() > 256 * 1024 {
                return Err("Oversized H.264 configuration".into());
            }
            self.pending.extend_from_slice(packet);
            return Ok(());
        }
        if self.native.is_null() {
            let hr = unsafe { win_decoder_open(&mut self.native) };
            if hr < 0 {
                return Err(format!("H.264 decoder initialization: {hr:#x}"));
            }
        }
        let bytes = if self.pending.is_empty() {
            packet
        } else {
            self.pending.extend_from_slice(packet);
            self.pending.as_slice()
        };
        let hr = unsafe {
            win_decoder_submit(
                self.native,
                bytes.as_ptr(),
                bytes.len() as u32,
                pts.saturating_mul(10).min(i64::MAX as u64) as i64,
                publish,
                Arc::as_ptr(&self.frame).cast(),
            )
        };
        self.pending.clear();
        if hr < 0 {
            return Err(format!("H.264 decode: {hr:#x}"));
        }
        Ok(())
    }
}

impl Drop for Decoder {
    fn drop(&mut self) {
        unsafe { win_decoder_close(self.native) }
    }
}

fn find_frame(id: u64) -> Option<Arc<Frame>> {
    #[cfg(feature = "airplay-uxplay")]
    if id >= 1 << 48 {
        return crate::c_api_airplay::get_server(id).map(|s| s.frame.clone());
    }
    crate::session(id).map(|s| s.frame.clone())
}

/// 仅在本窗口注册纹理期间监听新帧。空回调用于同步解绑。
#[no_mangle]
pub extern "C" fn anydeck_windows_listen(
    id: u64,
    notify: Option<Notify>,
    context: usize,
    texture: i64,
) -> bool {
    let Some(frame) = find_frame(id) else { return false; };
    let Ok(mut listeners) = frame.listeners.lock() else { return false; };
    listeners.retain(|&(_, owner, key)| owner != context || key != texture);
    if let Some(callback) = notify {
        listeners.push((callback, context, texture));
    }
    true
}

/// 返回像素租约；引擎使用完后必须且只能调用一次 anydeck_windows_drop_frame。
#[no_mangle]
pub unsafe extern "C" fn anydeck_windows_acquire(
    id: u64,
    data: *mut *const u8,
    width: *mut usize,
    height: *mut usize,
) -> *const c_void {
    if data.is_null() || width.is_null() || height.is_null() {
        return ptr::null();
    }
    let Some(pixels) = find_frame(id).and_then(|frame| frame.copy()) else {
        return ptr::null();
    };
    *data = pixels.rgba.as_ptr();
    *width = pixels.width;
    *height = pixels.height;
    Arc::into_raw(pixels).cast()
}

#[no_mangle]
pub unsafe extern "C" fn anydeck_windows_drop_frame(lease: *const c_void) {
    if !lease.is_null() {
        drop(Arc::from_raw(lease.cast::<Pixels>()));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nv12_crop_and_frame_lifetime() {
        let frame = Frame::default();
        let ctx = std::ptr::from_ref(&frame).cast();
        let src = [16, 235, 0, 0, 16, 16, 0, 0, 128, 128, 0, 0];
        assert!(!unsafe { publish(ctx, src.as_ptr(), 10, 2, 1, 4, 2) });
        assert!(unsafe { publish(ctx, src.as_ptr(), 12, 2, 1, 4, 2) });
        let retained = frame.copy().unwrap();
        assert!(unsafe { publish(ctx, src.as_ptr(), 12, 1, 2, 4, 2) });
        assert_eq!(frame.dimensions(), (1, 2));
        assert_eq!(retained.rgba, [0, 0, 0, 255, 255, 255, 255, 255]);
        assert_eq!(frame.produced(), 2);
    }

    #[test]
    fn real_annex_b_frames_are_decoded() {
        let frame = Arc::new(Frame::default());
        let mut decoder = Decoder::new(frame.clone());
        let data = include_bytes!("../recording/testdata/video.h264");
        let mut pts = 0;
        for nal in protocol::nals(data).unwrap() {
            let mut packet = vec![0, 0, 0, 1];
            packet.extend_from_slice(nal);
            decoder.decode(&packet, pts).unwrap();
            if nal[0] & 31 == 5 {
                pts += 100_000;
            }
        }
        assert!(frame.produced() >= 2);
        assert_eq!(frame.dimensions(), (320, 240));
        let image = frame.copy().unwrap();
        assert!(image.rgba.chunks_exact(4).any(|p| p[0].abs_diff(p[1]) > 40));
    }
}
