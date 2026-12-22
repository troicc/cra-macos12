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
 (re.compile(r'\bTask\.sleep\(for: \.seconds\('),'Task.compatSleep(seconds: ('),
 (re.compile(r'\bTask\.sleep\(for: \.milliseconds\('),'Task.compatSleep(milliseconds: ('),
 (re.compile(r'\.scrollIndicators\(\.(automatic|visible|hidden|never)\)'),r'.compatScrollIndicators(.\1)'),
 (re.compile(r'(?<![\w])clipsToBounds\b(?!:)'),'compatClipsToBounds'),
 (re.compile(r'\bdisplayLink\(target:'),'compatDisplayLink(target:'),
 (re.compile(r'\bCADisplayLink\b'),'CompatDisplayLink'),
 (re.compile(r'\.onGeometryChange\(for:'),'.compatOnGeometryChange(for:'),
]
files=[p for d in ('Sources','Packages/CraCore/Sources') for p in (root/d).rglob('*.swift')]
for p in files:
    if p.name in ('MacOS12Compat.swift', 'LenientURLParsing.swift') or 'Monterey' in str(p): continue
    s=o=p.read_text()
    for r,t in SUBS: s=r.sub(t,s)
    # Task.compatSleep(seconds: (x)) -> Task.compatSleep(seconds: x) when x has no parentheses of its own
    s=re.sub(r'(compatSleep\((?:seconds|milliseconds): )\(([^()]*)\)\)',r'\1\2)',s)
    app='Packages/CraCore' not in str(p)
    needs=re.search(r'@Perceptible|@PerceptionIgnored|withPerceptionTracking|@Perception\.Bindable|WithPerceptionTracking',s)
    if needs and not re.search(r'^import Perception\b',s,re.M):
        s=re.sub(r'^(import [^\n]+\n)',lambda m:m.group(1)+'import Perception\n',s,count=1,flags=re.M)
    if s!=o: p.write_text(s); changed+=1
    if app and re.search(r'^import SwiftUI',s,re.M): swiftui.append(str(p))
print('rewritten',changed,'swiftui files',len(swiftui)); (root/'.swiftui-files').write_text('\n'.join(swiftui))
