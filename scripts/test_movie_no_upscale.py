from pathlib import Path
import tempfile,subprocess,shutil
r=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp);(p/'t.c').write_text('''#include "NFBSplitLayout.h"
#include <assert.h>
int main(void){
 double bounds=320.2251184834, old=1;
 for(int i=0;i<50;i++){
  /* Open rewrites frame width to320 while preserving plugin transform. */
  bounds=320.2251184834/old;
  NFBSplitMovieTarget t=NFBSplitPlanMovie(0,0,390,844,248.02,335.4,595.98,844,bounds,bounds*9/16,(NFBSplitBasis){1,0,0,1},4);
  assert(t.valid && t.scale<=1 && t.width<=390);
  old=t.scale;
 }
 NFBSplitMovieTarget small=NFBSplitPlanMovie(0,0,390,844,151,390,693,844,600,337.5,(NFBSplitBasis){1,0,0,1},4);
 assert(small.valid && small.scale<1 && small.height<=147.0001);
 return 0;}
''')
 subprocess.run([shutil.which('clang') or 'cc','-std=c11','-Wall','-Wextra','-Werror','-I',str(r/'Sources'),str(p/'t.c'),'-lm','-o',str(p/'t')],check=True)
 subprocess.run([str(p/'t')],check=True)
print('PASS: 50 native frame rewrites cannot accumulate outer enlargement; shrink-to-fit retained')
