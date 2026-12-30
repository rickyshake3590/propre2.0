# the timers arrive before the last scripts: everything must still start
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
d=T+'/rc'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); U='http://127.0.0.1:3251/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3251','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def call(x,b=None): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=None if b is None else json.dumps(b).encode())))
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); B=call('timers',{'name':'Next','duration_seconds':60,'type':'countdown','position':'middle-center'})['id']; A=call('timers',{'name':'Three','duration_seconds':3,'type':'countdown','position':'middle-center','then_id':B})['id']
    import re
    scripts=[s for s in re.findall(r'<script src="(js/[^"]+)"',open(R+'/index.html').read())]
    for s in scripts:
        g=b.new_page(); g.set_default_timeout(4000); er=[]; g.on('pageerror',lambda e:er.append(str(e)))
        g.route('**/'+s,lambda r:(time.sleep(.6),r.continue_())); g.goto(U); g.wait_for_timeout(500); g.evaluate('selectTimer(%d)'%B); g.wait_for_timeout(400)
        n=(call('live')['timer'] or {}).get('id'); g.evaluate('selectTimer(%d)'%A); g.wait_for_timeout(400); m=(call('live')['timer'] or {}).get('id')
        ok(f'{s} arrives late: server knows the slide',(n,m)==(B,A) and not er,((n,m),er)); g.close()
finally: p.terminate()
print('fails',f)
