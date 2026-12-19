//! iOS 录屏，视频沿用 H.264，音频转为 AAC。只在收到首个关键帧后写入。
use crate::recording::{
    muxer::Muxer,
    protocol::{Event, Packet},
};
use std::{
    ffi::{c_char, c_void, CStr},
    path::PathBuf,
    time::Instant,
};

#[link(name = "anydeck_airplay_audio", kind = "raw-dylib")]
extern "C" {
    fn anydeck_aac_open() -> *mut c_void;
    fn anydeck_aac_close(ctx: *mut c_void);
    fn anydeck_aac_encode(ctx: *mut c_void, pcm: *const u8, out: *mut u8, capacity: i32) -> i32;
}

struct Encoder(*mut c_void);
// 编码器在当前视频帧的录屏锁内使用，不共享缓冲区。
unsafe impl Send for Encoder {}
impl Drop for Encoder {
    fn drop(&mut self) {
        unsafe { anydeck_aac_close(self.0) }
    }
}

#[derive(Default)]
pub(crate) struct Capture {
    sps: Vec<u8>,
    pps: Vec<u8>,
    writer: Option<Writer>,
}

struct Writer {
    file: PathBuf,
    mux: Muxer,
    encoder: Encoder,
    pcm: Vec<u8>,
    started: Option<Instant>,
    audio_anchor: Option<u64>,
    samples: u64,
    last_video: u64,
    failed: bool,
}

impl Capture {
    pub(super) fn video(&mut self, nals: &[&[u8]], bytes: &[u8], size: (u32, u32)) {
        let mut picture = false;
        let mut key = false;
        for &nal in nals {
            match nal[0] & 31 {
                7 if nal.len() < 65536 => self.sps = nal.to_vec(),
                8 if nal.len() < 65536 => self.pps = nal.to_vec(),
                5 => {
                    key = true;
                    picture = true
                }
                1..=4 => picture = true,
                _ => {}
            }
        }
        let Some(writer) = self.writer.as_mut() else {
            return;
        };
        if writer.failed || !picture || size.0 == 0 || size.1 == 0 {
            return;
        }
        if writer.started.is_none() {
            if !key || self.sps.len() < 4 || self.pps.is_empty() {
                return;
            }
            writer.started = Some(Instant::now());
            let mut config = vec![0, 0, 0, 1];
            config.extend(&self.sps);
            config.extend([0, 0, 0, 1]);
            config.extend(&self.pps);
            writer.failed = writer
                .mux
                .push(Event::Video(Packet {
                    config: true,
                    key: false,
                    pts: 0,
                    data: config,
                }))
                .is_err();
        }
        let pts = writer.elapsed().max(writer.last_video + 12);
        writer.last_video = pts;
        writer.failed |= writer
            .mux
            .push(Event::Size(size.0 as u16, size.1 as u16))
            .and_then(|_| {
                writer.mux.push(Event::Video(Packet {
                    pts,
                    config: false,
                    key,
                    data: bytes.to_vec(),
                }))
            })
            .is_err();
    }

    pub(crate) fn audio(&mut self, pcm: &[u8]) {
        let Some(writer) = self.writer.as_mut() else {
            return;
        };
        if writer.failed || writer.started.is_none() || pcm.is_empty() || pcm.len() % 4 != 0 {
            return;
        }
        if writer.audio_anchor.is_none() {
            writer.audio_anchor = Some(writer.elapsed());
        }
        for chunk in pcm.chunks(4096) {
            writer.pcm.extend_from_slice(chunk);
            if writer.pcm.len() >= 4096 {
                if writer.encode(false).is_err() {
                    writer.failed = true;
                    return;
                }
                writer.pcm.drain(..4096);
            }
        }
    }
}

impl Writer {
    fn new(file: PathBuf) -> Result<Self, String> {
        let encoder = Encoder(unsafe { anydeck_aac_open() });
        if encoder.0.is_null() {
            return Err("AAC encoder unavailable".into());
        }
        let mut mux = Muxer::new(&file)?;
        mux.push(Event::Audio(Packet {
            pts: 0,
            config: true,
            key: false,
            data: vec![0x11, 0x90],
        }))?;
        Ok(Self {
            file,
            mux,
            encoder,
            pcm: Vec::with_capacity(8192),
            started: None,
            audio_anchor: None,
            samples: 0,
            last_video: 0,
            failed: false,
        })
    }
    fn elapsed(&self) -> u64 {
        self.started.map_or(0, |t| t.elapsed().as_micros() as u64)
    }
    fn encode(&mut self, flush: bool) -> Result<bool, String> {
        let mut data = vec![0; 8192];
        let count = unsafe {
            anydeck_aac_encode(
                self.encoder.0,
                if flush {
                    std::ptr::null()
                } else {
                    self.pcm.as_ptr()
                },
                data.as_mut_ptr(),
                8192,
            )
        };
        if count < 0 || count > 8192 {
            return Err("AAC encode failed".into());
        }
        if count == 0 {
            return Ok(false);
        }
        data.truncate(count as usize);
        let pts = self.audio_anchor.unwrap_or_default() + self.samples * 1_000_000 / 48000;
        self.samples += 1024;
        self.mux.push(Event::Audio(Packet {
            pts,
            key: true,
            config: false,
            data,
        }))?;
        Ok(true)
    }
    fn finish(mut self) -> bool {
        self.mux.end_capture();
        if self.audio_anchor.is_some() && !self.failed {
            if !self.pcm.is_empty() {
                self.pcm.resize(4096, 0);
                self.failed = self.encode(false).is_err();
            }
            for _ in 0..8 {
                match self.encode(true) {
                    Ok(true) => {}
                    Ok(false) => break,
                    Err(_) => {
                        self.failed = true;
                        break;
                    }
                }
            }
        }
        self.mux.finish(&self.file, !self.failed).is_ok() && !self.failed
    }
}

/// 接受 UTF-8 路径，传空指针表示停止。调用方在工作 Isolate 等待磁盘同步。
#[no_mangle]
pub unsafe extern "C" fn anydeck_windows_ios_record(id: u64, path: *const c_char) -> bool {
    let Some(frame) = super::find_frame(id) else {
        return false;
    };
    let Ok(mut capture) = frame.capture.lock() else {
        return false;
    };
    if path.is_null() {
        let writer = capture.writer.take();
        drop(capture);
        return writer.is_some_and(Writer::finish);
    }
    let Ok(path) = CStr::from_ptr(path).to_str() else {
        return false;
    };
    if capture.writer.is_some() || !path.to_ascii_lowercase().ends_with(".mp4") {
        return false;
    }
    capture.writer = Writer::new(PathBuf::from(path)).ok();
    capture.writer.is_some()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mux_synthetic_usb_audio_video() {
        let file = std::env::temp_dir().join(format!("anydeck-ios-{}.mp4", std::process::id()));
        let mut capture = Capture {
            writer: Some(Writer::new(file.clone()).unwrap()),
            ..Default::default()
        };
        let video = [
            0, 0, 0, 1, 103, 66, 0, 30, 0, 0, 0, 1, 104, 9, 0, 0, 0, 1, 101, 9,
        ];
        let units = crate::recording::protocol::nals(&video).unwrap();
        capture.video(&units, &video, (64, 64));
        for _ in 0..8 {
            capture.audio(&[0; 3840]);
        }
        assert!(capture.writer.take().unwrap().finish());
        let bytes = std::fs::read(&file).unwrap();
        assert!(bytes.windows(4).any(|s| s == b"avc1"));
        assert!(bytes.windows(4).any(|s| s == b"mp4a"));
        std::fs::remove_file(file).unwrap();
    }
}
