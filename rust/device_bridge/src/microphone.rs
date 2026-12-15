//! 手机麦克风共享仅由设备线程写入 Core Audio，不创建本地播放器。
use crate::{stream, Session};
use std::net::TcpStream;
use std::sync::atomic::Ordering;

extern "C" {
    fn anydeck_mic_lookup() -> u32;
    fn anydeck_mic_send(id: u32, pcm: *const u8, count: u32) -> i32;
}

#[no_mangle]
pub extern "C" fn anydeck_microphone_device() -> u32 {
    unsafe { anydeck_mic_lookup() }
}

struct Input(u32);

impl Drop for Input {
    fn drop(&mut self) {
        unsafe { anydeck_mic_send(self.0, std::ptr::null(), 0) };
    }
}

pub fn share(socket: &mut TcpStream, s: &Session, pcm: &mut [u8; 3840]) -> Result<(), String> {
    let id = anydeck_microphone_device();
    if id == 0 {
        return Err("Microphone driver unavailable".into());
    }
    let input = Input(id);
    while !s.stopped.load(Ordering::Acquire) {
        if unsafe { anydeck_mic_send(input.0, pcm.as_ptr(), pcm.len() as u32) } != 0 {
            return Err("Microphone input failed".into());
        }
        s.status.store(1, Ordering::Release);
        stream::read(socket, pcm, &s.stopped).map_err(|e| e.to_string())?;
    }
    Ok(())
}
