// QuickTime 消息和视频长度字节序不同，统一校验后交给解码进程。
package main

import (
	"encoding/binary"
	"errors"
	"github.com/danielpaulus/quicktime_video_hack/screencapture"
	"github.com/danielpaulus/quicktime_video_hack/screencapture/coremedia"
	"io"
)

const limit = 8 << 20

type sink struct{ io.Writer }

func (s sink) Stop() {}
func (s sink) Consume(buf coremedia.CMSampleBuffer) error {
	kind := byte(1)
	payload := buf.SampleData
	if buf.MediaType == coremedia.MediaTypeSound {
		kind = 2
		if len(payload)%4 != 0 {
			return errors.New("invalid PCM")
		}
	} else if buf.MediaType == coremedia.MediaTypeVideo {
		var video []byte
		if buf.HasFormatDescription {
			for _, unit := range [][]byte{buf.FormatDescription.SPS, buf.FormatDescription.PPS} {
				if len(unit) == 0 {
					return errors.New("invalid config")
				}
				video = append(video, 0, 0, 0, 1)
				video = append(video, unit...)
			}
		}
		for len(payload) > 0 {
			if len(payload) < 4 {
				return io.ErrUnexpectedEOF
			}
			n := int(binary.BigEndian.Uint32(payload))
			if n < 1 || n > len(payload)-4 {
				return errors.New("invalid NAL")
			}
			video = append(video, 0, 0, 0, 1)
			video = append(video, payload[4:4+n]...)
			payload = payload[4+n:]
		}
		payload = video
	} else {
		return errors.New("invalid media")
	}
	if len(payload) == 0 {
		return nil
	}
	if len(payload) > limit {
		return errors.New("oversized media")
	}
	header := [5]byte{kind}
	binary.LittleEndian.PutUint32(header[1:], uint32(len(payload)))
	if _, err := s.Write(header[:]); err != nil {
		return err
	}
	_, err := s.Write(payload)
	return err
}

type transport interface {
	io.Reader
	screencapture.UsbWriter
}

// 只允许一个串行处理器读取同一 USB 端点，拒绝短帧和超大分配。
func stream(dev transport, output io.Writer) error {
	stop := make(chan interface{}, 4)
	processor := screencapture.NewMessageProcessor(dev, stop, sink{output}, false)
	var length [4]byte
	for {
		if _, err := io.ReadFull(dev, length[:]); err != nil {
			return err
		}
		size := int(binary.LittleEndian.Uint32(length[:]))
		if size < 8 || size > limit {
			return errors.New("invalid USB length")
		}
		data := make([]byte, size-4)
		if _, err := io.ReadFull(dev, data); err != nil {
			return err
		}
		processor.ReceiveData(data)
		select {
		case <-stop:
			return nil
		default:
		}
	}
}
