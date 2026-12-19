from pathlib import Path
r=Path(__file__).resolve().parents[1]
m=(r/'Sources/NFBManager.m').read_text();s=(r/'Sources/NFBOpenMultiScreen.m').read_text()
assert 'NFBMultiRequestPending || NFBMultiKnownEnabled' in s
assert 'NFBRefreshOpenMultiScreenState' in m
pause=m.split('- (BOOL)applyNativeMultiPause',1)[1].split('- (void)tick {',1)[0]
for token in ('++self.exitEpoch','++self.clearEpoch','beginUserWindowOperation','self.window.hidden=YES','NFBPreserveCurrentSplitPlacement'):
 assert token in pause,token
assert 'railFullyStowed=' not in pause and 'edgeExpanded=' not in pause and 'self.store clear' not in pause
receive=m.split('- (void)receiveRequest:',1)[1].split('- (void)withdrawRequest:',1)[0]
assert 'putApp:appID' in receive and 'if (NFBMultiPaused()) return' not in receive
for name in ('NFBAppExit.m','NFBSwitcher.m','NFBTrollOpen.m','NFBOpenConsole.m','NFBHotspot.m','NFBWindowControls.m','NFBHomeSwipeClose.m'):
 assert 'NFBMultiPaused()' in (r/'Sources'/name).read_text(),name
w=(r/'Sources/NFBWindowControls.m').read_text()
assert 'pauseEpoch!=NFBMultiPauseEpoch()' in w
print('PASS: multi request/active pause, mutation boundaries, stale jobs invalidated, notification records preserved, state-only resume')
