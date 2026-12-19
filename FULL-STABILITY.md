# Full 0.49.66 trial

Independent fix/full-layout-stability from original52/956c25e. Keeps movie layout, ordinary hosted desktop, original .86 default, 9:16 standard lower footprint, icon rules and quarter stow. No Lite features or unfinished ratio58.

Implemented: bounded launch placement now consumes once after native scale/layout/valid-frame positioning. Weak successful-window set prevents keyboard rechecks and switch-back from overwriting a manually adjusted existing window; operationEpoch cancels explicit user-window-operation-stale launch blocks. Unknown orientation, mini, transitioning and closing windows are rejected. Same Open object reused across reopen is intentionally treated as existing.

Video fitting uses actual valid lower portrait geometry outside keyboard updates too. The stable desktop anchor is NOT resized/repositioned to match a transient portrait. The existing 4pt fit gap and uniform video scaling remain.

Focus: diagnostic only if parked desktop remains key after attempted previous-key restoration. Does not pick an arbitrary alternate key window. No proven focus fix claimed. No logging throttling changes yet.

Important: original52 already uses min(widthScale,heightScale) centered aspect fit for real system desktop. Different container/content aspect alone does not establish screenshot fault. This trial does not claim to fix all screenshot artifacts or alter the lower desktop footprint to remove its designed right strip. Need real-device before/after evidence and actual parent/host transform logging if anomaly persists.

Portable full regressions plus original UIKit fixtures and real Theos build. Device acceptance: reopen ordinary app -> no repeated default reset after manual resize/move or keyboard; lower resized taller/shorter -> video fit follows its top without changing desktop anchor; movie desktop/upper close/native touch restore unaffected. Initial placement marked on first success may still be superseded by Open's later native layout; validate before adopting. No global tap/pan hooks added to infer every native user gesture.
