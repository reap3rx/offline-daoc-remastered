"""The sounds of Midgard's two new classes (claude, 25 Dec 2026): iron and voices, made from sines and noise."""
import numpy as np, wave, sys
SR=44100; rng=np.random.default_rng(11)
def T(s): return np.arange(int(s*SR))/SR
def lp(x,w): k=np.hanning(w+2)[1:-1]; return np.convolve(x,k/k.sum(),'same')
def room(x,wet=.2,rt=.3,seed=3):
    m=int(1.4*SR); t=np.arange(m)/SR; r=np.random.default_rng(seed).standard_normal(m)*np.exp(-t/rt); r=lp(r,12); r[:int(.012*SR)]=0; r/=np.sqrt((r**2).sum())
    N=len(x)+m; return np.fft.irfft(np.fft.rfft(x,N)*np.fft.rfft(r,N),N)[:len(x)]*wet+x
def save(name,x,peak,fade=.25):
    f=int(fade*SR); x=x.copy(); x[-f:]*=np.linspace(1,0,f)**1.5; x[:60]*=np.linspace(0,1,60); x*=peak/np.abs(x).max()
    with wave.open(f'{sys.argv[1]}/{name}.wav','wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x*32767).astype('<i2').tobytes())
    print(name,round(len(x)/SR,2),round(float(np.sqrt((x**2).mean())),3))
def anvil(f,dur,bright=1.0,ring=1.0):
    t=T(dur); x=np.zeros_like(t)
    for r,a,d in((1,1,.9),(1.51,.55,.7),(2.32,.8,.55),(2.76,.5,.6),(3.9,.45,.33),(5.4,.5,.25),(6.7,.35,.18),(8.9,.3,.11),(11.8,.22,.07)):
        for dt in(.9985,1.0015): x+=a*(bright if r>3 else 1)*np.exp(-t/(d*ring))*np.sin(2*np.pi*f*r*dt*t+rng.uniform(0,6))
    x+=lp(rng.standard_normal(len(t)),3)*np.exp(-t/.006)*3
    return x
def whirl(dur,rate0,rate1,f0,f1):
    t=T(dur); u=t/dur; ph=2*np.pi*np.cumsum(rate0+(rate1-rate0)*u)/SR; am=np.clip(np.sin(ph),0,1)**1.6
    n=rng.standard_normal(len(t)); out=np.zeros_like(t); lo=n
    for k,(w,g) in enumerate(((70,1.4),(28,1.0),(11,.5))): out+=g*(lp(n,w)-lp(n,w*3))
    tone=np.sin(2*np.pi*np.cumsum(f0+(f1-f0)*u+18*np.sin(ph))/SR)*.10
    return (out*2.2+tone)*(.18+am)
def thud(dur,f): t=T(dur); return np.sin(2*np.pi*f*t*(1+1.4*np.exp(-t/.02)))*np.exp(-t/.13)+lp(rng.standard_normal(len(t)),40)*np.exp(-t/.07)*2.2
def pad(x,s): y=np.zeros(int(s*SR)); y[:min(len(x),len(y))]=x[:len(y)]; return y
def at(y,x,s,g=1): i=int(s*SR); n=min(len(x),len(y)-i); y[i:i+n]+=g*x[:n]; return y
# iron
x=whirl(.75,7,12,150,210)*np.concatenate([np.linspace(.2,1,4000),np.ones(int(.75*SR)-4000)]); save('hammer_throw',room(x,.1),.6)
y=np.zeros(int(1.5*SR)); at(y,thud(.6,62),0,1.4); at(y,anvil(410,1.3,.8,.55),.004,.42); save('hammer_land',room(y,.25),.85)
x=whirl(.8,10,21,170,330)*np.linspace(.35,1,int(.8*SR)); save('hammer_home',room(x,.1),.6,.05)
y=np.zeros(int(.7*SR)); at(y,thud(.3,120),0,.8); at(y,anvil(620,.6,.5,.25),.0,.25); save('hammer_catch',room(y,.1),.6)
y=np.zeros(int(2.4*SR)); at(y,thud(1,44),0,2.2); at(y,thud(.7,70),.03,1); at(y,anvil(300,2,.9,.7),.006,.5)
crk=lp(rng.standard_normal(int(1.0*SR)),5)*np.exp(-T(1.0)/.22)*(rng.random(int(1.0*SR))<.03)*14; at(y,crk,.05); save('hammer_slam',room(y,.35,.45),.95)
y=np.zeros(int(3.0*SR)); [at(y,anvil(523,2.0,1.2,1.1),i*.55,g) for i,g in((0,1),(1,.75),(2,.6))]; save('hammer_ring',room(y,.35,.5),.8)
t=T(1.6); f=lp(rng.standard_normal(len(t)),30)*np.clip(t/.5,0,1)*np.exp(-np.clip(t-.7,0,9)/.35)*3+lp(rng.standard_normal(len(t)),6)*(rng.random(len(t))<.02)*np.exp(-t/.6)*4; save('hammer_white',room(at(f,anvil(780,1.2,1.4,.6),.02,.2),.2),.75)
# voices: a handful of throats singing one vowel sliding into another
VOW={'o':((400,1),(780,.6),(2500,.12)),'a':((760,1),(1180,.7),(2600,.25)),'u':((310,1),(640,.35),(2300,.06)),'e':((480,1),(1850,.5),(2600,.3)),'i':((290,1),(2250,.45),(3000,.3))}
def voice(notes,dur,v0,v1,atk,rel,breath=.05,throats=3,slide=0.0,seed=0):
    r=np.random.default_rng(seed); t=T(dur); u=t/dur; out=np.zeros_like(t); env=np.clip(t/atk,0,1)*np.clip((dur-t)/rel,0,1)
    for f in notes:
        for _ in range(throats):
            det=2**(r.normal(0,.07)/12); vib=1+.008*np.sin(2*np.pi*r.uniform(4.5,6)*t+r.uniform(0,6))*np.clip((t-.2)/.4,0,1)
            fr=f*det*vib*2**(slide*u**1.5/12); ph=2*np.pi*np.cumsum(fr)/SR+r.uniform(0,6)
            for k in range(1,int(min(40,6000/f))):
                g=0
                for (fa,a),(fb,b) in zip(VOW[v0],VOW[v1]):
                    c=fa+(fb-fa)*u; A=a+(b-a)*u; g=g+A/(1+((k*f-c)/(70+c*.06))**2)
                out+=g*k**-.55*np.sin(k*ph+k*r.uniform(0,.3))
            out+=breath*lp(r.standard_normal(len(t)),7)*4
    return out*env
A=110.0
save('hex_load',room(voice((A,A*1.5),1.5,'u','o',.35,.5,seed=1),.5,.6),.42)
x=voice((A*3,A*3.17),.75,'o','i',.03,.5,.25,2,-9,seed=2); save('hex_loose',room(x,.35,.4),.5)
x=voice((A*2,A*2.38,A*3,A*4.0),1.9,'a','e',.02,1.2,.12,3,3,seed=4); y=np.zeros(int(2.4*SR)); at(y,x,0,1); at(y,thud(1.2,48),0,26); save('hex_true',room(y,.5,.7),.8)
x=voice((A*.5,A*.75,A,A*1.19),2.6,'u','a',.9,.9,.06,3,2,seed=5); y=np.zeros(int(3.4*SR)); at(y,x,0,1); at(y,voice((A*2,A*3),1.6,'a','o',.05,1.1,.1,3,-2,seed=6),1.0,.8); save('hex_calling',room(y,.6,.9),.8)
save('hex_omen',room(voice((A*2,),.8,'i','u',.05,.5,.5,2,0,seed=7),.5,.5),.3)
