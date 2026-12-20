> Historical design only. Current behavior: see KEYBOARD-STABILITY-79.md.

# Native centered movie fit groundwork (not implemented)

User changed earlier top-aligned request: fit uniformly in safe-area-top .. lower-top-minus4; center horizontally AND vertically if width caps height. Preserve71 external transform<=1 and nonaccumulation behavior.

Read-only supplied Open1.3.7 arm64 evidence workspace/native-video-sync-full.txt: scaledSceneSizeForVisualScale:minimumScale: calls fixedVirtualSceneFrame and resolvedSceneOrientation. syncContainerFrameToVisualScalePreservingCenter: sets clamped visualScale and frame. refreshScaleLayoutForCurrentVisualScale's block resets transform then calls syncContainerFrameToVisualScalePreservingCenter:, updateHostViewLayoutForCurrentBounds, layoutIfNeeded (plus additional follow-up selectors still to audit). Therefore setVisualScale+syncContainer alone is insufficient evidence of content mapping synchronization.

Independent feat/movie-native-centered-fit branch based71/83e44dd, production unchanged. Next: audit full native refresh dispatch timing and follow-up scene updates; design transaction absolute native target based on stable virtual scene, not transformed bounds; preserve original native scale ownership on exit/rotation; tests for repeated native frame rewrite, lower switch, keyboard, width limit and centering before device trial. No new version, CI or installable package; do not present as complete.
