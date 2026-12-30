from pathlib import Path
r=Path(__file__).resolve().parents[1]/'Sources'
s=(r/'NFBMovieTrace.m').read_text();d=(r/'NFBDesktopHost.m').read_text();m=(r/'NFBManager.m').read_text()
for key in ['NFBDebugLoggingEnabled()', 'generation!=NFBMovieState()->generation','CGRectContainsPoint(v.bounds,local)','event.type!=UIEventTypeTouches','lastHit[route]','static __weak UIView','window.windowScene!=host.windowScene']: assert key in s,key
for key in ['sendEvent:', 'hitTest:', 'makeKey', 'userInteractionEnabled=', 'AVAudioSession', 'addGestureRecognizer:', 'allTouches','snapshotView']: assert key not in s,key
assert d.count('originalMovieHostHit(object, selector, point, event)')==1
assert d.count('nativeHitInHost:object point:point event:event session:session.identifier')==1
for path in ['NFBTraceLeased','NFBTraceNative','NFBTraceDesktop']: assert path in d
assert 'NFBTraceOverlay' in m
print('PASS: read-only upper hit trace; no synthetic events, recursive hit testing or focus writes')
