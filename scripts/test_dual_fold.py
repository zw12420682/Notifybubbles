from pathlib import Path
r=Path(__file__).resolve().parents[1];s=(r/'Sources/NFBManager.m').read_text()
assert 'plan.rail=CGRectMake(left,rowsY,side,available)' in s
assert 'plan.favorites=CGRectMake(right,rowsY,side,available)' in s
f=s.split('- (void)dualFoldTapped {',1)[1].split('- (void)desktopActionTapped:',1)[0]
assert 'self.dualUserFolded=YES' in f and 'self.edgeExpanded=NO' in f
for bad in ('closeCurrentWindow','railFullyStowed=YES','NFBDispatchRightEdgeTap','toggleMultiScreenMode'):
 assert bad not in f,bad
assert 'cornerPresentation && !self.dualUserFolded' in s
assert 'case NFBActionUnfoldColumn:\n            self.dualUserFolded=NO;' in s
assert 'self.dualFoldButton.frame=CGRectMake(plan.favorites.origin.x,plan.toggleTop' in s
assert 'self.splitRailDiameter = MIN(34,plan.diameter)' in s
assert '(splitNow ? 48.0 : 34.0)' in s
assert 'self.railStowHandle.imageView.frame=CGRectMake(7,7,34,34)' in s
print('PASS: left backgrounds/right favorites; top fold goes to ordinary edge; restored expansion; bounded edge icon size')
