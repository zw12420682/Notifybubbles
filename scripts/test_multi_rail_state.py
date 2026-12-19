from pathlib import Path
r=Path(__file__).resolve().parents[1]
m=(r/'Sources/NFBManager.m').read_text();s=(r/'Sources/NFBOpenMultiScreen.m').read_text();h=(r/'Sources/NFBRailLayout.h').read_text()
block=m.split('if (NFBOpenMultiScreenEnabled()) {',1)[1].split('// Keyboard avoidance',1)[0]
assert 'self.window.hidden=YES' in block
assert 'userInteractionEnabled=NO' in block
assert 'railFullyStowed=' not in block and 'edgeExpanded=' not in block
assert m.index('if (NFBOpenMultiScreenEnabled()) {')<m.index('if (self.railFullyStowed &&')
assert 'NFBRefreshOpenMultiScreenState(^{ [weakSelf setNeedsRefresh]; });' in m
sync=s.split('void NFBRefreshOpenMultiScreenState',1)[1]
assert 'toggleMultiScreenMode' not in sync
assert 'operation!=NFBMultiRequestToken' in sync
assert 'if (!supported' in sync and 'NFBMultiKnownEnabled=active' in sync
assert 'now-NFBMultiLastRefresh<0.5' in sync
assert 'double x = plainX;' in h
print('PASS: live native state sync, whole-window hide before stow, state-preserving restore, physical screen edge rail')
