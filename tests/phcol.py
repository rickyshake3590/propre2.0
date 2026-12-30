import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/pc'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/nm_seed.json',d+'/timers.json'); U='http://127.0.0.1:3299/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400],flush=True)
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3299','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def post(x,b={}): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
TEAL,PINK='rgb(79, 208, 196)','rgb(255, 140, 196)'
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1380,'height':860}); g.goto(U); code=post('remote/code')['pairing' if False else 'code']; h=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,has_touch=True,is_mobile=True).new_page(); h.on('pageerror',lambda e:er.append(str(e))); h.goto(U+'remote.html#pair='+code); h.wait_for_timeout(1500)
    col=lambda s:h.locator(s).first.evaluate('e=>getComputedStyle(e).color'); ok('next slide in its colour',col('.slide[data-id="1"] .next span')==TEAL)
    h.click('.slide[data-id="1"] .show'); h.wait_for_timeout(600); ok('controls: "then" in its colour',col('.control-name .hl-name')==TEAL); h.screenshot(path=T+'/pc1.png'); h.click('.slide[data-id="3"] .show'); h.wait_for_timeout(600); ok('controls: which Sermon is on',h.inner_text('.control-name b')=='Sermon' and col('.control-name b')==PINK); h.screenshot(path=T+'/pc2.png')
    urllib.request.urlopen(urllib.request.Request(U+'api/timers/2',data=json.dumps({'highlight':'blue'}).encode(),method='PUT')); h.wait_for_timeout(900); ok('a new colour on the Mac shows on the phone',col('.slide[data-id="1"] .next span')=='rgb(127, 176, 255)',col('.slide[data-id="1"] .next span'))
    ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
