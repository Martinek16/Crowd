#!/usr/bin/env python3
"""A second opinion on tempo from a show log (issue-163).

    python tools/bench/tempo_from_loudness.py LOG FROM_S TO_S STEP_S

Takes the loudness rises of the tick rows (at the time of the loudest frame,
`pk`) and measures which beat period they repeat at, in 12 s windows. Trust a
peak only from about 0.55 up; most windows are unclear. It often reads 2/3 or
half beside the true period.
"""
import json,math,cmath,sys
def load(f):
    R=[json.loads(l) for l in open(f) if l.startswith('{')]
    return [r for r in R if r['why']=='tick']
def ons(T):
    o=[]
    for a,b in zip(T,T[1:]):
        d=b['rms']-a['rms']
        if d>0: o.append((b.get('pk',b['t']),d))
    return o
def comb(o,a,b,lo=60,hi=200,step=.5):
    w=[(t,v) for t,v in o if a<=t<b]
    s=sum(v for _,v in w) or 1
    out=[]
    x=lo
    while x<=hi:
        f=x/60000
        out.append((abs(sum(v*cmath.exp(2j*math.pi*f*t) for t,v in w))/s,x)); x+=step
    return sorted(out,reverse=True)
def peaks(o,a,b,n=3):
    res=[]
    for s,x in comb(o,a,b):
        if all(abs(x-y)>5 for _,y in res): res.append((s,x))
        if len(res)==n: break
    return res
if __name__=='__main__':
    T=load(sys.argv[1]); o=ons(T)
    for a in range(int(sys.argv[2])*1000,int(sys.argv[3])*1000,int(sys.argv[4])*1000):
        w=[r['bpm'] for r in T if a<=r['t']<a+12000]
        r130=max(s for s,x in comb(o,a,a+12000,128,133,.25))
        print('%d:%02d shown %3.0f  loudness peaks %s | at130 %.2f'%(a//60000,a//1000%60,sorted(w)[len(w)//2],' '.join('%.0f:%.2f'%(x,s) for s,x in peaks(o,a,a+12000)),r130))
