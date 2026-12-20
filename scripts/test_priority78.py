from pathlib import Path
r=Path(__file__).resolve().parents[1]
s=(r/'Sources/NFBNativeMovieFit.m').read_text();m=(r/'Sources/NFBManager.m').read_text()
f=s.split('BOOL NFBApplyNativeMovieFit(',1)[1].split('static void (*NFBOriginalManualPan',1)[0]
assert f.index('NFBNativeFitCanApply')<f.index('BOOL reuse=')<f.index('NFBFitRefresh(view,target.scale)')
for x in ['lease.fitBounds','lease.fitUnit','lease.fitArea','lease.fitLower','lease.hostBounds','lease.safeY','lease.appliedTransform','lease.keyboard','current==state.applied','!reapply']:
 assert x in f
assert f.count('view.center=')==1 and 'baselineBottom-CGRectGetMaxY(rendered)' in f
assert 'target.width*=' not in f
for p in ['Preferences/NFBPreferences.m','Sources/Tweak.m']:
 assert 'local.notifybubbles/movie-size.changed' in (r/p).read_text()
q=m.split('- (void)reloadMovieSizeOnly {',1)[1].split('- (void)reloadPreferences',1)[0]
assert 'NFBConfigureMovieSize' in q and 'setNeedsRefresh' in q and 'FavoriteApps' not in q
assert 'NFBLayoutLogDue' in m
print('PASS: geometry cache, single center write, slider-only notification, logging guards')
