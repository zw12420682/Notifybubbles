from pathlib import Path
s=((Path(__file__).resolve().parents[1]/'Sources/NFBMovieLayout.m').read_text() + "\n" + (Path(__file__).resolve().parents[1]/'Sources/NFBMovieDesktop.m').read_text())
a=s.index('CGRect lower=NFBMovieStandardPane(area);');b=s.index('// Keep the desktop anchor stable.',a)
assert 'NFBMovieState()->anchor.frame = lower' in s[a:b]
assert 'portraitRailReference' not in s[a:b] and 'NFBMovieState()->portrait' not in s[a:b]
assert 'NFBReplaceMoviePaneWithAnchor(window, retained, anchor)' in s
print('PASS: stable movie pane used independently of transient portrait, including house action')

keyboard=s[b:s.index('NFBMovieState()->lowerScreen =',b)]
assert 'if (NFBMovieState()->portrait.window)' in keyboard
assert 'convertRect:NFBMovieState()->portrait.bounds toView:parent' in keyboard
assert 'lower=record.fitLowerFrame;' in keyboard
assert 'record.fitLowerWindow==NFBMovieState()->portrait' in keyboard
assert 'NFBMovieState()->anchor.frame' not in keyboard
