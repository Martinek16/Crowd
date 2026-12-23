import json,glob,os,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import score as S
for fx in ('basic','flash','pulse'):
    b={0:[0,0],1:[0,0],2:[0,0]}
    for p in glob.glob(sys.argv[1]+'/*.json'):
        n=os.path.basename(p)[:-5]
        if S.is_hold(n): continue
        r=json.load(open(p))[fx]
        ref=json.load(open(f'{sys.argv[2]}/{n}.json'))
        pulse=[(s['start']*1000,s['end']*1000) for s in ref['segments'] if s['label']=='pulse']
        ev=r['events']
        for (t0,b0),(t1,b1) in zip(ev,ev[1:]):
            if b1<=0 or not any(a+10000<=t0 and t1<c for a,c in pulse): continue
            w=int(t1//10000)*10000
            d=sum(1 for x in r['drops'] if w<=x<w+10000)
            k=min(d,2); b[k][1]+=1; b[k][0]+=round((t1-t0)/(60000/b1))!=2
    print(fx, {('0' if k==0 else '1' if k==1 else '2+'):(round(v[0]/v[1],3) if v[1] else None, v[1]) for k,v in b.items()})
