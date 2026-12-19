// PortCls 私有属性只允许固定大小的 PCM 写入和清空，不暴露内核地址。
#pragma once
#include "pcm_ring.h"

static PcmRing queue = {};
static KSPIN_LOCK queueLock = 0;
static ULONGLONG lastWrite = 0;

NTSTATUS AnyDeckSetPcm(_In_ PPCPROPERTY_REQUEST request) {
    if (!(request->Verb & KSPROPERTY_TYPE_SET) || !request->Value ||
        request->ValueSize != PcmRing::packet) return STATUS_INVALID_PARAMETER;
    KIRQL level;
    KeAcquireSpinLock(&queueLock, &level);
    if (request->PropertyItem->Id == 1) {
        queue.reset();
        lastWrite = 0;
    } else {
        ULONGLONG now = KeQueryInterruptTime();
        if (now - lastWrite > 2000000) queue.reset();
        queue.push(request->Value, request->ValueSize);
        lastWrite = now;
    }
    KeReleaseSpinLock(&queueLock, level);
    request->ValueSize = 0;
    return STATUS_SUCCESS;
}

// 停止或断流后禁止再次播放上一个会话的数据。
static void ReadAnyDeckPcm(PUCHAR output, ULONG bytes) {
    KIRQL level;
    KeAcquireSpinLock(&queueLock, &level);
    if (queue.size && KeQueryInterruptTime() - lastWrite > 2000000) queue.reset();
    queue.read(output, bytes);
    KeReleaseSpinLock(&queueLock, level);
}
