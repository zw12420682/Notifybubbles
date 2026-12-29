from pathlib import Path
r=Path(__file__).resolve().parents[1]
m=(r/'Sources/NFBManager.m').read_text()
w=((Path(__file__).resolve().parents[1]/'Sources/NFBMovieLayout.m').read_text() + "\n" + (Path(__file__).resolve().parents[1]/'Sources/NFBMovieDesktop.m').read_text())
assert 'movieFit' not in m and 'CGFloat movieSide' not in m
assert 'BOOL hideForPosition = floatingApp.length && !atBottomLeft;' in m
assert 'plan.favoritesVisible =' not in m
assert 'NFBRailPlan plan = NFBPlanRail(' in m
assert 'movieDoubleTap' not in m
assert 'if (!NFBDesktopSplitActive()) NFBMovieState()->ownsDesktop = NFBShowDesktopInSplit' in w
start=w.index('static void movieRestore('); end=w.index('void NFBReconcileMiniOrder(', start)
restore=w[start:end]
assert restore.index('if (record.moved && sameOwner)') < restore.index('view.transform = record.transform')
assert 'CGRectGetMinY(lower)-CGRectGetMinY(area)-movieGap' in w
print('PASS: original rail plan/position gate; untouched portrait restoration; movie actions and top fit retained')
