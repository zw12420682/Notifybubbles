from pathlib import Path
r=Path(__file__).resolve().parents[1]
s=(r/'Sources/NFBMovieLayout.m').read_text().split('void NFBMovieTraceInteraction(',1)[1]
c=(r/'Sources/NFBMovieController.m').read_text()
for t in ['NFBDebugLoggingEnabled()', 'priorGeneration!=NFBMovieState()->generation', 'observation.landscapeWindows', 'matchingVisible=', 'userInteractionEnabled', 'isEqual:[reported objectForKey:view]']:assert t in s,t
for bad in ['userInteractionEnabled =', 'userInteractionEnabled=', 'makeKeyAndVisible', 'AVAudioSession', 'NFBOpenTrollApp(']:assert bad not in s,bad
assert c.index('NFBMovieLayoutWindows(')<c.index('NFBMovieTraceInteraction(')<c.index('NFBMovieEnsureDesktop(')
print('PASS: read-only movie interaction diagnostic and generation deduplication')
