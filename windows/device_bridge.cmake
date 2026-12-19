# Windows x64 原生桥接。Cargo 自行跟踪 Rust、C++ 源和 Cargo.lock 增量变化。
find_program(ANYDECK_CARGO cargo HINTS "$ENV{USERPROFILE}/.cargo/bin" REQUIRED)
set(BRIDGE_SOURCE "${CMAKE_CURRENT_LIST_DIR}/../rust/device_bridge")
set(BRIDGE_TARGET "${CMAKE_BINARY_DIR}/cargo")
set(BRIDGE_LIBRARY "${BRIDGE_TARGET}/release/anydeck_device_bridge.dll")
# CI 在编译 Flutter 前生成 UxPlay 和音频解码库。只构建基础环境时保持 Android 可用。
set(AIRPLAY_OUTPUT "${CMAKE_CURRENT_LIST_DIR}/../build/windows/airplay")
set(BRIDGE_FEATURES --no-default-features)
if(EXISTS "${AIRPLAY_OUTPUT}/anydeck_uxplay.dll" AND
   EXISTS "${AIRPLAY_OUTPUT}/anydeck_airplay_audio.dll")
  list(APPEND BRIDGE_FEATURES --features airplay-uxplay)
  file(GLOB AIRPLAY_LIBS "${AIRPLAY_OUTPUT}/*.dll")
  install(FILES ${AIRPLAY_LIBS} DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)
endif()
add_custom_target(anydeck_windows_bridge
  COMMAND "${ANYDECK_CARGO}" build --locked --release --lib ${BRIDGE_FEATURES}
          --manifest-path "${BRIDGE_SOURCE}/Cargo.toml" --target-dir "${BRIDGE_TARGET}"
  WORKING_DIRECTORY "${BRIDGE_SOURCE}"
  BYPRODUCTS "${BRIDGE_LIBRARY}"
  VERBATIM)
add_dependencies(${BINARY_NAME} anydeck_windows_bridge)
install(FILES "${BRIDGE_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

# 离线安装包分析器与 macOS 复用同一个 Rust CLI，Windows 放在主程序旁。
set(INSPECTOR_SOURCE "${CMAKE_CURRENT_LIST_DIR}/../rust/apk_inspector")
set(INSPECTOR_EXE "${BRIDGE_TARGET}/release/anydeck-apk-inspector.exe")
add_custom_target(anydeck_windows_inspector
  COMMAND "${ANYDECK_CARGO}" build --locked --release --bin anydeck-apk-inspector
          --manifest-path "${INSPECTOR_SOURCE}/Cargo.toml" --target-dir "${BRIDGE_TARGET}"
  WORKING_DIRECTORY "${INSPECTOR_SOURCE}"
  BYPRODUCTS "${INSPECTOR_EXE}"
  VERBATIM)
add_dependencies(${BINARY_NAME} anydeck_windows_inspector)
install(PROGRAMS "${INSPECTOR_EXE}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)
