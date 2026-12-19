# Lite 0.49.61

Based on Lite60/882b0ba, independent feat/lite-multi-rail-state.

User confirmed: hide OUR entire icon rail while Open native multiscreen is enabled, restore when exited. Ordinary split rail pins to physical right screen edge instead of following window x. No movie/desktop/radio changes.

Native state synchronization reuses manager tick with a 0.5s throttle and single in-flight read-only query, 3s timeout. Never toggles Open. Ignore unsupported state, locked callbacks, timed-out/duplicate responses and responses superseded by an explicit enable request. Confirmed enabled/disabled updates request UI refresh. External Open exit is therefore detected, not dependent on house tap. Unknown query preserves last confirmed state rather than inventing an exit. Visibility may follow native transition by approximately throttle + callback delay.

Multiscreen gate hides whole plugin window including house/restore handle and disables root hit interaction. Invalidates earlier slide-animation completions so they cannot reveal it. Does not change railFullyStowed, edgeExpanded, notification records, favorites or user preferences. On confirmed exit, ordinary lock/master/keyboard/stow visibility rules resume: a previously stowed rail stays stowed. Open's own controls are not the requested target and remain controlled by its adapter/original rules.

Ordinary split x uses NFBPlainRailFrameX for screen alignment; vertical anchor and size rules remain unchanged. Window motion no longer drags column horizontally. Very narrow remaining space retains existing usable-icon guard.

Tests: portable rail geometry asserts screen-edge x, state-source guards, UIKit native bridge external disabled-state synchronization plus previous enable/no-op/lock/unknown and bottom swipe tests. CI is not device validation. Device: enable via house hides rail and handle; exit via Open restores without another tap; external Open entry hides; stow stays stowed after cycle; lock/keyboard rules; move ordinary split horizontally and verify screen-edge column. Unknown/unavailable native state should not trigger toggles.
