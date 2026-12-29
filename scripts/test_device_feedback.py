from pathlib import Path
import shutil,subprocess,tempfile
r=Path(__file__).resolve().parents[1]
w=((Path(__file__).resolve().parents[1]/'Sources/NFBWindowControls.m').read_text() + "\n" + (Path(__file__).resolve().parents[1]/'Sources/NFBMovieLayout.m').read_text() + "\n" + (Path(__file__).resolve().parents[1]/'Sources/NFBMovieDesktop.m').read_text());m=(r/'Sources/NFBManager.m').read_text()
launch=m.split('- (void)tapped:(NFBBubble *)button {',1)[1].split('- (void)showOpenNotice:',1)[0]
keep=launch.split('if (NFBMovieOwnsDesktopSession()) {',1)[1].split('} else [NFBSplitCoordinator.shared closeDesktop];',1)[0]
assert 'beginUserWindowOperation' in keep and 'closeDesktop' not in keep and 'Parked(' not in keep
house=w.split('BOOL NFBReplaceObservedSplitWithDesktop',1)[1].split('static __weak UIView *NFBOpeningLower',1)[0]
assert house.index('window!=observation.portrait') < house.index('NFBReplaceMoviePaneWithAnchor')
assert house.index('NFBReplaceMoviePaneWithAnchor') < house.index('NFBMovieState()->desktopSession=NFBDesktopSessionIdentifier()')
assert 'if (!NFBMovieState()->active) return NFBReplaceSplitWithDesktop(window);' in house
b=(r/'Sources/NFBOpenSplitBackend.m').read_text()
assert 'return NFBReplaceObservedSplitWithDesktop(window);' in b
assert 'NFBMovieState()->desktopSession==NFBDesktopSessionIdentifier()' in w
cache=w.split('CGRect NFBSplitFrameInView',1)[1].split('BOOL NFBSplitFrameClassUnavailable',1)[0]
assert cache.index('NFBMovieValidLower(frame, root.bounds)') < cache.index('portraitRailReference = frame')
layout=w.split('CGRect lower=NFBMovieStandardPane(area);',1)[1].split('// Keep the desktop anchor stable.',1)[0]
assert 'CGRectGetMaxY(area)-height' in (r/'Sources/NFBMovieInternal.h').read_text()
assert 'portraitRailReference' not in layout and 'NFBMovieState()->portrait' not in layout
assert layout.index('if (!NFBMovieValidLower(lower, area))') < layout.index('NFBMovieState()->anchor.frame = lower')
attempt=w.split('if (NFBMovieState()->active && !NFBMovieState()->portrait && NFBMovieState()->anchor.window',1)[1].split('NFBMovieState()->desktopSession=',1)[0]
assert attempt.index('NFBMovieValidLower') < attempt.index('NFBMovieState()->attempted = YES')
with tempfile.TemporaryDirectory() as tmp:
 out=str(Path(tmp)/'geometry')
 subprocess.run([shutil.which('clang') or 'cc','-std=c11','-Wall','-Wextra','-Werror','-I',str(r/'Sources'),str(r/'Tests/MovieGeometryPolicyTests.c'),'-lm','-o',out],check=True)
 subprocess.run([out],check=True)
print('PASS: bubble launch keeps owned movie session; close geometry never enters reference/anchor/attempt state')
