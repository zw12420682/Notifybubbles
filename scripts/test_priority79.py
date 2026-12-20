from pathlib import Path
r=Path(__file__).resolve().parents[1]/'Sources'
w=(r/'NFBWindowControls.m').read_text();d=(r/'NFBDesktopHost.m').read_text();m=(r/'NFBManager.m').read_text()
f=w.split('void NFBObserveSplitPlacement(',1)[1].split('void NFBRecheckSplitPlacement',1)[0]
assert f.index('NFBHasManualWindowInput(window)') < f.index('if (wroteInitial)')
check=f.split('if (wroteInitial)',1)[1].split('SEL scale =',1)[0]
for guard in ['initialParent!=window.superview','initialHost!=window.window','!trackedAtStart','!finalCheck','!CGSizeEqualToSize','NFBMovieValidLower','CGAffineTransformIsIdentity']:
 assert guard in check
assert 'setVisualScale' not in check and 'dispatch_after' not in check
assert 'previous!=active.window' in d and 'previous.windowScene==active.window.windowScene' in d
assert 'session!=park' in d and 'desktop-focus: settled' in d
assert 'NFBTickReconcileDue(tickNow - self.lastLayoutAt)' in m
assert '(void)room;' not in w
print('PASS: bounded placement confirmation, same-scene focus and common reconcile policy')
