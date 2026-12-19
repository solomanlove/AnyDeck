//! Windows WinUSB 采集子进程。父进程只接收有界媒体帧，停止不依赖 USB 读返回。
use crate::{
    audio_queue::Player, pcm_playback::PcmPlayback, recording::protocol::MAX_PACKET,
    video::Decoder, Session,
};
use std::{
    ffi::{c_char, CStr},
    io::Read,
    os::windows::process::CommandExt,
    process::{Child, Command, Stdio},
    sync::{
        atomic::{AtomicBool, AtomicU8, Ordering},
        mpsc, Arc,
    },
    thread,
    time::{Duration, Instant},
};

#[derive(Default)]
pub(crate) struct Audio {
    volume: AtomicU8,
    active: AtomicBool,
}

/// 仅接受已枚举 iOS 设备的十六进制标识。可执行文件固定在宿主目录。
#[no_mangle]
pub unsafe extern "C" fn anydeck_windows_ios_start(serial: *const c_char, audio: bool) -> u64 {
    if serial.is_null() {
        return 0;
    }
    let Ok(value) = CStr::from_ptr(serial).to_str() else {
        return 0;
    };
    let udid = value.replace('-', "");
    if !matches!(udid.len(), 24 | 40) || !udid.bytes().all(|b| b.is_ascii_hexdigit()) {
        return 0;
    }
    let id = crate::NEXT_ID.fetch_add(1, Ordering::Relaxed);
    let current = Arc::new(Session::default());
    current.frame.usb_audio.volume.store(100, Ordering::Release);
    current.muted.store(!audio, Ordering::Release);
    let Ok(mut registry) = crate::sessions().lock() else {
        return 0;
    };
    registry.insert(id, current.clone());
    drop(registry);
    let worker = thread::Builder::new()
        .name("anydeck-ios-usb".into())
        .spawn(move || {
            let _ = std::panic::catch_unwind(|| run(&udid, &current));
            let stopped = current.stopped.load(Ordering::Acquire);
            current
                .status
                .store(if stopped { 2 } else { 3 }, Ordering::Release);
        });
    if worker.is_err() {
        crate::anydeck_release(id);
        return 0;
    }
    id
}

// 0 查询，1 增加，2 减少。无可播放的设备音频时不误报音量。
#[no_mangle]
pub extern "C" fn anydeck_windows_ios_volume(id: u64, action: u8) -> i32 {
    let Some(session) = crate::session(id) else {
        return -1;
    };
    let audio = &session.frame.usb_audio;
    if session.muted.load(Ordering::Acquire) || !audio.active.load(Ordering::Acquire) {
        return -1;
    }
    let _ = audio
        .volume
        .fetch_update(Ordering::AcqRel, Ordering::Acquire, |v| match action {
            1 => Some((v + 5).min(100)),
            2 => Some(v.saturating_sub(5)),
            _ => None,
        });
    i32::from(audio.volume.load(Ordering::Acquire))
}

struct Helper(Child);
impl Drop for Helper {
    fn drop(&mut self) {
        self.0.stdin.take();
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}
fn packet(input: &mut impl Read) -> Option<(u8, Vec<u8>)> {
    let mut header = [0; 5];
    input.read_exact(&mut header).ok()?;
    let len = u32::from_le_bytes(header[1..].try_into().ok()?) as usize;
    if len == 0
        || len > MAX_PACKET
        || !matches!(header[0], 1 | 2)
        || (header[0] == 2 && (len % 4 != 0 || len > 192000))
    {
        return None;
    }
    let mut payload = vec![0; len];
    input.read_exact(&mut payload).ok()?;
    Some((header[0], payload))
}

fn run(udid: &str, current: &Session) -> std::io::Result<()> {
    let path = std::env::current_exe()?.with_file_name("anydeck-ios-usb.exe");
    let mut child = Helper(
        Command::new(path)
            .arg(udid)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .creation_flags(0x08000000)
            .spawn()?,
    );
    let mut pipe = child.0.stdout.take().unwrap();
    let (send, recv) = mpsc::sync_channel(4);
    let reader = thread::Builder::new()
        .name("anydeck-ios-pipe".into())
        .spawn(move || {
            while let Some(frame) = packet(&mut pipe) {
                if send.send(frame).is_err() {
                    break;
                }
            }
        })?;
    let mut decoder = Decoder::new(current.frame.clone());
    let mut playback = PcmPlayback::new(Player::new);
    let begin = Instant::now();
    let audio = &current.frame.usb_audio;
    while !current.stopped.load(Ordering::Acquire) {
        let (kind, mut data) = match recv.recv_timeout(Duration::from_millis(100)) {
            Ok(packet) => packet,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            Err(_) => break,
        };
        if kind == 1 {
            if decoder
                .decode(&data, begin.elapsed().as_micros() as u64)
                .is_err()
            {
                break;
            }
            if current.frame.produced() > 0 {
                current.status.store(1, Ordering::Release);
            }
        } else {
            let muted = current.muted.load(Ordering::Acquire);
            #[cfg(feature = "airplay-uxplay")]
            if !muted {
                if let Ok(mut capture) = current.frame.capture.lock() {
                    capture.audio(&data);
                }
            }
            scale(&mut data, audio.volume.load(Ordering::Acquire));
            let played = playback.write(&data, muted);
            audio.active.store(played && !muted, Ordering::Release);
        }
    }
    drop(recv);
    drop(child);
    let _ = reader.join();
    Ok(())
}

fn scale(data: &mut [u8], volume: u8) {
    if volume == 100 {
        return;
    }
    for pair in data.chunks_exact_mut(2) {
        let sample = i32::from(i16::from_le_bytes([pair[0], pair[1]])) * i32::from(volume) / 100;
        pair.copy_from_slice(&(sample as i16).to_le_bytes());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn framing_and_volume() {
        let mut bytes = &[2u8, 4, 0, 0, 0, 0, 128, 254, 127][..];
        let (kind, mut pcm) = packet(&mut bytes).unwrap();
        assert_eq!(kind, 2);
        scale(&mut pcm, 50);
        assert_eq!(pcm, [0, 192, 255, 63]);
        for mut invalid in [
            &[1u8, 255, 255, 255, 255][..],
            &[1, 1, 0, 0, 0],
            &[2, 1, 0, 0, 0, 0],
            &[3, 1, 0, 0, 0, 0],
        ] {
            assert!(packet(&mut invalid).is_none());
        }
    }
}
