// 仅访问明确暴露给 WinUSB 的 Apple 接口，不替换 Apple Mobile Device 驱动。
package main

import (
	"encoding/binary"
	"encoding/hex"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var usb = syscall.NewLazyDLL(filepath.Join(os.Getenv("SystemRoot"), "System32", "winusb.dll"))
var config = syscall.NewLazyDLL(filepath.Join(os.Getenv("SystemRoot"), "System32", "cfgmgr32.dll"))
var readPipe = usb.NewProc("WinUsb_ReadPipe")
var writePipe = usb.NewProc("WinUsb_WritePipe")

// 与独立 INF 的 DeviceInterfaceGUIDs 一致。
var deviceClass = syscall.GUID{Data1: 0x9066c8b3, Data2: 0xeab5, Data3: 0x41bf, Data4: [8]byte{0xad, 0xc1, 0x49, 0x77, 0x63, 0x82, 0x99, 0x83}}

func paths() []string {
	var size uint32
	result, _, _ := config.NewProc("CM_Get_Device_Interface_List_SizeW").Call(uintptr(unsafe.Pointer(&size)), uintptr(unsafe.Pointer(&deviceClass)), 0, 0)
	if result != 0 || size < 2 || size > 65536 {
		return nil
	}
	buf := make([]uint16, size)
	result, _, _ = config.NewProc("CM_Get_Device_Interface_ListW").Call(uintptr(unsafe.Pointer(&deviceClass)), 0, uintptr(unsafe.Pointer(&buf[0])), uintptr(size), 0)
	if result != 0 {
		return nil
	}
	var list []string
	for len(buf) > 0 && buf[0] != 0 {
		i := 0
		for i < len(buf) && buf[i] != 0 {
			i++
		}
		if i == len(buf) {
			break
		}
		list = append(list, syscall.UTF16ToString(buf[:i]))
		buf = buf[i+1:]
	}
	return list
}

type device struct {
	fd              syscall.Handle
	handle, in, out uintptr
	block           [16384]byte
	pending         []byte
}

func (d *device) close() {
	if d.handle != 0 {
		usb.NewProc("WinUsb_Free").Call(d.handle)
	}
	syscall.CloseHandle(d.fd)
}

func (d *device) descriptor(kind, index, language uintptr) []byte {
	buf := make([]byte, 256)
	var count uint32
	ok, _, _ := usb.NewProc("WinUsb_GetDescriptor").Call(d.handle, kind, index, language, uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)), uintptr(unsafe.Pointer(&count)))
	if ok == 0 || count < 2 || count > 256 {
		return nil
	}
	return buf[:count]
}
func (d *device) matches(udid string) bool {
	info := d.descriptor(1, 0, 0)
	if len(info) < 18 || binary.LittleEndian.Uint16(info[8:]) != 0x05ac || info[16] == 0 {
		return false
	}
	langs := d.descriptor(3, 0, 0)
	if len(langs) < 4 {
		return false
	}
	serial := d.descriptor(3, uintptr(info[16]), uintptr(binary.LittleEndian.Uint16(langs[2:])))
	if len(serial) < 4 || len(serial)%2 != 0 {
		return false
	}
	var chars []uint16
	for i := 2; i < len(serial); i += 2 {
		chars = append(chars, binary.LittleEndian.Uint16(serial[i:]))
	}
	return strings.EqualFold(syscall.UTF16ToString(chars), udid)
}

type pipe struct {
	Kind     uint32
	ID       byte
	Max      uint16
	Interval byte
}

