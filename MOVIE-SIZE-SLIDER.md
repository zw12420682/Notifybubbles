> Historical design only. Current behavior: see KEYBOARD-STABILITY-79.md.

# Full 0.49.73 trial

Based72/b1d8b00. Add MovieSizePercent50..100 default100, relative to absolute maximal aspect-fit region safeTop..lowerTop-4. Live preference reload changes native target, centered coordinates retained, no repeated multiplication of current bounds. UIKit production fixture checks100->50->100 and original-scale exit restore. Manual drag/resize yields the window as before; slider doesn't override a manual-yielded existing window: reopen a fresh pane to use auto fit again.

Retry native hook installation on fit entry for Open late loading, with throttled debug unavailable reasons. Requested/applied scale and geometry logged when request differs, exposing native clamp. Does not claim screenshot margins are fully resolved: native max/min scale and safe-region limits still apply. No cap increase or arbitrary native clamp bypass. Slider100 is same theoretical max as72; may not enlarge beyond72 if native clamp or manual yield owns size. This is a sizing control plus diagnostics, not proof the earlier underfill root cause has been fixed.

Keep71 outer scale<=1, original desktop/lower layout, full movie functions. No Lite/multiscreen replacement. Device acceptance: fresh pane100,50,100 changes immediately without accumulation, width-first centering, lower switching10 times; export logs if100 leaves unexplained margin. Real Open host mapping and delayed load cannot be proven by UIKit substitutes.
