from pathlib import Path
import tempfile,subprocess,shutil
r=Path(__file__).resolve().parents[1];s=((Path(__file__).resolve().parents[1]/'Sources/NFBMovieLayout.m').read_text())
f=s.split('BOOL sameLower=record.fitLowerKnown',1)[1].split('NFBMovieState()->lowerScreen =',1)[0]
for token in ('record.fitLowerWindow==NFBMovieState()->portrait','record.fitLowerParent==NFBMovieState()->portrait.superview','record.fitLowerHost==NFBMovieState()->portrait.window','CGRectEqualToRect(record.fitArea,area)','else if (sameLower)','lower=record.fitLowerFrame;','continue;'):
 assert token in f,token
assert 'NFBMovieStandardPane' not in f
assert 'record.fitLowerKnown=NO' in f
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp);(p/'t.c').write_text('''#include "NFBMovieGeometryPolicy.h"
#include <assert.h>
int main(void){
assert(NFBMovieLowerGeometryValid(0,151,390,693,0,0,390,844));
assert(!NFBMovieLowerGeometryValid(-27.3,199.51,390,693,0,0,390,844));
assert(NFBMovieLowerGeometryValid(0,248.02,335.4,595.98,0,0,390,844));
return 0;}
''')
 subprocess.run([shutil.which('clang') or 'cc','-std=c11','-Wall','-Wextra','-Werror','-I',str(r/'Sources'),str(p/'t.c'),'-lm','-o',str(p/'t')],check=True)
 subprocess.run([str(p/'t')],check=True)
print('PASS: device invalid lower rejected; same target cache retained; changed identity/parent/host/area cannot reuse')
