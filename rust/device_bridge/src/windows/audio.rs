//! Windows 音频输出只在接收线程使用；复用现有 PCM 重建和静音策略。
use crate::pcm_playback::PcmOutput;
use std::{ffi::c_void, ptr::NonNull};

extern "C" {
    fn win_audio_open() -> *mut c_void;
    fn win_audio_write(player: *mut c_void, bytes: *const u8, size: usize) -> bool;
    fn win_audio_reset(player: *mut c_void) -> bool;
    fn win_audio_close(player: *mut c_void);
}

pub struct Player {
    handle: NonNull<c_void>,
    muted: bool,
}

impl Player {
    pub fn new() -> Result<Self, String> {
        let handle =
            NonNull::new(unsafe { win_audio_open() }).ok_or("Windows PCM output unavailable")?;
        Ok(Self {
            handle,
            muted: false,
        })
    }
}

impl PcmOutput for Player {
    fn mute(&mut self, muted: bool) -> Result<(), String> {
        if muted && !self.muted && !unsafe { win_audio_reset(self.handle.as_ptr()) } {
            return Err("Cannot flush PCM output".into());
        }
        self.muted = muted;
        Ok(())
    }

    fn write(&mut self, pcm: &[u8]) -> Result<(), String> {
        if self.muted || pcm.is_empty() {
            return Ok(());
        }
        if !unsafe { win_audio_write(self.handle.as_ptr(), pcm.as_ptr(), pcm.len()) } {
            return Err("Cannot queue PCM output".into());
        }
        Ok(())
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        unsafe { win_audio_close(self.handle.as_ptr()) }
    }
}
