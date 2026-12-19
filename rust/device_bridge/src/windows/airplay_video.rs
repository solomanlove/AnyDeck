//! UxPlay 可能从不同线程重置解码器。始终在同一工作线程创建、调用和销毁 MFT。
use crate::video::Frame;
use std::{
    sync::{mpsc, Arc},
    thread,
};

type Request = (Vec<u8>, u64, mpsc::SyncSender<Result<(), String>>);

pub struct Decoder {
    frame: Arc<Frame>,
    sender: Option<mpsc::SyncSender<Request>>,
    worker: Option<thread::JoinHandle<()>>,
}

impl Decoder {
    pub fn new(frame: Arc<Frame>) -> Self {
        Self {
            frame,
            sender: None,
            worker: None,
        }
    }

    pub fn decode(&mut self, packet: &[u8], pts: u64) -> Result<(), String> {
        if self.sender.is_none() {
            let frame = self.frame.clone();
            let (sender, receiver) = mpsc::sync_channel::<Request>(0);
            let worker = thread::Builder::new()
                .name("AirPlay MFT".into())
                .spawn(move || {
                    let mut decoder = crate::video::Decoder::new(frame);
                    while let Ok((data, pts, response)) = receiver.recv() {
                        let _ = response.send(decoder.decode(&data, pts));
                    }
                })
                .map_err(|error| error.to_string())?;
            self.worker = Some(worker);
            self.sender = Some(sender);
        }
        let (done, wait) = mpsc::sync_channel(1);
        self.sender
            .as_ref()
            .unwrap()
            .send((packet.to_vec(), pts, done))
            .map_err(|_| "AirPlay decoder stopped")?;
        wait.recv().map_err(|_| "AirPlay decoder unavailable")?
    }
}

impl Drop for Decoder {
    fn drop(&mut self) {
        self.sender.take();
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}
