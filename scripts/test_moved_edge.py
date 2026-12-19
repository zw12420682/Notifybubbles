from pathlib import Path
r=Path(__file__).resolve().parents[1];m=(r/'Sources/NFBManager.m').read_text()
b=m.split('// Presentation only:',1)[1].split('BOOL collapsed',1)[0]
assert 'cornerPresentation' in b and '<=4' in b
for bad in ('closeCurrentWindow','toggleMultiScreenMode','NFBDispatchRightEdgeTap','window.center','floatingApp = nil'):
 assert bad not in b,bad
assert 'BOOL splitNow = split && usableSplit;' in m
assert 'BOOL attached = split &&' in m
assert 'NFBUpdateOpenEdgeSplitIconsVisible(split && !hideForPosition);' in m
assert m.index('NFBObserveSplitPlacement(floatingApp)')<m.index('// Presentation only:')
assert 'if (NFBOpenMultiScreenEnabled()) {' in m
print('PASS: moved pane changes presentation only; actual Open identity/actions intact')
