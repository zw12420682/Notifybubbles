# NotifyBubbles Lite 0.49.59

User-selected baseline: original 0.49.52 / 956c25e (same source tree as local e7584c8). Independent feat/lite-open-native branch; full version and unfinished 0.49.58 ratio branch unchanged.

Removed from production source, not just disabled:
- Automatic movie layout, upper video fitting, black backdrop/cutout, mini z-order changes.
- Movie desktop auto fallback, parking/resume/recovery and close-return snapshot transition.
- Movie keyboard refits, cleanup fallback jobs, upper-window rotation and extra close button.
- Movie state machine/phases, movie-only geometry/observation policy and NFBWindowLease host level/touch ownership.
- Obsolete movie-only guides and tests. Common tests kept; coordinator UIKit fixture rebuilt for ordinary paths. Lite absence checks prevent reintroducing movie implementations.

Preserved:
- Notifications, favorites, switcher rows, ordinary rail sizing/position visibility from 52.
- Quarter-visible stow handle, left swipe restore, arrow long-press clearing.
- Exact current portrait bottom-home-swipe close and ABI checks; landscape-only/mini-only remain Open native.
- User-invoked house desktop transplant/restore, launch-confirmed close, widget diagnostics, privacy/lock/master gates, native rotate current portrait and Open console.
- Standard 0.86 launch placement, existing ratios/settings. No system-ratio switch or free-position rail from 58.

Open itself owns landscape and multiwindow layout. This edition does NOT automatically write Open's multiwindow setting. Enable/configure it in Open if desired.

Package ID remains local.notifybubbles so installing Lite replaces full version and avoids double injection. Preference domain stays compatible. Version 0.49.59 and display name identify Lite; not a new official release.

Validation: portable C/source checks; UIKit hook/ordinary coordinator/desktop transaction fixtures; Theos rootless+roothide build and package verification. Build jobs use macos-15 ARM with explicit architecture assertion to avoid the Intel Homebrew source-build/OpenSSL failure; simulator job remains Intel independently. No device acceptance implied.

Device checklist: open landscape with Open multiwindow enabled, verify no auto resizing/reposition/black backdrop/desktop fallback/extra close key; ordinary portrait rail/house/rotation; repeated manual desktop open/launch/close; original stow and clear; exact bottom swipe preserves underlying fullscreen app; lock/disable restores desktop. This edition intentionally no longer provides movie-only upper controls or a persistent lower movie desktop.
