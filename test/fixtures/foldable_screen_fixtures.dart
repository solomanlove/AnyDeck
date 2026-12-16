/// Samsung SM-F9710 只读快照的必要字段，移除进程与应用信息。
const foldableScreenStates = '''
Supported states: [
  DeviceState{identifier=0, name='CLOSED', app_accessible=true},
  DeviceState{identifier=1, name='TENT', app_accessible=true},
  DeviceState{identifier=2, name='HALF_OPENED', app_accessible=false},
  DeviceState{identifier=3, name='OPENED', app_accessible=true},
  DeviceState{identifier=4, name='CONCURRENT_INNER_DEFAULT', app_accessible=true},
  DeviceState{identifier=5, name='CONCURRENT_OUTER_DEFAULT', app_accessible=true}
]
''';

/// 自动模式下内屏已提交，系统没有任何状态覆盖。
const foldableScreenStateDump = '''
DEVICE STATE MANAGER (dumpsys device_state)
  mCommittedState=Optional[DeviceState{identifier=3, name='OPENED', app_accessible=true}]
  mBaseState=Optional[DeviceState{identifier=3, name='OPENED', app_accessible=true}]
  mOverrideState=Optional.empty
''';

/// 显式保留 logical display 0 随姿态重绑定的实际输出结构。
const foldableScreenDisplayDump = '''
Display Devices: size=3
  DisplayDeviceInfo{"内置屏幕": uniqueId="local:4630947004648141459", 2448 x 1848, type INTERNAL, state ON, committedState ON}
  DisplayDeviceInfo{"内置屏幕": uniqueId="local:4630947123231501204", 1248 x 1972, type INTERNAL, state OFF, committedState OFF}
  DisplayDeviceInfo{"scrcpy": uniqueId="virtual:com.android.shell,2000,scrcpy,167", 1080 x 814, type VIRTUAL, state ON}
  DeviceStateToLayoutMap:
    Registered Layouts:
    state(0): [close: [{dispId: 0(ON), displayGroupName: , addr: StablePhysical{id=4630947123231501204, port=148}, mLeadDisplayId: -1}, {dispId: 1(OFF), displayGroupName: , addr: StablePhysical{id=4630947004648141459, port=147}, mLeadDisplayId: -1}]]
    state(1): [tent: [{dispId: 0(ON), displayGroupName: , addr: StablePhysical{id=4630947123231501204, port=148}}, {dispId: 1(OFF), displayGroupName: , addr: StablePhysical{id=4630947004648141459, port=147}}]]
    state(2): [half_open: [{dispId: 0(ON), displayGroupName: , addr: StablePhysical{id=4630947004648141459, port=147}}, {dispId: 1(OFF), displayGroupName: , addr: StablePhysical{id=4630947123231501204, port=148}}]]
    state(3): [open: [{dispId: 0(ON), displayGroupName: , addr: StablePhysical{id=4630947004648141459, port=147}, mLeadDisplayId: -1}, {dispId: 1(OFF), displayGroupName: , addr: StablePhysical{id=4630947123231501204, port=148}, mLeadDisplayId: -1}]]
    state(4): [dual: [{dispId: 0(ON), displayGroupName: , addr: StablePhysical{id=4630947004648141459, port=147}}, {dispId: 1(ON), displayGroupName: , addr: StablePhysical{id=4630947123231501204, port=148}}]]
    state(5): [rear_dual: [{dispId: 0(ON), displayGroupName: , addr: StablePhysical{id=4630947123231501204, port=148}}, {dispId: 1(ON), displayGroupName: , addr: StablePhysical{id=4630947004648141459, port=147}}]]
Callbacks: size=0
''';

/// ColorOS 16 不在布局中输出 local ID，通过面板地址关联。物理 ID 和 model 已替换。
const oppoFoldableScreenDisplayDump = '''
Display Devices: size=2
  DisplayDeviceInfo{"内置屏幕": uniqueId="local:1001", 2248 x 2480, type INTERNAL, address {port=147, model=0x1234}, state ON, committedState ON}
  DisplayDeviceInfo{"内置屏幕": uniqueId="local:1002", 1140 x 2616, type INTERNAL, address {port=148, model=0x5678}, state OFF, committedState OFF}
  DeviceStateToLayoutMap:
    state(-1): [{dispId: 0(ON), displayGroupName: , addr: {port=147, model=0x1234}, mLeadDisplayAddress: null}]
    state(0): [{dispId: 0(ON), displayGroupName: , addr: {port=148, model=0x5678}, mLeadDisplayAddress: null}, {dispId: 2(OFF), displayGroupName: , addr: {port=147, model=0x1234}, mLeadDisplayAddress: null}]
    state(3): [{dispId: 0(ON), displayGroupName: , addr: {port=147, model=0x1234}, mLeadDisplayAddress: null}, {dispId: 5(OFF), displayGroupName: , addr: {port=148, model=0x5678}, mLeadDisplayAddress: null}]
    state(99): [{dispId: 0(ON), displayGroupName: , addr: {port=147, model=0x1234}, mLeadDisplayAddress: null}, {dispId: 6(ON), displayGroupName: , addr: {port=148, model=0x5678}, mLeadDisplayAddress: null}]
Callbacks: size=0
''';

/// 荣耀 PNM-AN10 的普通姿态与特殊姿态，编号与 Samsung、OPPO 不同。
const honorFoldableScreenStates = '''
Supported states: [
  DeviceState{identifier=1, name='STATE_FLAT', app_accessible=true},
  DeviceState{identifier=2, name='STATE_HALF_OPENED', app_accessible=true},
  DeviceState{identifier=4, name='STATE_CLOSED', app_accessible=true},
  DeviceState{identifier=8, name='STATE_REAR', app_accessible=true},
  DeviceState{identifier=14, name='COORDINATION_DISPLAY_MODE', app_accessible=true},
]
''';

/// 荣耀的默认布局列出双屏，普通姿态只列出启用的主屏。物理 ID 已替换。
const honorFoldableScreenDisplayDump = '''
Display Devices: size=2
  DisplayDeviceInfo{"内置屏幕": uniqueId="local:2001", 2172 x 2352, type INTERNAL, state OFF}
  DisplayDeviceInfo{"内置屏幕": uniqueId="local:2002", 1080 x 2420, type INTERNAL, state OFF}
  DeviceStateToLayoutMap:
    state(-1): [default_layout: [{dispId: 0(ON), addr: StablePhysical{id=2001, port=147}}, {dispId: 1(ON), addr: StablePhysical{id=2002, port=148}}]]
    state(1): [[{dispId: 0(ON), addr: StablePhysical{id=2001, port=147}}]]
    state(2): [[{dispId: 0(ON), addr: StablePhysical{id=2001, port=147}}]]
    state(4): [[{dispId: 0(ON), addr: StablePhysical{id=2002, port=148}}]]
    state(8): [[{dispId: 0(ON), addr: StablePhysical{id=2002, port=148}}]]
    state(14): [[{dispId: 0(ON), addr: StablePhysical{id=2001, port=147}}]]
Callbacks: size=0
''';
