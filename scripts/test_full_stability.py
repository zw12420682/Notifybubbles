from pathlib import Path
r=Path(__file__).resolve().parents[1];w=(r/'Sources/NFBWindowControls.m').read_text()
f=w.split('void NFBObserveSplitPlacement',1)[1].split('void NFBRecheckSplitPlacement',1)[0]
assert '[completedInitialPlacement containsObject:view]' in f
assert 'if (initialApplied || operation!=NFBSplitCoordinator.shared.operationEpoch) return;' in f
assert 'initialApplied=YES;' in f and '[completedInitialPlacement addObject:window]' in f
assert 'window, scale, 0.86' in f
assert 'CGRect lower=NFBMovieStandardPane(area);' in w
fit=w.split('// Keep the desktop anchor stable.',1)[1].split('movieLowerScreen =',1)[0]
assert 'if (moviePortrait.window)' in fit
assert 'NFBMovieValidLower(keyboardLower,area)' in fit
assert 'movieDesktopAnchor.frame' not in fit
assert '0.86' in (r/'Sources/NFBMovieGeometryPolicy.h').read_text()
assert not (r/'Sources/NFBOpenMultiScreen.m').exists()
print('PASS: full52 footprint/ratio retained; initial placement consumed once; real portrait fit without desktop anchor changes')
