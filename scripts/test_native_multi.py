from pathlib import Path
r=Path(__file__).resolve().parents[1]
s=(r/'Sources/NFBOpenMultiScreen.m').read_text();m=(r/'Sources/NFBManager.m').read_text()
for name in ('NFBDesktopHost.m','NFBDesktopHost.h','NFBWidgetDetachTrace.m'):
 assert not (r/'Sources'/name).exists()
assert 'queryBarGestureCommandState:completion:' in s
assert '@"ToggleMultiScreenMode"' in s and '@"toggleMultiScreenMode"' in s
assert 'if (enabled) { finish(YES' in s
assert s.index('if (enabled)')<s.index('objc_msgSend)(bridge,NSSelectorFromString(@"toggleMultiScreenMode"))')
assert 'responded=YES' in s and 'NFBMultiRequestPending' in s
assert 'CFPreferencesSet' not in s and 'NSUserDefaults' not in s
assert 'BOOL hideForPosition = floatingApp.length && !atBottomLeft;' in m
assert 'NFBEnableOpenMultiScreen' in m and 'replaceWindowWithDesktop' not in m
assert m.count('!NFBOpenMultiScreenEnabled()')==2
rail=(r/'Sources/NFBRailLayout.h').read_text()
assert 'NFBContainedRailX' in rail
for path in (r/'Sources').glob('*'):
 if path.suffix in ('.m','.h'):
  assert 'NFBShowDesktopInSplit' not in path.read_text(),path.name
print('PASS: native multi query-before-enable; no blind toggle; no hosted desktop; free-position rail; no previous-pane closure after enable')
