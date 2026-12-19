# Read-only placement audit (unreleased)

From69/719cc5d. Logs actual host-relative frame, bounds, scene/container direction, mini transition, active native pan state and view/parent transform at0.15/0.4/0.8 seconds after initial placement. Debug only, weak references and explicit-operation epoch bound. Does not reapply geometry or change placement completion rules.

Reason: current logs prove initial bottom-left write but not later native relayout, parent transforms or user input. Do not infer a safe time to force a second placement from a fixed delay. This branch is diagnostic groundwork, not a claimed fix and not a new installable version until built and versioned.
