from pathlib import Path
r=Path(__file__).resolve().parents[1]
for path in (r/'Sources').glob('*'):
 if path.suffix not in ('.h','.m'):continue
 text=path.read_text()
 for token in ('movieActive','NFBMovie','applyMovieEnabled','movieParked','movieBackdrops','NFBSplitPlanMovie','scheduleDesktopAfterCleanup'):
  assert token not in text,(path.name,token)
assert not (r/'Sources/NFBWindowLease.m').exists()
assert not (r/'Sources/NFBDesktopHost.m').exists()
assert not (r/'Sources/NFBMovieGeometryPolicy.h').exists()
m=(r/'Sources/NFBManager.m').read_text();c=(r/'Sources/NFBSplitCoordinator.m').read_text()
for token in ('NFBConfigureHomeSwipeClose','NFBStowCanBegin','rotateWindow:target','NFBEnableOpenMultiScreen','NFBPlanRail'):
 assert token in m,token
assert 'self.generation++; self.operationEpoch++;' in c
w=(r/'Sources/NFBWindowControls.m').read_text()
assert 'window!=observation.portrait' in w
assert 'NFBDispatchRightEdgeTap(window, tap)' in w
assert 'if (kind == 1)' in w or 'kind == 1 ? view : nil' in w
assert 'CGAffineTransformScale' not in w
assert 'setMiniWindowModeEnabled:' not in w
print('PASS: movie implementation physically absent; Open owns multiwindow layout; ordinary desktop, rail/stow and exact swipe preserved')
