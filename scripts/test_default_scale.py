from pathlib import Path
import tempfile,subprocess,shutil,plistlib
r=Path(__file__).resolve().parents[1]
s=(r/'Sources/NFBWindowControls.m').read_text()
assert 'DefaultSplitSizePercent' in s
assert '[NSHashTable weakObjectsHashTable]' in s
assert '[initiallyPlacedWindows containsObject:view]) return;' in s
assert 'if (applied) return;' in s
assert 'applied=YES; [initiallyPlacedWindows addObject:window]' in s
assert 'fabs(visualScale(window) - desiredScale)' in s
assert 'miniWindowModeEnabled' in s
p=plistlib.loads((r/'Preferences/Resources/Root.plist').read_bytes())
v=next(x for x in p['items'] if x.get('key')=='DefaultSplitSizePercent')
assert (v['min'],v['max'],v['default'])==(30,100,70)
with tempfile.TemporaryDirectory() as tmp:
 c=Path(tmp)/'t.c';exe=Path(tmp)/'t'
 c.write_text('#include "NFBDefaultSplitScale.h"\n#include <assert.h>\nint main(void){assert(NFBDefaultSplitScaleForPercent(70)==0.7);assert(NFBDefaultSplitScaleForPercent(0)==0.3);assert(NFBDefaultSplitScaleForPercent(200)==1);assert(NFBDefaultSplitScaleForPercent(NAN)==0.7);return 0;}')
 subprocess.run([shutil.which('clang') or 'cc','-std=c11','-Wall','-Wextra','-Werror','-I',str(r/'Sources'),str(c),'-lm','-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
print('PASS: default 70 percent, 30-100 clamp, new window only and no repeated manual-size overwrite')
