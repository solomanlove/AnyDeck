# Changelog

All notable changes to AnyDeck will be documented in this file.

This project follows a lightweight changelog format inspired by
[Keep a Changelog](https://keepachangelog.com/), but does not currently promise
Semantic Versioning while the project is in early development.

## [Unreleased]

### Added

- Added public project documents: `SECURITY.md`, `CONTRIBUTING.md`, and this
  changelog.

### Changed

- Updated public repository references for `solomanlove/AnyDeck`.

### Fixed

- No fixes yet.

## [1.0.7]

- Show the online device count and Wi-Fi name. Customize connection notifications
  separately for Android, HarmonyOS and iOS.
- Refresh Android app icons when opening the list or switching user or app
  category, and stop loading when the device disconnects.
- Fix Android mirroring window crashes and DLNA discovery on Windows, and
  improve the Windows title bar and tray tooltip.

## [1.0.6]

- Expanded the Windows x64 desktop release with Rust screen mirroring, AirPlay,
  DLNA receiving, iOS USB collection, phone camera and microphone sharing,
  virtual camera support, Bluetooth file sending, and Android package analysis.
- Added Windows emulator and DevEco Studio discovery, startup shortcuts,
  update handoff, notifications, and portable/installed workflow coverage.
- Aligned Windows and macOS workspace styling, narrow-window navigation,
  device grouping, receiver naming, update dialog content, and iOS mirroring
  recovery behavior.
- Added automated Windows installation, startup, uninstall, and UI screenshot
  verification to the desktop release workflow.

## [1.0.5]

- First Windows x64 release with a per-user installer and a portable ZIP.
- Added automatic download source selection for ADB and updated the bundled scrcpy server to 5.1.
- Improved device list and wall layouts, iOS Wi-Fi discovery, and HarmonyOS device identification.
- Improved macOS DLNA playback controls, iPhone volume control, and desktop connection notifications.

## [1.0.4]

- Reorder and hide device tabs separately for each platform. The main sidebar remembers its collapsed state.
- Restart ADB, HDC and iOS connection services from Diagnostics and review the latest startup checks.
- Preview APK details with Quick Look in Finder. Save camera photos as JPEGs and open recordings directly from the completion message.
- Receive files from Xiaomi phones and send files to paired phones over Bluetooth.
- Fixed device names, foldable display switching and mirroring shortcuts after clicking the video.

## [1.0.3]

- Added macOS in-app updates for Apple Silicon and Intel. Downloads resume after interruption, verify SHA-256, and wait for confirmation before restarting.
- Added a persistent automatic update switch under Settings → About and corrected the displayed app version.
- File transfer starts disabled and preserves local history. Settings search, device menus, and the network details panel have updated layouts.

## [1.0.2]

### Added

- Device wall and list views with custom groups, live screenshot previews, and batch actions.
- Service diagnostics and improved local emulator discovery and setup guidance.
- Separate Android, HarmonyOS, and iOS MCP endpoints, with a persistent audit history and support for discovering and launching cloned Android apps.

### Changed

- Local screen recordings use the built-in Rust recorder for H.264/AAC MP4 output.
- File sharing combines the Honor and HarmonyOS flows in one view.

### Fixed

- Reduced UI stalls during device discovery and shell commands.
- Fixed iOS simulator window visibility with Xcode 27 and incorrect ports in DLNA device descriptions.

## [1.0.0] - 2026-06-20

### Added

- Initial public-ready Flutter Desktop project structure.
- ADB device discovery, connection, and control workflows.
- Screen mirroring integration with scrcpy-related components.
- Dashboard modules for apps, files, logcat, terminal, layout inspection, and
  emulator management.
- macOS, Windows, and Linux desktop targets.
