from pathlib import Path
import tempfile,subprocess,shutil
r=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp);(p/'t.c').write_text('''#include "NFBCenteredFitPolicy.h"
#include <assert.h>
int main(void){
 NFBCenteredNativeTarget t=NFBCenteredNativeFit(0,47,390,248.02,4,693,390);
 assert(t.valid && t.width<=390.0001 && t.height<=197.0201);
 assert(fabs(t.y-(47+(248.02-4-47)/2))<1e-8);
 NFBCenteredNativeTarget wide=NFBCenteredNativeFit(0,47,390,400,4,693,390);
 assert(wide.valid && fabs(wide.width-390)<1e-8);
 assert(wide.y-wide.height/2>47);
 for(int i=0;i<100;i++){
  NFBCenteredNativeTarget a=NFBCenteredNativeFit(0,47,390,248.02,4,693,390);
  assert(a.scale==t.scale && a.y==t.y);
 }
 assert(!NFBCenteredNativeFit(0,47,390,40,4,693,390).valid);
 assert(!NFBCenteredNativeFit(0,NAN,390,248,4,693,390).valid);
 return 0;}
''')
 subprocess.run([shutil.which('clang') or 'cc','-std=c11','-Wall','-Wextra','-Werror','-I',str(r/'Sources'),str(p/'t.c'),'-lm','-o',str(p/'t')],check=True)
 subprocess.run([str(p/'t')],check=True)
print('PASS: centered native absolute fit, width-first vertical centering, 100 identical repeated fits, invalid safe area rejected')
