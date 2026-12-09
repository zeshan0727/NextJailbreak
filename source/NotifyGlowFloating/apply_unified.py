from pathlib import Path
import plistlib,re
root=Path('.')
runtime=root/'runtime/NotificationGlow.xm'
s=runtime.read_text()
def one(a,b):
 global s
 assert s.count(a)==1, (a,s.count(a))
 s=s.replace(a,b,1)
one('static BOOL UVNGFloatingEnabled;','static BOOL UVNGFloatingEnabled;\nstatic BOOL UVNGFloatingMedicinePills;')
one('    UVNGFloatingEnabled = UVNGBool(@"NotificationGlowFloatingEnabled", NO);','    UVNGFloatingEnabled = UVNGBool(@"NotificationGlowFloatingEnabled", NO);\n    UVNGFloatingMedicinePills = UVNGBool(@"NotificationGlowFloatingMedicinePills", NO);')
one('static BOOL UVNGFloatingAppSelected(NSString *identifier){return identifier.length&&(UVNGFloatingAllApps||[UVNGFloatingSelectedApps containsObject:identifier.lowercaseString]);}','static BOOL UVNGFloatingAppSelected(NSString *identifier){return identifier.length&&((UVNGFloatingMedicinePills&&[identifier isEqualToString:@"com.nextsolution.medtrack"])||UVNGFloatingAllApps||[UVNGFloatingSelectedApps containsObject:identifier.lowercaseString]);}')
runtime.write_text(s.replace('NotifyGlow 1.0.10','NotifyGlow 1.0.11'))
prefs=root/'category/prefs'
f=prefs/'Icon.plist'; data=plistlib.loads(f.read_bytes())
items=data['items']; index=next(i for i,x in enumerate(items) if x.get('key')=='NotificationGlowFloatingEnabled')
switch=dict(items[index]);switch.update(key='NotificationGlowFloatingMedicinePills',label='MedTrack medicine pills',default=False)
items.insert(index+1,switch)
for item in items:
 if item.get('label')=='FLOATING ICONS':
  item['footerText']='One floating engine for app notifications and MedTrack medicines. Enable Medicine pills to display each scheduled medicine using its saved appearance. Shared size, sensitivity, motion mode, speed, bounce, smoothness, glow and rotation settings apply to both. MedTrack and its native notifications remain independent.'
f.write_bytes(plistlib.dumps(data))
for path in [prefs/'Info.plist',prefs/'Root.plist',prefs/'NGController.m']:
 path.write_text(path.read_text().replace('1.0.10','1.0.11'))
for p,version in [(root/'runtime/control','1.0.7'),(root/'category/control','1.0.11')]:
 t=p.read_text()
 t,n=re.subn(r'(?m)^Version: .+$','Version: '+version,t);assert n==1,p
 t=t.replace('runtime.glow (>= 1.0.6)','runtime.glow (>= 1.0.7)')
 t=t.replace('1.0.10 floating icon animation engine','1.0.11 unified notification and medication engine')
 if p.parent.name=='runtime':
  # The separate companion must be removed, rather than running two engines.
  if re.search(r'(?m)^Conflicts:',t):
   t=re.sub(r'(?m)^Conflicts: (.+)$',r'Conflicts: \1, com.nextsolution.medtrack.floating',t)
  else:
   t=t.rstrip()+'\nConflicts: com.nextsolution.medtrack.floating\n'
 p.write_text(t)
v=root/'validate.py';v.write_text(v.read_text().replace('runtime.glow (>= 1.0.6)','runtime.glow (>= 1.0.7)'))
inc=(root/'runtime/NGFloating.inc').read_text()
assert inc.count('[CMMotionManager new]')==1
assert inc.count('[CADisplayLink displayLinkWithTarget')==1
assert 'recordMedicine:' in inc and 'medicineTapped:' in inc
assert 'MTFloating' not in inc and 'MTNotifyGlowObstacles' not in inc
assert sum(x.get('key')=='NotificationGlowFloatingMedicinePills' for x in items)==1
print('Single shared engine and one MedTrack appearance switch validated.')
