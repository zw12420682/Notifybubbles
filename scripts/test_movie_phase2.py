from pathlib import Path
r=Path(__file__).resolve().parents[1]/'Sources'
c=(r/'NFBMovieController.m').read_text();d=(r/'NFBMovieDesktop.m').read_text();b=(r/'NFBMovieBackdrop.m').read_text();l=(r/'NFBMovieLayout.m').read_text()
assert 'active!=activeNow' in c and '++NFBMovieState()->generation' in c
assert d.count('generation!=NFBMovieState()->generation')==2
assert 'generation==NFBMovieState()->generation' in d
assert 'if (!CGRectEqualToRect(black.frame,area))' in b
assert 'bi+1!=li' in b and 'else if (black.layer.mask)' in b
assert 'if (!CGRectEqualToRect(NFBMovieState()->anchor.frame,lower))' in l
print('PASS: epoch-bound movie jobs and idempotent backdrop/anchor writes')
