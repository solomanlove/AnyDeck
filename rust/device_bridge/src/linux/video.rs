//! Linux H.264 解码。只发布最新 RGBA 帧，Texture 持有独立引用直到下一次绘制。
use std::ffi::c_void;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

extern "C" {
    fn linux_decoder_new() -> *mut c_void;
    fn linux_decoder_free(decoder: *mut c_void);
    fn linux_send(decoder: *mut c_void, data: *const u8, size: i32) -> i32;
    fn linux_receive(decoder: *mut c_void, width: *mut u32, height: *mut u32) -> i32;
    fn linux_convert(decoder: *mut c_void, data: *mut u8) -> i32;
}

struct Pixels {
    size: (u32, u32),
    rgba: Vec<u8>,
}

#[derive(Default)]
pub struct Frame {
    latest: Mutex<Option<Arc<Pixels>>>,
    produced: AtomicU64,
}

impl Frame {
    pub fn dimensions(&self) -> (u32, u32) {
        self.latest
            .lock()
            .ok()
            .and_then(|p| p.as_ref().map(|v| v.size))
            .unwrap_or_default()
    }

    pub fn produced(&self) -> u64 {
        self.produced.load(Ordering::Acquire)
    }

    pub fn has_surface(&self) -> bool {
        self.produced() > 0
    }
}

pub struct Decoder {
    native: *mut c_void,
    frame: Arc<Frame>,
    spare: Vec<u8>,
}

impl Decoder {
    pub fn new(frame: Arc<Frame>) -> Self {
        Self {
            native: unsafe { linux_decoder_new() },
            frame,
            spare: Vec::new(),
        }
    }

    pub fn decode(&mut self, packet: &[u8], _pts: u64) -> Result<(), String> {
        if self.native.is_null() || packet.is_empty() || packet.len() > 32 * 1024 * 1024 {
            return Err("Invalid decoder or packet".into());
        }
        if unsafe { linux_send(self.native, packet.as_ptr(), packet.len() as i32) } < 0 {
            return Err("H.264 input failed".into());
        }
        loop {
            let (mut width, mut height) = (0, 0);
            match unsafe { linux_receive(self.native, &mut width, &mut height) } {
                0 => return Ok(()),
                1 if width > 0
                    && height > 0
                    && u64::from(width) * u64::from(height) <= 16_777_216 => {}
                _ => return Err("H.264 output failed".into()),
            }
            // 为 swscale 的向量化写入预留尾部，转换期间不持有发布锁。
            self.spare.resize((width * height * 4) as usize + 64, 0);
            if unsafe { linux_convert(self.native, self.spare.as_mut_ptr()) } != 0 {
                return Err("RGBA conversion failed".into());
            }
            let pixels = Arc::new(Pixels {
                size: (width, height),
                rgba: std::mem::take(&mut self.spare),
            });
            let previous = self
                .frame
                .latest
                .lock()
                .map_err(|_| "Frame lock")?
                .replace(pixels);
            self.frame.produced.fetch_add(1, Ordering::Release);
            if let Some(old) = previous.and_then(Arc::into_inner) {
                self.spare = old.rgba;
            }
        }
    }
}

impl Drop for Decoder {
    fn drop(&mut self) {
        unsafe { linux_decoder_free(self.native) }
    }
}

/// # Safety
/// 输出参数必须可写。调用方必须为每个非空返回值调用一次 anydeck_release_rgba。
#[no_mangle]
pub unsafe extern "C" fn anydeck_acquire_rgba(
    id: u64,
    data: *mut *const u8,
    width: *mut u32,
    height: *mut u32,
) -> *const c_void {
    let pixels = crate::session(id).and_then(|s| s.frame.latest.lock().ok()?.clone());
    let Some(pixels) = pixels else {
        return std::ptr::null();
    };
    *data = pixels.rgba.as_ptr();
    (*width, *height) = pixels.size;
    Arc::into_raw(pixels).cast()
}

/// # Safety
/// 仅接收 anydeck_acquire_rgba 返回且未释放的引用。
#[no_mangle]
pub unsafe extern "C" fn anydeck_release_rgba(pixels: *const c_void) {
    if !pixels.is_null() {
        drop(Arc::from_raw(pixels.cast::<Pixels>()));
    }
}
