#!/usr/bin/env python3
"""The Monterey port's mechanical rewrites, the same for any version of Cra. Idempotent. codemod.py <root>"""
import re,sys,subprocess,pathlib
root=pathlib.Path(sys.argv[1]); changed=0; swiftui=[]
SUBS=[
 (re.compile(r'^import Observation\b',re.M),'import Perception'),
 (re.compile(r'@Observable\b'),'@Perceptible'),
 (re.compile(r'@ObservationIgnored\b'),'@PerceptionIgnored'),
 (re.compile(r'\bwithObservationTracking\b'),'withPerceptionTracking'),
 (re.compile(r'(?<![.\w])@Bindable\b'),'@Perception.Bindable'),
]
files=[p for d in ('Sources','Packages/CraCore/Sources','Packages/CraCore/Tests') for p in (root/d).rglob('*.swift')]
for p in files:
    if p.name in ('MacOS12Compat.swift', 'LenientURLParsing.swift') or 'Monterey' in str(p): continue
    s=o=p.read_text()
    for r,t in SUBS: s=r.sub(t,s)
    app='Packages/CraCore' not in str(p)
    needs=re.search(r'@Perceptible|@PerceptionIgnored|withPerceptionTracking|@Perception\.Bindable|WithPerceptionTracking',s)
    if needs and not re.search(r'^import Perception\b',s,re.M):
        s=re.sub(r'^(import [^\n]+\n)',lambda m:m.group(1)+'import Perception\n',s,count=1,flags=re.M)
    if s!=o: p.write_text(s); changed+=1
    if app and re.search(r'^import SwiftUI',s,re.M): swiftui.append(str(p))
print('rewritten',changed,'swiftui files',len(swiftui)); (root/'.swiftui-files').write_text('\n'.join(swiftui))
