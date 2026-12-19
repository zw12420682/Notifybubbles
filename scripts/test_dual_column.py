from pathlib import Path
import tempfile,subprocess,shutil
r=Path(__file__).resolve().parents[1]
m=(r/'Sources/NFBManager.m').read_text();w=(r/'Sources/NFBWindowControls.m').read_text()
assert 'splitNow && !keyboardUp && self.favoriteApps.count' in m
assert 'plan.favorites=CGRectMake(left,rowsY,side,available)' in m
assert 'plan.rail=CGRectMake(right,rowsY,side,available)' in m
assert 'NFBPlaceNewLandscapeWindow(view)' in w
f=w.split('static void NFBPlaceNewLandscapeWindow',1)[1].split('void NFBObserveSplitPlacement',1)[0]
assert 'landscapeInitiallyPlaced containsObject:window' in f
for bad in ('setVisualScale','CGAffineTransform','closeCurrent','NFBOpenTroll','dispatch_after'):
 assert bad not in f,bad
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp);(p/'t.c').write_text('#include "NFBDualColumnPolicy.h"\n#include <assert.h>\nint main(){assert(NFBDualColumnDiameter(99)==0);assert(NFBDualColumnDiameter(117)>=30);assert(NFBDualColumnDiameter(200)==40);assert(NFBDualColumnDiameter(NAN)==0);}')
 subprocess.run([shutil.which('clang') or 'cc','-I',str(r/'Sources'),str(p/'t.c'),'-lm','-o',str(p/'t')],check=True)
 subprocess.run([str(p/'t')],check=True)
print('PASS: left favorites/right backgrounds when space fits; landscape initial top only, no scale or movie layout')
