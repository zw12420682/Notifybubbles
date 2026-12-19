from pathlib import Path
import tempfile,subprocess,shutil
r=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp);(p/'t.c').write_text('''#include "NFBNativeFitOwnership.h"
#include <assert.h>
int main(void){
 NFBNativeFitOwnership s={0};
 assert(NFBNativeFitCanApply(&s,.462,false));
 NFBNativeFitCommit(&s,.55);assert(s.original==.462);
 for(int i=0;i<100;i++){
  assert(NFBNativeFitCanApply(&s,.55,false));NFBNativeFitCommit(&s,.55);
 }
 assert(NFBNativeFitCanRestore(&s,.55,true,false));
 assert(!NFBNativeFitCanApply(&s,.60,false));
 assert(!NFBNativeFitCanRestore(&s,.60,true,false));
 assert(!NFBNativeFitCanApply(&s,.55,false));
 s=(NFBNativeFitOwnership){0};assert(NFBNativeFitCanApply(&s,.462,false));
 NFBNativeFitCommit(&s,.55);assert(!NFBNativeFitCanRestore(&s,.55,false,false));
 s=(NFBNativeFitOwnership){0};assert(NFBNativeFitCanApply(&s,.462,false));
 NFBNativeFitCommit(&s,.55);assert(!NFBNativeFitCanRestore(&s,.55,true,true));
 s=(NFBNativeFitOwnership){0};assert(!NFBNativeFitCanApply(&s,NAN,false));
 assert(!NFBNativeFitCanApply(&s,.462,true));
 return 0;}
''')
 subprocess.run([shutil.which('clang') or 'cc','-std=c11','-Wall','-Wextra','-Werror','-I',str(r/'Sources'),str(p/'t.c'),'-lm','-o',str(p/'t')],check=True)
 subprocess.run([str(p/'t')],check=True)
print('PASS: original scale captured once; repeated fit stable; external/manual scale yields; exit context mismatch never overwrites')
