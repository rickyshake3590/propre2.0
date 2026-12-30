import sys,time,json,subprocess,os,shutil,io
from playwright.sync_api import sync_playwright
from PIL import Image
import numpy as np
R,T=sys.argv[1:3]; d=T+'/sz'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); U='http://127.0.0.1:3120/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3120','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8); f=0
def m(l):
    a=np.array(Image.open(io.BytesIO(l.screenshot())).convert('L')).astype(int); H,W=a.shape; y,x=np.where(a>110); return [round(v,2) for v in ((y.max()+1-y.min())/H*100,(W-x.max()-1)/W*100,(H-y.max()-1)/H*100)]
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); g=b.new_page(viewport={'width':1400,'height':860},device_scale_factor=3); o=b.new_page(viewport={'width':1920,'height':1080}); g.goto(U); o.goto(U+'output.html'); time.sleep(1); i=g.evaluate("timers.find(t=>t.name=='3mof').id"); g.evaluate(f"selectTimer({i})")
    for e,l in ((0,'3:00'),(4,'2:56')):
        g.evaluate(f"runtime[{i}].elapsedBase={e};runtime[{i}].isPaused=true;renderAll()"); g.wait_for_timeout(1300); q=m(o.locator('body')); print(l,'output: digits, right, bottom %',q,'preview',m(g.locator('#live-content .scene')))
        if e: f=not(abs(q[0]-13.27)<.25 and abs(q[1]-1.8)<.25 and abs(q[2]-3)<.25)
    o.screenshot(path=T+'/sz.png'); b.close()
finally: p.terminate()
print('template 13.27 1.80 3.00; fails',int(f))
