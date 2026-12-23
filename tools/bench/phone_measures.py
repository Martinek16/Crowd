#!/usr/bin/env python3
"""What the phone really did, from its show logs (issue-162).

    python tools/bench/phone_measures.py DIR [DIR ...]

One row per measure, per effect and build group, with the number of shows.
Every show up to 186 has been looked at: none is held out. Judge from
187 on, on whole new shows.
Sound classes per 0.1 s: silence (1 s mean rms < 0.015), loud (>= 0.4 x the
last minute's 75th percentile), else quiet. See work/issue-162.md.
"""
import bisect
import glob
import json
import os
import sys


def load(f):
    R=[]
    for l in open(f):
        l=l.strip()
        if not l: continue
        try: R.append(json.loads(l))
        except Exception: pass
    h=next((r for r in R if r['why']=='header'),{})
    T=[r for r in R if r['why']=='tick']
    return h,R,T
def roll_ref(rms,W=600):
    # 75th percentile of the last 60 s of ticks, updated once a second
    out=[];ref=None
    for i in range(len(rms)):
        if i%10==0:
            w=sorted(rms[max(0,i-W):i+1]); ref=w[int(len(w)*.75)]
        out.append(ref)
    return out
def measure(f):
    h,R,T=load(f); fx=h.get('effect')
    if len(T)<3000: return None
    rt=[r['t'] for r in R]
    tt=[r['t'] for r in T]; rms=[r['rms'] for r in T]; n=len(T)
    ref=roll_ref(rms)
    # state per tick: 0 silence, 1 quiet music, 2 loud
    sm=[sum(rms[max(0,i-5):i+5])/len(rms[max(0,i-5):i+5]) for i in range(n)]
    st=[0 if sm[i]<0.015 else (2 if sm[i]>=0.4*max(ref[i],0.05) else 1) for i in range(n)]
    if fx=='pulse': ev=[r['t'] for r in R if r['why']=='swap:pu']
    else:
        ev=[];c=None
        for r in R:
            if r['why']=='header': continue
            if c is None: c=r['c']
            if r['c']!=c: ev.append(r['t']); c=r['c']
    # Ticks come at about 9.3 Hz, not 10: time is taken from their timestamps.
    dt=[min(b-a,500) for a,b in zip(tt,tt[1:])]+[0]
    mins=lambda s: sum(d for x,d in zip(st,dt) if x==s)/60000.0
    M=dict(build=h.get('build'),fx=fx,sid=os.path.basename(f)[:8],loud=mins(2),quiet=mins(1),sil=mins(0))
    # stops
    pts=[0]+ev+[tt[-1]]
    stop={1:[0,0.0],2:[0,0.0]}
    for a,b in zip(pts,pts[1:]):
        if b-a<4200: continue
        i=bisect.bisect_left(tt,a); j=bisect.bisect_right(tt,b)
        seg=st[i:j]
        if not seg or sum(1 for x in seg if x)/len(seg)<0.7: continue
        k=2 if sum(1 for x in seg if x==2)/len(seg)>=0.5 else 1
        stop[k][0]+=1
        if b-a>=6000: stop[k][1]+=(b-a)/1000
    M['stop_loud']=(stop[2][0],mins(2)/10); M['stop_quiet']=(stop[1][0],mins(1)/10)
    M['stuck6']=(stop[1][1]+stop[2][1], mins(1)+mins(2))
    # steps and offset from the published grid, while loud
    beats=[r['t'] for r in R if r['why']=='beat']
    odd=[0,0];late=[0,0];ks=[]
    for a,b in zip(ev,ev[1:]):
        i=min(bisect.bisect_left(tt,b),n-1)
        bpm=T[i]['bpm']
        if st[i]!=2 or bpm<40 or b-a>6*60000/bpm: continue
        k=(b-a)/(60000/bpm)
        if fx=='pulse' and bpm>145 and abs(k-2)<=.25: k=1
        ks.append(k)
    base=2
    if fx=='pulse' and ks: base=1 if sum(abs(k-1)<=.25 for k in ks)>=sum(abs(k-2)<=.25 for k in ks) else 2
    odd=(sum(abs(k-base)>0.25 for k in ks),len(ks))
    for t in ev:
        i=min(bisect.bisect_left(tt,t),n-1)
        if st[i]!=2 or not beats or T[i]['bpm']<40: continue
        j=bisect.bisect_left(beats,t)
        d=min((t-beats[x] for x in (j-1,j) if 0<=x<len(beats)),key=abs)
        late[1]+=1; late[0]+= d>100
    M['odd']=tuple(odd); M['late']=tuple(late)
    # first change after a break (>=1.5 s not loud, then 1 s loud)
    ret=[];slow=[0,0]; i=0
    while i<n:
        if st[i]!=2:
            j=i
            while j<n and st[j]!=2: j+=1
            if j<n and tt[j]-tt[i]>=1500 and i>100 and sum(1 for x in st[j:j+10] if x==2)>=8:
                if fx=='pulse':
                    k=bisect.bisect_left(ev,tt[j]-150)
                    if k<len(ev):
                        slow[1]+=1; slow[0]+= ev[k]-tt[j]>700
                else:
                    # the light arrived: Basic on colour A, Flash torch on,
                    # at some point in the first 0.7 s (already there counts).
                    on=1 if fx=='flash' else 0
                    slow[1]+=1
                    slow[0]+=not any(r['c']==on for r in R[bisect.bisect_left(rt,tt[j]):bisect.bisect_right(rt,tt[j]+700)])
            i=j
        else: i+=1
    M['hit_late']=tuple(slow)
    # song end / silence: silence of >=4 s: changes after its first 2 s
    tail=[0,0];i=0;chg=0;sil_s=0
    while i<n:
        if st[i]==0:
            j=i
            while j<n and st[j]==0: j+=1
            if tt[j-1]-tt[i]>=4000:
                c=sum(1 for t in ev if tt[i]+2000<t<tt[j-1])
                chg+=c; sil_s+=(tt[j-1]-tt[i]-2000)/1000
            i=j
        else: i+=1
    M['silence']=(chg,sil_s/60)
    # brightness level changes (Basic): a level counts after 1 s
    if fx=='basic':
        lv=None;cnt=0;i=0
        while i<n:
            b=T[i].get('b')
            if b is None: i+=1; continue
            j=i
            while j<n and T[j].get('b') is not None and abs(T[j]['b']-b)<0.012: j+=1
            if j-i>=10:
                if lv is not None and abs(b-lv)>0.06: cnt+=1
                if lv is None or abs(b-lv)>0.06: lv=b
            i=max(j,i+1)
        M['bright']=(cnt,(mins(1)+mins(2))/10)
    # tempo doubled / halved: published tempo jumps by ~2
    bp=[r['bpm'] for r in T]; dbl=0
    for i in range(1,n):
        if bp[i-1]>40 and bp[i]>40 and st[i]:
            q=bp[i]/bp[i-1]
            if 1.85<q<2.15 or .46<q<.54: dbl+=1
    M['octave']=(dbl,(mins(1)+mins(2))/10)
    M['fast']=(sum(1 for i in range(n) if st[i]==2 and bp[i]>=160), int(mins(2)*600))
    return M
