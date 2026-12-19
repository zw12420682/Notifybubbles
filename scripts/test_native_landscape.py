from pathlib import Path
r=Path(__file__).resolve().parents[1]
s=(r/'Sources/NFBOpenMultiScreen.m').read_text();m=(r/'Sources/NFBManager.m').read_text();w=(r/'Sources/NFBWindowControls.m').read_text()
assert 'NFBObserveNativeLandscapeMultiScreen(nativeWindows.landscapeWindows)' in m
f=s.split('void NFBObserveNativeLandscapeMultiScreen',1)[1]
assert 'NFBAutoMultiSeen containsObject' in f
assert 'NFBEnableOpenMultiScreen' in f
assert 'if (!windows.count)' in f
for bad in ('CGAffineTransform','setFrame:','setVisualScale','closeCurrent'):
 assert bad not in f,bad
assert 'completedInitialPlacement' in w and 'window, scale, 0.86' in w
assert 'atBottomLeft' in m and 'dualFold' not in m
assert 'NFBDefaultSplitScale' not in w
assert not (r/'Sources/NFBDesktopHost.m').exists()
print('PASS: landscape triggers one native enable request; no desktop/movie; full66 .86 and rail gates retained')
