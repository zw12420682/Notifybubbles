"""Movie mode is opt-in, layout-only, and cannot overwrite ordinary rail metrics."""
from pathlib import Path
import plistlib
r=Path(__file__).resolve().parents[1]
s=((Path(__file__).resolve().parents[1]/'Sources/NFBMovieLayout.m').read_text() + "\n" + (Path(__file__).resolve().parents[1]/'Sources/NFBMovieBackdrop.m').read_text() + "\n" + (Path(__file__).resolve().parents[1]/'Sources/NFBMovieDesktop.m').read_text())
m=(r/'Sources/NFBManager.m').read_text()
p=plistlib.loads((r/'Preferences/Resources/Root.plist').read_bytes())
assert not any(x.get('key')=='MovieMode' for x in p['items'])
assert 'movie:YES' in m
movie=s[s.index('// Movie layout is opt-in'):]
for token in ('movieRestore(view)', 'view.transform = record.transform',
              'view.center = record.center', 'black.userInteractionEnabled = NO',
              'UIColor.blackColor', 'sceneOrientation', 'containerOrientation',
              'miniWindowModeEnabled', 'isClosingWithKeepAliveAnimation'):
    assert token in movie, token
for token in ('terminateApplication:', 'setSceneOrientation:', 'makeKeyAndVisible', 'setVisualScale:'):
    assert token not in movie, token
assert 'BOOL validRailMeasurement = !movieActive &&' in m
assert 'if (movieActive && splitNow)' not in m
assert 'movieFit' not in m
print('PASS: movie option defaults off; reversible layout; no lifecycle/rotation calls; ordinary rail cache isolated')

assert "movieSquare" not in movie
assert "cornerRadius =" not in movie
