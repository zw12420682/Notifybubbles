from pathlib import Path
r=Path(__file__).resolve().parents[1]/'Sources'
m=(r/'NFBManager.m').read_text();s=(r/'NFBNativeMovieFit.m').read_text()
assert 'if (locked && !self.lastLocked) [self cancelLockedCleanup]' in m
assert '++self.lockCleanupEpoch; ++self.clearEpoch;' in m
assert 'token!=self.lockCleanupEpoch || !self.enabled' in m
assert 'if (![self isLocked]) return YES;' in m
assert 'minusSet:self.pendingExitRows' in m
for op in ['BOOL cardRequested = NFBQuitSwitcherCard','BOOL forced = NFBTerminateSurvivingProcess','becameActive, NO)) NFBTerminateApp']:
 block=m[:m.index(op)].rsplit('dispatch_after(',1)[1]
 assert '[self cleanupAllowed:lockToken]' in block,op
assert 'manualRevision ? manualRevision.unsignedIntegerValue!=NFBMovieSizeRevision' in s
assert '[NFBFitManual setObject:@(NFBMovieSizeRevision) forKey:self]' in s
assert 'for (UIGestureRecognizer *pan in [NFBActiveFitPans objectForKey:view])' in s
print('PASS: delayed exit guards and per-window manual revision')
