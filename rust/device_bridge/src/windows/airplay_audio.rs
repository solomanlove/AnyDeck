//! Windows AirPlay 音频按会话解码，复用已有的 48 kHz WinMM 输出。
use crate::{audio_queue::Player, pcm_playback::PcmOutput};
use std::{
    ffi::c_void,
    sync::atomic::{AtomicBool, Ordering},
};

#[link(name = "anydeck_airplay_audio", kind = "raw-dylib")]
extern "C" {
    fn anydeck_audio_create(kind: u8, samples: u16) -> *mut c_void;
    fn anydeck_audio_free(decoder: *mut c_void);
    fn anydeck_audio_decode(
        decoder: *mut c_void,
        data: *const u8,
        length: i32,
        output: *mut u8,
        capacity: i32,
    ) -> i32;
}

static ENABLED: AtomicBool = AtomicBool::new(true);

pub fn set_global_airplay_audio_enabled(value: bool) {
    ENABLED.store(value, Ordering::Release);
}

pub struct AirPlayAudioDecoder {
    decoder: *mut c_void,
    player: Option<Player>,
    samples: u16,
    kind: u8,
    failures: u8,
    pcm: Vec<u8>,
}

// 每个解码器仅在同一会话的 Mutex 内调用，无异步指针借用。
unsafe impl Send for AirPlayAudioDecoder {}

impl AirPlayAudioDecoder {
    pub fn new(kind: u8, samples: u16) -> Result<Self, String> {
        let decoder = unsafe { anydeck_audio_create(kind, samples) };
        if decoder.is_null() {
            return Err("AirPlay audio codec unavailable".into());
        }
        Ok(Self {
            decoder,
            player: None,
            samples,
            kind,
            failures: 0,
            pcm: vec![0; 32768],
        })
    }

    pub fn is_stalled(&self) -> bool {
        self.failures >= 8
    }

    pub fn should_reinit(&self, kind: u8, samples: u16) -> bool {
        self.is_stalled() || self.kind != kind || (samples != 0 && samples != self.samples)
    }

    pub fn enqueue(&mut self, packet: &[u8], frame: &crate::video::Frame) {
        let bytes = unsafe {
            anydeck_audio_decode(
                self.decoder,
                packet.as_ptr(),
                packet.len() as i32,
                self.pcm.as_mut_ptr(),
                self.pcm.len() as i32,
            )
        };
        if bytes < 0 || bytes as usize > self.pcm.len() {
            self.failures = self.failures.saturating_add(1);
            return;
        }
        self.failures = 0;
        if let Ok(mut capture) = frame.capture.lock() {
            capture.audio(&self.pcm[..bytes as usize]);
        }
        if !ENABLED.load(Ordering::Acquire) {
            self.player.take();
            return;
        }
        if bytes == 0 {
            return;
        }
        if self.player.is_none() {
            self.player = Player::new().ok();
        }
        if let Some(out) = self.player.as_mut() {
            if out.write(&self.pcm[..bytes as usize]).is_err() {
                self.player.take();
            }
        }
    }
}

impl Drop for AirPlayAudioDecoder {
    fn drop(&mut self) {
        unsafe { anydeck_audio_free(self.decoder) }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn windows_codec_negotiation_without_output_device() {
        for (kind, samples) in [(8, 480), (4, 1024), (2, 352)] {
            let decoder = AirPlayAudioDecoder::new(kind, samples).unwrap();
            assert!(!decoder.should_reinit(kind, samples));
            assert!(decoder.should_reinit(kind, samples + 1));
        }
        assert!(AirPlayAudioDecoder::new(0, 0).is_err());
    }
}
