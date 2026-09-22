import json,sys,glob,os,re
R='C:/Crowd/crowd/tools/results'
BPM={'a3_128_plain':128,'b1_128_openhat':128,'b3_124_house':124,'c1_140_plain':140,'c2_174_plain':174,'n2_pink':0,'n3_speech':0}
def tally(path,bpm):
    locked=0;tot=0;sw={};on=0;off=0;oth=0
    for line in open(path):
        line=line.strip()
        if not line: continue
        try: d=json.loads(line)
        except: continue
        if d.get('e')=='st':
            tot+=1
            if d.get('clk')=='locked': locked+=1
        elif d.get('e')=='swap':
            p=d.get('p','?'); sw[p]=sw.get(p,0)+1
            if bpm:
                beat=60000.0/bpm
                ph=(d['t']%beat)/beat
                dist=min(ph,1-ph)
                if dist<=0.25: on+=1
                elif abs(ph-0.5)<=0.25: off+=1
                else: oth+=1
    n=sum(sw.values())
    return locked,tot,n,sw,on,off
for name in BPM:
    for tag in ['','.c1.3','.c1.6','.c2.0']:
        p=f'{R}/{name}.show.w0.25{tag}.jsonl'
        if not os.path.exists(p): continue
        locked,tot,n,sw,on,off=tally(p,BPM[name])
        cm=sum(v for k,v in sw.items() if k.startswith('cm'))
        pct=100.0*locked/tot if tot else 0
        onp=100.0*on/(on+off) if on+off else 0
        print(f'{name:16s} {tag or "base":6s} lock={pct:5.1f}% swaps={n:4d} cm={cm:4d} onbeat={onp:5.1f}%')
    print()