KEYS=[('stop_loud','stops >4 s, loud music /10 min'),('stop_quiet','stops >4 s, quiet music /10 min'),('stuck6','seconds stuck >=6 s /min'),('odd','uneven steps, loud %'),('late','>100 ms after app\'s own grid %'),('hit_late','after a break: no light in 0.7 s %'),('silence','changes /min in silence'),('bright','brightness level changes /10 min'),('octave','tempo x2 or /2 jumps /10 min'),('fast','loud time at >=160 BPM %')]
def agg(ms,k):
    v=[m[k] for m in ms if k in m]
    a=sum(x for x,_ in v); b=sum(y for _,y in v)
    if not b: return None,0
    pct=k in('odd','late','hit_late','fast')
    return a/b*(100 if pct else 1), sum(1 for x,y in v if y>0)


def group(build):
    b = int(build)
    return '160-167' if b <= 167 else '171-173' if b <= 173 else '179-184' if b <= 184 else str(b)


def main(dirs):
    files = [f for d in dirs for f in sorted(glob.glob(os.path.join(d, '*.jsonl')))]
    ms = [m for m in map(measure, files) if m]
    print(f'{len(ms)} shows of 5 min and more')
    for fx in ('basic', 'flash', 'pulse'):
        groups = sorted({group(m['build']) for m in ms if m['fx'] == fx})
        print('=====', fx)
        print('%-36s' % '' + ''.join('%14s' % g for g in groups))
        for key, name in KEYS:
            row = '%-36s' % name
            for g in groups:
                v, n = agg([m for m in ms if m['fx'] == fx and group(m['build']) == g], key)
                row += '%14s' % ('-' if v is None else f'{v:.2f} ({n})')
            print(row)
    print('===== target: best quarter and median of shows of 20 min and more')
    for fx in ('basic', 'flash', 'pulse'):
        long = [m for m in ms if m['fx'] == fx and m['loud'] + m['quiet'] + m['sil'] >= 20]
        print(fx, len(long), 'shows')
        for key, name in KEYS:
            v = sorted(a for a, _ in (agg([m], key) for m in long) if a is not None)
            if v:
                print(f'  {name:36}{v[len(v) // 4]:8.2f}{v[len(v) // 2]:8.2f}  ({len(v)})')


if __name__ == '__main__':
    main(sys.argv[1:])
