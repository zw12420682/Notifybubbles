from pathlib import Path
import plistlib
r=Path(__file__).resolve().parents[1]
s=(r/'Sources/NFBSystemRatio.m').read_text();m=(r/'Sources/NFBManager.m').read_text();w=(r/'Sources/NFBWindowControls.m').read_text()
assert 'BOOL hideForPosition = NO;' in m and 'atBottomLeft' not in m
assert 'NFBPreference(@"SystemPortraitRatio", YES)' in m
assert 'NFBDefaultPortraitScale()' in w
assert '? 0.70 : 0.86' in s
assert '@"fixedVirtualSceneFrame"' in s and '@encode(CGRect)' in s
assert 'miniWindowModeEnabled' in s and 'orientation!=1 && orientation!=2' in s
assert s.index('sig.numberOfArguments!=2') < s.index('MSHookMessageEx(cls,selector')
for bad in ('CGAffineTransformMakeScale','setBounds:','setFrame:','NFBOpenTrollApp','terminate','dispatch_after'):
 assert bad not in s,bad
prefs=plistlib.loads((r/'Preferences/Resources/Root.plist').read_bytes())
entry=next(x for x in prefs['items'] if x.get('key')=='SystemPortraitRatio')
assert entry['cell']=='PSSwitchCell' and entry['default'] is True
assert 'if (moviePortrait.window)' in w
print('PASS: native-scene system ratio, original ratio fallback, 70 percent default, free-position rail')
