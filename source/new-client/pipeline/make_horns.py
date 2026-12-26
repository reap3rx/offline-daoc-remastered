"""The Banneret's warhorn (claude, 25 Dec 2026): five calls, made from nothing but sines. A natural horn has only the notes of
its own harmonic series, so the calls are built from those (Bb: 3 4 5 6 8). Two horns a little out with each other, brass that
brightens as it is blown harder, breath at the lip, a hillside giving it back."""
import numpy as np, wave, sys
SR=44100; rng=np.random.default_rng(7)
def note(f,dur,loud,bright=1.0,att=0.045,rel=0.16,vib=0.0,scoop=0.06):
    n=int((dur+rel)*SR); t=np.arange(n)/SR
    env=np.minimum(1,(t/att))**0.8*np.where(t>dur,np.exp(-(t-dur)/(rel/4)),1.0)
    env*=0.82+0.18*np.minimum(1,t/max(dur*0.6,.01))
    pitch=f*(1-scoop*np.exp(-t/0.028))*(1+vib*0.006*np.sin(2*np.pi*5.3*t)*np.clip((t-.25)/.3,0,1))
    out=np.zeros(n)
    for det,g in((0.9975,.55),(1.0031,.5)):
        ph=2*np.pi*np.cumsum(pitch*det)/SR+rng.uniform(0,6)
        for k in range(1,26):
            if k*f>9000: break
            form=1.0/(1+((k*f-700)/650)**2)+0.35/(1+((k*f-1500)/700)**2)+0.12   # the bell's own colour
            b=np.power(np.clip(env,1e-4,1),0.55*(k-1)/bright)                    # upper partials only when it is blown hard
            out+=g*form*k**-0.55*b*np.sin(k*ph+0.2*k)
    br=rng.standard_normal(n); br=np.convolve(br,np.ones(9)/9,'same')*env*0.05*(1+4*np.exp(-t/0.03))
    # a little growl at the edge
    out*=1+0.05*np.sin(2*np.pi*31*t+rng.uniform(0,6))*env
    return loud*(out+br)*env
def call(notes,tail,name,peak):
    end=max(s+d for s,_,d,*_ in notes)+tail; x=np.zeros(int(end*SR)+SR)
    for s,f,d,l,kw in notes:
        q=note(f,d,l,**kw); i=int(s*SR); x[i:i+len(q)]+=q
    x=np.tanh(x*0.55)
    m=int(1.6*SR); t=np.arange(m)/SR
    ir=rng.standard_normal(m)*np.exp(-t/0.33); ir=np.convolve(ir,np.ones(14)/14,'same'); ir[:int(.018*SR)]=0; ir/=np.sqrt((ir**2).sum())
    N=len(x)+m; F=np.fft.rfft; wet=np.fft.irfft(F(x,N)*F(ir,N),N)[:len(x)]
    e=np.zeros_like(x); d=int(.31*SR); e[d:]=x[:-d]*.13; e=np.convolve(e,np.ones(22)/22,'same')   # off the hill
    y=x+0.23*wet+e; y=y[:int(end*SR)]; f=int(.35*SR); y[-f:]*=np.linspace(1,0,f)**1.5
    y*=peak/np.abs(y).max()
    with wave.open(f'{sys.argv[1]}/{name}.wav','wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((y*32767).astype('<i2').tobytes())
    print(name,round(len(y)/SR,2),'s rms',round(float(np.sqrt((y**2).mean())),3))
B=58.27; h=lambda k:B*k
S=dict(bright=1.3); L=dict(bright=1.0,vib=1,att=.09,rel=.3); G=dict(bright=.55,vib=1,att=.11,rel=.35,scoop=.03)
call([(0,h(6),.10,.8,S),(.15,h(8),.10,.9,S),(.30,h(12),.55,1.0,dict(bright=1.4,vib=1,rel=.25))],.9,'horn_volley',.8)
call([(0,h(3),.55,1.0,L),(.02,h(6),.5,.35,L),(.62,h(4),1.0,1.1,L),(.64,h(8),.95,.4,L)],1.0,'horn_wall',.85)
call([(0,h(8),.36,.7,G),(.40,h(10),.36,.7,G),(.80,h(12),.95,.75,G)],1.1,'horn_chaplain',.6)
call([(0,h(8),.09,.9,S),(.14,h(8),.09,.9,S),(.28,h(8),.13,1,S),(.45,h(12),.16,1,S),(.64,h(16),.8,1.05,dict(bright=1.6,vib=1,rel=.28))],.9,'horn_vanguard',.85)
call([(0,h(6),.16,.8,L|{'att':.04}),(.2,h(9),.7,.9,L)],.9,'horn_decree',.7)
