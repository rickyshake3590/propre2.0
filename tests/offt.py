import sys,time,json,subprocess,os,shutil,urllib.request,io
from PIL import Image
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; ps=[]
def srv(p):
    d=f'{T}/off{p}'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json')
    ps.append(subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(p),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL))
def call(p,path,b=None): return json.load(urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{p}/api/{path}',data=None if b is None else json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
A,B=3101,3102; [srv(p) for p in(A,B)]; time.sleep(.9)
lum=lambda q:Image.open(io.BytesIO(q.screenshot())).convert('L').getextrema()[1]
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1280,'height':800}); o=b.new_page(viewport={'width':1280,'height':720}); g.set_default_timeout(4000); [q.on('pageerror',lambda x:er.append(str(x))) for q in(g,o)]; g.goto(f'http://127.0.0.1:{A}/'); o.goto(f'http://127.0.0.1:{A}/output.html'); time.sleep(.6)
    g.click(".preview-card[data-id='8'] .scene"); g.evaluate("startTimer(8)"); time.sleep(.9); ok('shows',lum(o)>200)
    g.click('#output-switch'); time.sleep(.7); ok('off is fully black',lum(o)==0,lum(o)); ok('page still open',o.locator('.scene-value').count()==1); t1=o.inner_text('.scene-value'); g.screenshot(path=T+'/o1.png'); ok('says so',g.is_visible('#off-note') and 'Output off' in g.inner_text('#output-switch')); ok('slide stays chosen',g.locator('.preview-card.selected').get_attribute('data-id')=='8')
    time.sleep(1.2); ok('timer keeps running',o.inner_text('.scene-value')!=t1 and call(A,'live')['isRunning']); g.click(".preview-card[data-id='10'] .scene"); time.sleep(.8); ok('another slide stays black',lum(o)==0); g.reload(); time.sleep(.7); ok('reload remembers off',g.is_visible('#off-note') and lum(o)==0)
    g.click('#output-switch'); time.sleep(.8); ok('on brings back the chosen slide',lum(o)>200 and o.inner_text('.scene-value')=='5:00',(lum(o),o.inner_text('.scene-value'))); g.screenshot(path=T+'/o2.png'); g.click('header h1'); ok('header click keeps the slide',g.locator('#live-content .scene').is_visible())
    # two linked Macs
    box={A:None,B:None}
    def relay(n=5):
        for _ in range(n):
            for me,ot in((A,B),(B,A)):
                r=call(me,'link/exchange',{'beat':True,'status':{'connected':True,'name':'m'},**({'message':box[me]} if box[me] else {})}); box[me]=None
                if 'message' in r: box[ot]=r['message']
    code=call(A,'link/start',{})['code']; call(B,'link/join',{'code':code}); call(B,'link/live',{'on':1}); relay(); h=b.new_page(viewport={'width':900,'height':800}); h.on('pageerror',lambda x:er.append(str(x))); h.goto(f'http://127.0.0.1:{B}/'); q=b.new_page(); q.goto(f'http://127.0.0.1:{B}/output.html'); time.sleep(.5); relay()
    g.click('#output-switch'); time.sleep(.4); relay(); time.sleep(.6); relay(); ok('off goes to the other Mac',call(B,'live')['off'] is True and lum(q)==0,call(B,'live')); ok('other Mac says it too','Output off' in h.inner_text('#output-switch')); h.screenshot(path=T+'/o3.png'); g.click('#output-switch'); time.sleep(.4); relay(); time.sleep(.6); ok('on goes across too',call(B,'live')['off'] is False and lum(q)>200)
    # polish: the chosen slide's controls are in view
    call(A,'link/stop',{}) if 0 else None
    def seen(i): return g.evaluate("i=>{const a=document.getElementById('control-rows').getBoundingClientRect(),b=document.querySelector(`#control-rows .control-row[data-id=\"${i}\"]`).getBoundingClientRect();return b.top>=a.top-1&&b.bottom<=a.bottom+1}",i)
    ids=g.evaluate("topTimers().map(t=>t.id)"); bad=[]
    for i in ids: g.click(f".preview-card[data-id='{i}'] .scene"); time.sleep(.12); seen(i) or bad.append(i)
    ok('controls follow the chosen slide',not bad,bad); y=g.evaluate("document.getElementById('control-rows').scrollTop=0"); time.sleep(.5); ok('list stays where you scroll it',g.evaluate("document.getElementById('control-rows').scrollTop")==0)
    g.click('.template:has(b:text-is("Sermon + countdown"))'); g.click('#create-form button[type=submit]'); time.sleep(.5); n=g.evaluate("timers.find(t=>t.inset_id).id"); ok('new slide is scrolled to',seen(n)); g.screenshot(path=T+'/o4.png'); ok('no errors',not er,er); b.close()
finally: [p.terminate() for p in ps]
print('fails',f)
