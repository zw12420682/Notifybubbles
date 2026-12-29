from pathlib import Path
r=Path(__file__).resolve().parents[1]
s=((Path(__file__).resolve().parents[1]/'Sources/NFBMovieLayout.m').read_text() + "\n" + (Path(__file__).resolve().parents[1]/'Sources/NFBMovieDesktop.m').read_text());m=(r/'Sources/NFBManager.m').read_text()
assert 'const CGFloat movieGap = 4.0;' in s
assert 'CGRectGetMinY(lower)-CGRectGetMinY(area)-movieGap' in s
assert 'CGPointMake(layoutTarget.x, layoutTarget.y)' in s
assert 'NFBSplitPlanMovie(' in s
assert 'CGAffineTransformScale(basis, ratio, ratio)' in s
assert '!NFBMovieState()->attempted' in s
assert 'if (!NFBDesktopSplitActive()) NFBMovieState()->ownsDesktop = NFBShowDesktopInSplit' in s
assert 'basis.a /= sx' in s
assert 'CGFloat videoBand =' not in s
assert 'CGRect lower=NFBMovieStandardPane(area);' in s
assert 'NFBMovieLowerFrameInView(root)' not in m
assert 'BOOL hideForPosition = floatingApp.length && !atBottomLeft;' in m
print('PASS: video aspect-fit above unchanged portrait; desktop fallback; original rail position gate')
