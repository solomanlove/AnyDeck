#pragma once
// Win32 版 UxPlay 通过系统 Bonjour DLL 获取函数，只需 TXT 缓冲区 ABI 和常量。
typedef union { char storage[16]; void* alignment; } TXTRecordRef;
enum { kDNSServiceFlagsNoAutoRename = 8, kDNSServiceErr_NameConflict = -65548 };
