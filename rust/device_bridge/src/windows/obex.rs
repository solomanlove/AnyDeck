//! 蓝牙 Object Push 单文件发送。固定上限流式读写，只有最终成功应答才显示发送成功。
use std::io::{self, ErrorKind, Read, Write};

fn exchange(
    stream: &mut (impl Read + Write),
    code: u8,
    body: &[u8],
    expected: u8,
) -> io::Result<Vec<u8>> {
    let length = u16::try_from(body.len() + 3).map_err(|_| ErrorKind::InvalidInput)?;
    stream.write_all(&[code])?;
    stream.write_all(&length.to_be_bytes())?;
    stream.write_all(body)?;
    stream.flush()?;
    let mut header = [0; 3];
    stream.read_exact(&mut header)?;
    let size = u16::from_be_bytes([header[1], header[2]]) as usize;
    if header[0] != expected || !(3..=8192).contains(&size) {
        return Err(ErrorKind::InvalidData.into());
    }
    let mut data = vec![0; size - 3];
    stream.read_exact(&mut data)?;
    Ok(data)
}

pub fn send(
    socket: &mut (impl Read + Write),
    file: &mut impl Read,
    name: &str,
    size: u32,
) -> io::Result<()> {
    if size == 0 || name.is_empty() || name.contains(['/', '\\', '\0']) {
        return Err(ErrorKind::InvalidInput.into());
    }
    let hello = exchange(socket, 0x80, &[0x10, 0, 0x20, 0], 0xa0)?;
    if hello.len() < 4 {
        return Err(ErrorKind::InvalidData.into());
    }
    let limit = usize::from(u16::from_be_bytes([hello[2], hello[3]])).min(8192);
    if limit < 255 {
        return Err(ErrorKind::InvalidData.into());
    }
    let mut id = Vec::new();
    if hello.get(4) == Some(&0xcb) {
        id.extend_from_slice(hello.get(4..9).ok_or(ErrorKind::InvalidData)?);
    }
    let mut meta = id.clone();
    let text: Vec<u8> = name
        .encode_utf16()
        .chain([0])
        .flat_map(u16::to_be_bytes)
        .collect();
    if text.len() + 11 + id.len() > limit {
        return Err(ErrorKind::InvalidInput.into());
    }
    meta.push(1);
    meta.extend(((text.len() + 3) as u16).to_be_bytes());
    meta.extend(text);
    meta.push(0xc3);
    meta.extend(size.to_be_bytes());
    exchange(socket, 2, &meta, 0x90)?;
    let mut left = size as usize;
    let mut packet = Vec::with_capacity(limit);
    while left > 0 {
        let n = left.min(limit - 6 - id.len());
        left -= n;
        packet.clear();
        packet.extend(&id);
        packet.push(if left == 0 { 0x49 } else { 0x48 });
        packet.extend(((n + 3) as u16).to_be_bytes());
        let offset = packet.len();
        packet.resize(offset + n, 0);
        file.read_exact(&mut packet[offset..])?;
        exchange(
            socket,
            if left == 0 { 0x82 } else { 2 },
            &packet,
            if left == 0 { 0xa0 } else { 0x90 },
        )?;
    }
    let _ = exchange(socket, 0x81, &id, 0xa0);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Fake {
        replies: io::Cursor<Vec<u8>>,
        sent: Vec<u8>,
    }
    impl Read for Fake {
        fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
            self.replies.read(&mut out[..1])
        }
    }
    impl Write for Fake {
        fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
            self.sent.extend(buf);
            Ok(buf.len())
        }
        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }
    #[test]
    fn unicode_chunking_and_final_ack() {
        let mut fake = Fake {
            replies: io::Cursor::new(vec![
                0xa0, 0, 12, 16, 0, 1, 0, 0xcb, 0, 0, 0, 1, 0x90, 0, 3, 0x90, 0, 3, 0xa0, 0, 3,
                0xa0, 0, 3,
            ]),
            sent: vec![],
        };
        send(&mut fake, &mut &[7; 300][..], "测试.txt", 300).unwrap();
        let mut data = fake.sent.as_slice();
        for opcode in [0x80, 2, 2, 0x82, 0x81] {
            assert_eq!(data[0], opcode);
            let size = u16::from_be_bytes([data[1], data[2]]) as usize;
            assert!(size <= 256);
            if opcode != 0x80 {
                assert_eq!(data[3], 0xcb)
            }
            data = &data[size..];
        }
        assert!(data.is_empty());
    }
    #[test]
    fn reject_or_truncate_never_succeeds() {
        for response in [
            vec![0xc3, 0, 3],
            vec![0xa0, 0, 7, 16, 0, 1, 0, 0x90, 0, 3],
            vec![0xa0, 255, 255],
        ] {
            let mut fake = Fake {
                replies: io::Cursor::new(response),
                sent: vec![],
            };
            assert!(send(&mut fake, &mut &[5][..], "a", 1).is_err());
        }
    }
}
