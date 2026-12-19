# Lite 0.49.60 native multiscreen

Based on Lite59/7859964; independent feat/lite-native-multiscreen. User requested physical removal of ordinary house desktop hosting, house single tap enables native Open multiscreen, and free-position rail. No system-ratio or movie engine added.

Removed NFBDesktopHost, geometry and widget detach diagnostics and related desktop-only tests. No desktop transplant, hidden desktop/window, house replacement close, native home lifecycle hooks or desktop error polling remains. Existing action-slot internal names remain to avoid unnecessary gesture/animation churn.

House: query +[TOJBBarGestureBridge queryBarGestureCommandState:completion:] with ToggleMultiScreenMode; callback void(BOOL supported, BOOL active). If active return success without toggling. If inactive and unlocked invoke +toggleMultiScreenMode once; query again after native queued dispatch. Unknown/unsupported/locked/timeout fails visibly, no blind repeated toggle. Serialize requests and ignore duplicate callbacks. No direct Open preference writes. Long press console and upward current portrait rotation retained.

Evidence supplied Open1.3.7 binary: class-method query v32@0:8@16@?24 at 0x9afb0; callback boolean registers verified; multi command state branch0x79890->0x60da8; toggle v16@0:8 at0x9b3a8 dispatches ToggleMultiScreenMode through0x7a0ec. Runtime ABI guarded. Evidence workspace/open-multi-evidence.txt and multi-disasm.txt. Real device behavior still unverified.

After native enable confirmed, plugin suppresses close-previous-pane behavior so multiwindow panes can persist. It does not disable Open single-window settings by guessing a key. Native Open multi layout owns that behavior.

Free-position rail: removes bottom-left hiding, retains stow/master/keyboard/lock guards. Right outside room<30pt retains usable icon size, clamps inside screen; may overlap app edge. No ratio changes.

Package local.notifybubbles replaces previous Lite/full to avoid double injection; version60. Portable regressions plus UIKit native bridge fixture verify enabling once, already-enabled no-op, unknown and lock rejection; existing exact bottom swipe tests retained. Desktop fixtures removed with feature. Device acceptance: house enable + repeat tap, switch among multiple panes without prior pane closure, rail moved away from corner/right-edge, keyboard/stow and native close/rotate/console. No real-device success claim from tests.
