# 합성 허밍 생성: E장조, 템포 92, 4/4, 첫 소리 0.8초. 코드 E C#m A B 위의 코드톤 멜로디. numpy 필요.
import numpy as np, wave
sr=22050; bpm=92; bt=60/bpm
notes=[[71,68,64,68],[76,73,68,73],[69,73,76,73],[71,66,71,75]]
def tone(m,d):
    f=440*2**((m-69)/12); n=int(d*sr); t=np.arange(n)/sr
    env=np.minimum(1,np.minimum(t/0.04,(d-t)/0.05))
    v=np.sin(2*np.pi*(f*t+0.4*np.sin(2*np.pi*5*t)/5*0.5))+0.3*np.sin(4*np.pi*f*t)+0.15*np.sin(6*np.pi*f*t)
    return 0.4*env*v
out=[np.zeros(int(0.8*sr))]
for bar in notes:
    for m in bar:
        out.append(tone(m,bt*0.92)); out.append(np.zeros(int(bt*0.08*sr)))
a=np.concatenate(out); a=a+0.003*np.random.randn(len(a))
w=wave.open('hum.wav','wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
w.writeframes((a*30000).astype(np.int16).tobytes()); w.close()
print('hum.wav 생성', round(len(a)/sr,1), '초')