func (d *device) bind(udid string, activate bool) bool {
	ok, _, _ := usb.NewProc("WinUsb_Initialize").Call(uintptr(d.fd), uintptr(unsafe.Pointer(&d.handle)))
	if ok == 0 || !d.matches(udid) {
		return false
	}
	var desc [9]byte
	ok, _, _ = usb.NewProc("WinUsb_QueryInterfaceSettings").Call(d.handle, 0, uintptr(unsafe.Pointer(&desc[0])))
	if ok == 0 || desc[5] != 0xff {
		return false
	}
	if desc[6] != 0x2a {
		if activate && desc[6] == 0xfe {
			// 只向 UDID 匹配、显式绑定的控制接口请求 QuickTime 模式。切换后重新枚举。
			var sent uint32
			usb.NewProc("WinUsb_ControlTransfer").Call(d.handle, 0x0000000200005240, 0, 0, uintptr(unsafe.Pointer(&sent)), 0)
		}
		return false
	}
	for i := byte(0); i < desc[4]; i++ {
		var p pipe
		ok, _, _ = usb.NewProc("WinUsb_QueryPipe").Call(d.handle, 0, uintptr(i), uintptr(unsafe.Pointer(&p)))
		if ok == 0 || p.Kind != 2 {
			continue
		}
		if p.ID&0x80 != 0 {
			d.in = uintptr(p.ID)
		} else {
			d.out = uintptr(p.ID)
		}
	}
	if d.in == 0 || d.out == 0 {
		return false
	}
	for _, id := range []uintptr{d.in, d.out} {
		timeout := uint32(5000)
		usb.NewProc("WinUsb_SetPipePolicy").Call(d.handle, id, 3, 4, uintptr(unsafe.Pointer(&timeout)))
		usb.NewProc("WinUsb_ResetPipe").Call(d.handle, id)
	}
	return true
}

func (d *device) Read(p []byte) (int, error) {
	if len(d.pending) == 0 {
		var n uint32
		ok, _, err := readPipe.Call(d.handle, d.in, uintptr(unsafe.Pointer(&d.block[0])), uintptr(len(d.block)), uintptr(unsafe.Pointer(&n)), 0)
		if ok == 0 {
			return 0, err
		}
		if n == 0 {
			return 0, io.ErrUnexpectedEOF
		}
		d.pending = d.block[:n]
	}
	n := copy(p, d.pending)
	d.pending = d.pending[n:]
	return n, nil
}
func (d *device) WriteDataToUsb(data []byte) {
	if len(data) == 0 {
		return
	}
	var n uint32
	ok, _, _ := writePipe.Call(d.handle, d.out, uintptr(unsafe.Pointer(&data[0])), uintptr(len(data)), uintptr(unsafe.Pointer(&n)), 0)
	if ok == 0 || int(n) != len(data) {
		panic("USB write failed")
	}
}
func run(udid string) error {
	udid = strings.ReplaceAll(udid, "-", "")
	if _, err := hex.DecodeString(udid); err != nil || (len(udid) != 24 && len(udid) != 40) {
		return errors.New("invalid UDID")
	}
	for attempt := 0; attempt < 20; attempt++ {
		for _, path := range paths() {
			name, err := syscall.UTF16PtrFromString(path)
			if err != nil {
				continue
			}
			fd, err := syscall.CreateFile(name, syscall.GENERIC_READ|syscall.GENERIC_WRITE, syscall.FILE_SHARE_READ|syscall.FILE_SHARE_WRITE, nil, syscall.OPEN_EXISTING, syscall.FILE_FLAG_OVERLAPPED, 0)
			if err != nil {
				continue
			}
			d := &device{fd: fd}
			if d.bind(udid, attempt == 0) {
				defer d.close()
				return stream(d, os.Stdout)
			}
			d.close()
		}
		time.Sleep(250 * time.Millisecond)
	}
	return errors.New("QuickTime interface unavailable")
}

func main() {
	if len(os.Args) != 2 {
		os.Exit(2)
	}
	// 进程随父进程管道关闭而退出，防止宿主异常时持续采集。
	go func() { var b [1]byte; os.Stdin.Read(b[:]); os.Exit(0) }()
	if run(os.Args[1]) != nil {
		os.Exit(1)
	}
}
