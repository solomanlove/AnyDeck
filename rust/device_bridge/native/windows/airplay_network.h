#pragma once
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>

// 限定物理 LAN 网卡，排除 USB 链路本地、回环和 VPN 接口。
static uint32_t find_lan_interface_index(void) {
    ULONG size = 0;
    if (GetAdaptersAddresses(AF_INET, 0, NULL, NULL, &size) != ERROR_BUFFER_OVERFLOW)
        return 0;
    IP_ADAPTER_ADDRESSES *list = calloc(1, size);
    if (!list) return 0;
    uint32_t selected = 0;
    ULONG metric = ULONG_MAX;
    if (GetAdaptersAddresses(AF_INET, 0, NULL, list, &size) == NO_ERROR) {
        for (IP_ADAPTER_ADDRESSES *a = list; a; a = a->Next) {
            if (a->OperStatus != IfOperStatusUp || a->Ipv4Metric >= metric ||
                (a->IfType != IF_TYPE_IEEE80211 && a->IfType != IF_TYPE_ETHERNET_CSMACD)) continue;
            MIB_IF_ROW2 row = {0};
            row.InterfaceLuid = a->Luid;
            if (GetIfEntry2(&row) || !row.InterfaceAndOperStatusFlags.HardwareInterface) continue;
            for (IP_ADAPTER_UNICAST_ADDRESS *u = a->FirstUnicastAddress; u; u = u->Next) {
                if (!u->Address.lpSockaddr || u->Address.lpSockaddr->sa_family != AF_INET) continue;
                uint32_t addr = ntohl(((struct sockaddr_in*)u->Address.lpSockaddr)->sin_addr.s_addr);
                if (!addr || (addr >> 16) == 0xa9fe || (addr >> 24) == 127) continue;
                metric = a->Ipv4Metric;
                selected = a->IfIndex;
                break;
            }
        }
    }
    free(list);
    return selected;
}
