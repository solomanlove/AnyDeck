// 只传递内存帧，不查找或打开 USB 设备。
package main

import (
	"bytes"
	"github.com/danielpaulus/quicktime_video_hack/screencapture/coremedia"
	"github.com/danielpaulus/quicktime_video_hack/screencapture/packet"
	"io"
	"testing"
)

type fake struct {
	*bytes.Reader
	response []byte
}

func (f *fake) WriteDataToUsb(data []byte) { f.response = data }
func TestPing(t *testing.T) {
	ping := packet.NewPingPacketAsBytes()
	dev := &fake{bytes.NewReader(ping), nil}
	if stream(dev, io.Discard) != io.EOF || !bytes.Equal(dev.response, ping) {
		t.Fatal("ping")
	}
}
func TestMalformed(t *testing.T) {
	for _, data := range [][]byte{{0, 0, 0, 0}, {255, 255, 255, 255}, {9, 0, 0, 0, 1}} {
		if stream(&fake{bytes.NewReader(data), nil}, io.Discard) == nil {
			t.Fatal("bad length")
		}
	}
}
func TestMedia(t *testing.T) {
	var data bytes.Buffer
	s := sink{&data}
	frame := coremedia.CMSampleBuffer{MediaType: coremedia.MediaTypeVideo, SampleData: []byte{0, 0, 0, 2, 101, 9}}
	if s.Consume(frame) != nil || !bytes.Equal(data.Bytes(), []byte{1, 6, 0, 0, 0, 0, 0, 0, 1, 101, 9}) {
		t.Fatal("video")
	}
	frame.SampleData = []byte{0, 0, 0, 2, 42}
	if s.Consume(frame) == nil {
		t.Fatal("truncated")
	}
	data.Reset()
	frame.MediaType = coremedia.MediaTypeSound
	frame.SampleData = []byte{1, 2, 3, 4}
	if s.Consume(frame) != nil || !bytes.Equal(data.Bytes(), []byte{2, 4, 0, 0, 0, 1, 2, 3, 4}) {
		t.Fatal("audio")
	}
}
