"""Replay Beat This! Live (Android BeatThisLiveEngine.kt port) on corpus audio.
Writes <out>/<track>.jsonl : one line per 512-sample (48k) audio frame: [t_ms,bpm,conf,beatAgeMs,downAgeMs]."""
import sys, os, json, math, wave
import numpy as np
import onnxruntime as ort
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
WAV = os.environ.get('WAV_DIR', ROOT + '/corpus/{track}/audio.wav')
SR=22050.0; NFFT=1024; HOP=441; NM=128; WIN=250; STEP=12; NB=NFFT//2+1
def hz2mel(f):
    fsp=200/3; ml=1000/fsp; ls=math.log(6.4)/27
    return ml+math.log(f/1000)/ls if f>=1000 else f/fsp
def mel2hz(m):
    fsp=200/3; ml=1000/fsp; ls=math.log(6.4)/27
    return 1000*math.exp(ls*(m-ml)) if m>=ml else fsp*m
def fb():
    mm,mx=hz2mel(30),hz2mel(11000)
    fp=[mel2hz(mm+(mx-mm)*i/(NM+1)) for i in range(NM+2)]
    W=np.zeros((NM,NB),np.float32); bh=SR/NFFT
    f=np.arange(NB)*bh
    for m in range(NM):
        l,c,r=fp[m],fp[m+1],fp[m+2]; dl=max(1e-9,c-l); dr=max(1e-9,r-c)
        W[m]=np.maximum(0.0,np.minimum((f-l)/dl,(r-f)/dr))
    return W
W=fb(); HANN=(0.5*(1-np.cos(2*np.pi*np.arange(NFFT)/NFFT))).astype(np.float32)
sess=ort.InferenceSession(ROOT+'/assets/models/beat_this_live_int8.onnx',providers=['CPUExecutionProvider'])
def parse(beat,down,wend):
    th=0.0; bt=[]; lb=-1000; ld=-1000; lastdown=-1.0; peak=-10.0
    for t in range(2,WIN):
        c=beat[t-1]
        if c>=th and c>=beat[t-2] and c>=beat[t] and (t-lb)>=5:
            tm=wend+(t-(WIN-1))*20.0; bt.append(tm); peak=max(peak,c); lb=t
            md=max(down[t-2],down[t-1],down[t])
            if md>=th and (t-ld)>=10: lastdown=tm; ld=t
    if len(bt)<2: return (0.0,0.0,-1.0,-1.0)
    ib=[bt[i]-bt[i-1] for i in range(1,len(bt)) if 250<=bt[i]-bt[i-1]<=1400]
    if not ib: return (0.0,0.0,-1.0,-1.0)
    ib.sort(); base=ib[min(len(ib)-1,len(ib)//4)]; fo=[]
    for dt in ib:
        if base*1.75<=dt<=base*2.25 and dt*.5>=250: fo.append(dt*.5)
        elif base*2.75<=dt<=base*3.25 and dt/3>=250: fo.append(dt/3)
        else: fo.append(dt)
    fo.sort(); med=fo[len(fo)//2]; bpm=60000/med
    inl=sum(1 for d in fo if abs(d-med)<=med*.12); reg=inl/len(fo)
    if len(fo)<3: reg*=.5
    pc=min(1,max(0,1/(1+math.exp(-peak)))); conf=min(1,max(0,pc*reg*reg))
    return (bpm,conf,bt[-1],lastdown)
def run(track,out,avail_ms=50.0):
    w=wave.open(WAV.format(track=track)); sr=w.getframerate()
    x=np.frombuffer(w.readframes(w.getnframes()),np.int16).astype(np.float64)/32768
    n=len(x); a=0.72 if sr>25000 else 1.0; K=30
    y=np.zeros(n)
    for k in range(K):
        y[k:]+=a*(1-a)**k*x[:n-k]
    r=sr/SR; m=int((n-1)/r)
    xs=np.interp(np.arange(m)*r,np.arange(n),y).astype(np.float32)
    nf=(m-NFFT)//HOP+1
    mel=np.empty((nf,NM),np.float32)
    for s in range(0,nf,512):
        e=min(nf,s+512); idx=np.arange(NFFT)[None,:]+HOP*np.arange(s,e)[:,None]
        mag=(np.abs(np.fft.rfft(xs[idx]*HANN,axis=1))/32.0).astype(np.float32)
        mel[s:e]=np.log1p(1000.0*(mag@W.T))
    runs=[]
    for f in range(STEP-1,nf,STEP):
        lo=max(0,f-WIN+1); seg=mel[lo:f+1]
        inp=np.zeros((WIN,NM),np.float32); inp[WIN-len(seg):]=seg
        b,d=sess.run(None,{'mel':inp[None]})
        wend=(f*HOP+NFFT-1)/SR*1000.0
        runs.append((wend+avail_ms,parse(b[0],d[0],wend)))
    fr=512/sr*1000.0; T=int(n/512); j=0; snap=None
    with open(out,'w') as fo:
        for i in range(T):
            t=(i+1)*fr
            while j<len(runs) and runs[j][0]<=t: snap=runs[j][1]; j+=1
            if snap is None or snap[0]==0.0: fo.write(json.dumps([round(t,2),0,0,-1,-1])+'\n')
            else:
                bpm,conf,lb,ld=snap
                fo.write(json.dumps([round(t,2),round(bpm,2),round(conf,4),round(t-lb,2),round(t-ld,2) if ld>0 else -1])+'\n')
if __name__=='__main__':
    od=sys.argv[1]; os.makedirs(od,exist_ok=True)
    for tr in sys.argv[2:]:
        o=f'{od}/{tr}.jsonl'
        if os.path.exists(o): continue
        run(tr,o); print('done',tr,flush=True)
