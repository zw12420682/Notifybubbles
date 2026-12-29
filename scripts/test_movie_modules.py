"""Guard actual linkage, single-observation orchestration and phase boundaries."""
from pathlib import Path
r=Path(__file__).resolve().parents[1]
units=['NFBMovieController','NFBMovieDesktop','NFBMovieLayout','NFBMovieBackdrop']
make=(r/'Makefile').read_text()
for name in units: assert make.count('Sources/'+name+'.m')==1,name
core,desktop,layout,back=[(r/'Sources'/(name+'.m')).read_text() for name in units]
controls=(r/'Sources/NFBWindowControls.m').read_text()
assert 'NFBMovieRecord' not in controls and 'NFBMovieCutoutLayer' not in controls
assert 'NFBMovieState()->' not in controls
assert 'NFBMovieNoteSwipe(window,sid,op)' in controls
assert 'NFBApplyNativeMovieFit(' in layout and 'NFBMoviePlaceBlack(parent,area,windows)' in layout
assert 'NFBShowDesktopInSplit(' in desktop and 'NFBShowDesktopInSplit(' not in layout+back
assert 'NFBMovieCutoutLayer' in back and 'NFBMovieCutoutLayer' not in core+layout+desktop
assert 'NFBCaptureOpenWindows(' not in layout+back
body=core.split('BOOL NFBApplyMovieObservation(',1)[1].split('void NFBRecheckMovieLayout(',1)[0]
assert 'NFBCaptureOpenWindows(' not in body
pos=-1
for step in ['NFBSplitRetainMovieWithClosure(', 'NFBMovieAdvanceDesktop(', 'NFBMovieLayoutWindows(', 'NFBMovieEnsureDesktop(', 'NFBMovieMaskBlack(', 'NFBUpdateMovieDesktopTouchHosts(', 'NFBReconcileMiniOrder(', 'NFBPublishMovieTouchWindows(', 'NFBMovieReleaseUnused(', 'NFBMoviePruneBlack(']:
    assert body.count(step)==1 and body.index(step)>pos,step
    pos=body.index(step)
print('PASS: four movie units linked once; state ownership, observation and teardown order')
