from pathlib import Path
r=Path(__file__).resolve().parents[1]/'Sources'
s=(r/'NFBVirtualDisplayController.m').read_text();m=(r/'NFBManager.m').read_text()
for key in ['CFPreferencesSet','setDisplayConfiguration:', 'MSHookMessageEx','NFBOpenTrollApp','setVisualScale:', 'CFPreferencesAppSynchronize','setFrame:']: assert key not in s,key
for key in ['sequence!=token','tracked!=bound','live.floatingWindow!=bound','isUILocked','NFBDebugLoggingEnabled()', 'fixedVirtualSceneFrame','@encode(CGRect)','virtualExcluded=','ratioExcluded=']: assert key in s,key
assert m.count('NFBVirtualObserve(')==3 and 'fullscreen-request' in m
print('PASS: virtual display observer has no preference or window writes; stale samples guarded')
