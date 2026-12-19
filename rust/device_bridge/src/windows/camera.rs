//! Windows 私下预览与 DirectShow 共用旋转和等比缩放。只有显式共享才加载 DLL。
use super::Pixels;
use std::{ffi::c_void, ptr::NonNull, sync::atomic::Ordering};

extern "C" {
    fn win_camera_ready() -> bool;
    fn win_camera_open() -> *mut c_void;
    fn win_camera_close(camera: *mut c_void);
    fn win_camera_send(camera: *mut c_void, data: *const u8) -> bool;
}

pub(super) struct Output {
    turns: usize,
    camera: Option<NonNull<c_void>>,
    connected: bool,
    bgr: Vec<u8>,
}

// 所有原生访问均受当前 Frame 的互斥量保护，发送 API 无线程绑定。
unsafe impl Send for Output {}

impl Drop for Output {
    fn drop(&mut self) {
        if let Some(camera) = self.camera.take() {
            unsafe { win_camera_close(camera.as_ptr()) };
        }
    }
}

impl Output {
    pub(super) fn render(&mut self, frame: &Pixels) -> Pixels {
        let output = fit(frame, self.turns, 1280, 720);
        if let Some(camera) = self.camera {
            self.bgr.resize(1280 * 720 * 3, 0);
            for (dest, src) in self
                .bgr
                .chunks_exact_mut(3)
                .zip(output.rgba.chunks_exact(4))
            {
                dest.copy_from_slice(&[src[2], src[1], src[0]]);
            }
            self.connected = unsafe { win_camera_send(camera.as_ptr(), self.bgr.as_ptr()) };
        }
        output
    }
}

// 操作 0 探测，1 私下预览，2 开启共享，3 旋转，4 查询读端，5 关闭。
#[no_mangle]
pub extern "C" fn anydeck_windows_camera(id: u64, action: u8, turns: u8) -> i32 {
    if action == 0 {
        return unsafe { win_camera_ready() } as i32;
    }
    let Some(session) = crate::session(id) else {
        return -1;
    };
    let Ok(mut output) = session.frame.camera.lock() else {
        return -1;
    };
    if action == 5 {
        *output = None;
        return 0;
    }
    if session.stopped.load(Ordering::Acquire) {
        return -1;
    }
    match action {
        1 | 2 => {
            let camera = if action == 2 {
                let Some(camera) = NonNull::new(unsafe { win_camera_open() }) else {
                    return -1;
                };
                Some(camera)
            } else {
                None
            };
            *output = Some(Output {
                turns: usize::from(turns % 4),
                camera,
                connected: false,
                bgr: vec![],
            });
            0
        }
        3 => {
            let Some(current) = output.as_mut() else {
                return -1;
            };
            current.turns = usize::from(turns % 4);
            0
        }
        4 => output.as_ref().map_or(-1, |o| i32::from(o.connected)),
        _ => -1,
    }
}

fn fit(input: &Pixels, turns: usize, width: usize, height: usize) -> Pixels {
    let (w, h) = (input.width, input.height);
    let (sw, sh) = if turns % 2 == 0 { (w, h) } else { (h, w) };
    let dx = width.min(height * sw / sh).max(1);
    let dy = height.min(width * sh / sw).max(1);
    let mut rgba = vec![0; width * height * 4];
    for alpha in rgba.iter_mut().skip(3).step_by(4) {
        *alpha = 255;
    }
    for y in 0..dy {
        let v = y * sh / dy;
        for x in 0..dx {
            let u = x * sw / dx;
            let (sx, sy) = match turns {
                1 => (v, h - 1 - u),
                2 => (w - 1 - u, h - 1 - v),
                3 => (w - 1 - v, u),
                _ => (u, v),
            };
            let src = (sy * w + sx) * 4;
            let dest = ((y + (height - dy) / 2) * width + x + (width - dx) / 2) * 4;
            rgba[dest..dest + 4].copy_from_slice(&input.rgba[src..src + 4]);
        }
    }
    Pixels {
        rgba,
        width,
        height,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rotation_and_letterbox() {
        let frame = Pixels {
            rgba: vec![1, 2, 3, 255, 4, 5, 6, 255],
            width: 2,
            height: 1,
        };
        assert_eq!(fit(&frame, 1, 1, 2).rgba, frame.rgba);
        assert_eq!(fit(&frame, 3, 1, 2).rgba[0], 4);
        let landscape = fit(&frame, 2, 4, 4);
        assert_eq!(&landscape.rgba[0..4], &[0, 0, 0, 255]);
        assert_eq!(landscape.rgba[16], 4);
        assert_eq!(landscape.rgba[28], 1);
    }
}
