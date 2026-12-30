import sys,time,json,subprocess,os,shutil,io,urllib.request
from playwright.sync_api import sync_playwright
from PIL import Image,ImageChops
R,T=sys.argv[1:3]; d=T+'/sm'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); f=0; U='http://127.0.0.1:3119/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3119','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
def pic(l): return Image.open(io.BytesIO(l.screenshot())).convert('RGB').resize((480,270),Image.LANCZOS)
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1400,'height':860},device_scale_factor=3); g.on('pageerror',lambda x:er.append(str(x))); g.set_default_timeout(4000); o=b.new_page(viewport={'width':1920,'height':1080}); g.goto(U); o.goto(U+'output.html'); time.sleep(1)
    h0=g.evaluate("document.getElementById('live-output-box').offsetHeight"); g.screenshot(path=T+'/s0.png')
    for x in ('Message','Sermon + countdown'):
        g.locator('.template-list button, #pane-create button',has_text=x).first.click(); g.wait_for_timeout(200)
        if x=='Message': g.fill('#f-text','Please silence your phones\nThank you')
        g.click('#create-form button[type=submit]'); g.wait_for_timeout(600)
    for i,n in g.evaluate("topTimers().map(t=>[t.id,t.name])"):
        g.evaluate(f"selectTimer({i});if(runtime[{i}].isRunning)pauseTimer({i})"); g.wait_for_timeout(1300); a=pic(g.locator('#live-stage')); q=pic(o.locator('body')); df=ImageChops.difference(a,q).convert('L'); h=df.histogram(); big=sum(h[70:])/(480*270)*100
        ok(f'{n}: preview = output ({big:.2f}% differs)',big<(3 if "phones" in n else 1.5)); a.save(f'{T}/s_{i}a.png'); q.save(f'{T}/s_{i}b.png')
    ok('box height does not jump',g.evaluate("document.getElementById('live-output-box').offsetHeight")==h0)
    for W,H in ((1800,1100),(1400,860),(1280,800),(1000,700),(800,560)):
        g.set_viewport_size({'width':W,'height':H}); g.wait_for_timeout(300)
        r=g.evaluate("""()=>{const v=q=>[...document.querySelectorAll(q)].filter(e=>e.offsetWidth);const s=v('.scene');return {n:s.length,round:s.concat(v('.preview-card'),v('#live-stage')).filter(e=>getComputedStyle(e).borderTopLeftRadius!=='0px').length,shape:s.filter(e=>Math.abs(e.offsetWidth/e.offsetHeight-16/9)>.03).length,wide:document.documentElement.scrollWidth>innerWidth,live:document.getElementById('live-stage').offsetWidth}}"""); ok(f'{W}: sharp, 16:9, fits; live {r["live"]} wide',r['n']>5 and not r['round'] and not r['shape'] and not r['wide'],r)
        g.screenshot(path=f'{T}/s{W}.png')
    ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
