//! 复用 PCM 重建和退避策略，播放器仅在接收线程使用。
use crate::pcm_playback::PcmOutput;
use std::ffi::c_void;

extern "C" {
    fn linux_pcm_new() -> *mut c_void;
    fn linux_pcm_write(pcm: *mut c_void, data: *const u8, frames: usize) -> i32;
    fn linux_pcm_free(pcm: *mut c_void);
}

pub struct Player {
    pcm: *mut c_void,
    muted: bool,
}

impl Player {
    pub fn new() -> Result<Self, String> {
        let pcm = unsafe { linux_pcm_new() };
        if pcm.is_null() {
            return Err("ALSA playback unavailable".into());
        }
        Ok(Self { pcm, muted: false })
    }
}

impl PcmOutput for Player {
    fn mute(&mut self, muted: bool) -> Result<(), String> {
        self.muted = muted;
        Ok(())
    }

    fn write(&mut self, pcm: &[u8]) -> Result<(), String> {
        if !self.muted && unsafe { linux_pcm_write(self.pcm, pcm.as_ptr(), pcm.len() / 4) } < 0 {
            return Err("ALSA playback failed".into());
        }
        Ok(())
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        unsafe { linux_pcm_free(self.pcm) }
    }
}
