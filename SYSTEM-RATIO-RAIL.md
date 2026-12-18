# 0.49.58 system ratio + free-position rail trial

User selected 0.49.52/e7584c8 baseline. Does not include cancelled PiP experiments or the unfinished transfer feature. Independent feat/system-ratio-rail.

- Remove bottom-left-only rail visibility. Preserve master/lock/keyboard/privacy/stow guards. Existing rail x is clamped to screen, y follows split. When right outside space is <30pt keep usable default icon size inside screen rather than 1pt icons; overlap with pane edge is possible when no outside space remains.
- Add SystemPortraitRatio switch (default YES). On: native phone portrait virtual scene via Open FloatingAppWindow fixedVirtualSceneFrame, initial visualScale .70. Off: original method return and .86 placement. No forced 9:16 conversion when off; preserves actual Open original ratio/settings. Landscape/mini/unknown orientation use original.
- Exact CGRect-return/no-argument ABI checked before hook. Existing Open 1.3.7 supplied binary has fixedVirtualSceneFrame and scheduler wrapper; static disassembly retained in workspace/ratio-disasm.txt. Live return ABI is not proof device scene rendering/layout will consume it as expected. Failed install preserves .86/original behavior.
- Default desktop movie pane uses .70 phone proportions when system ratio active; old 0.86 9:16 standard pane otherwise. Video fit follows actual valid portrait pane after manual move/resize as well as keyboard changes. Stable desktop anchor remains independent of transient portrait geometry.
- Settings switch is intended to be used before reopening a split; does not close/relaunch an app or forcibly cycle every live scene. User manual resize remains Open-owned. Existing bounded placement window retained (not a permanent size enforcer).

iPhone14 nominal target: 390*.70=273pt, 844*.70=590.8pt, bottom-left y=253.2pt, leaving 4pt video gap. System safe-area/chrome and native minimum scale can affect actual measured frame.

Validate portable regressions, UIKit original/native/mini/landscape ratio fallback and .70/.86 tests, real Theos compilation. Then device: system mode new app uses true reflow not stretch; off restores old ratio; manual resize and move away from bottom-left keeps rail; drag to right edge stays usable, stow never auto-opens; movie video remains above real lower pane; desktop restore/keyboard/rotation/mini unaffected. No real-device claim based on CI.
