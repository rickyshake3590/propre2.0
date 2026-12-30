import sys,time,json,subprocess,os,shutil,threading,io,urllib.request
from playwright.sync_api import sync_playwright
from PIL import Image
R,T=sys.argv[1:3]; D=T+'/fd'; shutil.rmtree(D,ignore_errors=True); A,B=3201,3202; f=0; stop=[False]; ps={}
def call(p,x,b=None,m=None):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{p}/api/{x}',data=None if b is None else json.dumps(b).encode(),method=m),timeout=3))
    except urllib.error.HTTPError as e: return json.load(e)
def srv(p): d=f'{D}/{p}'; ps[p]=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(p),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL)
for p in(A,B): os.makedirs(f'{D}/{p}'); shutil.copy(T+'/timers.before.json',f'{D}/{p}/timers.json'); srv(p)
time.sleep(.9)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
mk=lambda n,s,**k: call(A,'timers',{'name':n,'title':'','show_title':False,'duration_seconds':s,'type':'countdown','position':'middle-center',**k})['id']
def peak(pg,sel=None):
    im=Image.open(io.BytesIO((pg.locator(sel) if sel else pg).screenshot())).convert('L'); return im.getextrema()[1]
def watch(pg,sel,s):
    t=time.time(); r=[]
    while time.time()-t<s: r.append(peak(pg,sel))
    return r
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1380,'height':860}); o=b.new_page(viewport={'width':640,'height':360}); [x.on('pageerror',lambda e:er.append(str(e))) for x in(g,o)]
    a1=mk('One',300); a2=mk('Two',300); c=mk('Three',600,colour='yellow'); g.goto(f'http://127.0.0.1:{A}/'); o.goto(f'http://127.0.0.1:{A}/output.html'); g.wait_for_timeout(800); q=lambda i:f'#preview-list .preview-card[data-id="{i}"] .scene'
    # setting
    g.click('#output-gear'); g.wait_for_timeout(300); ok('starts at 0.5 s',g.inner_text('#fade-value')=='0.5 s' and call(A,'live')['fade']==.5); g.evaluate("()=>{const e=document.querySelector('#fade-bar');e.value=2;e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}))}"); g.wait_for_timeout(500); ok('changed and saved',g.inner_text('#fade-value')=='2.0 s' and call(A,'live')['fade']==2 and json.load(open(f'{D}/{A}/fade.json'))['seconds']==2 and o.evaluate('Fade.seconds')==2); g.locator('#fade-section').scroll_into_view_if_needed(); g.screenshot(path=T+'/f0.png'); ok('silly times refused',all('error' in call(A,'fade',{'seconds':x}) for x in(-1,6,'x',None,[1]))); g.keyboard.press('Escape')
    # never through black: two slides with the same digits
    g.click(q(a1)); g.wait_for_timeout(2400); full=peak(o); g.click(q(a2)); r=watch(o,None,2.3); ok('big screen never dims between slides',full>220 and min(r)>=full-3 and len(r)>12,(full,min(r),len(r))); ok('one slide left after it',o.evaluate('layers.length')==1 and o.locator('.scene').count()==1)
    g.click(q(a1)); r=watch(g,'#live-stage',2.3); ok('live box never dims either',min(r)>=max(r)-3 and len(r)>8,(min(r),max(r),len(r))); ok('live box is clean after it',g.locator('.live-layer').count()==1)
    # halfway both are there
    g.click(q(c)); o.wait_for_timeout(1050); m=o.evaluate("[...document.querySelectorAll('.scene')].map(e=>[e.querySelector('.scene-value').textContent,+getComputedStyle(e).opacity])"); ok('halfway: new one half in, old one solid under it',len(m)==2 and m[0][0]=='10:00' and .25<m[0][1]<.8 and m[1]==['5:00',1],m); o.screenshot(path=T+'/f1.png'); g.locator('#live-stage').screenshot(path=T+'/f2.png')
    # quick clicks
    for i in(a1,c,a2,8,10,a1,c,a2,a1,c): g.click(q(i)); g.wait_for_timeout(90)
    n=o.evaluate('layers.length'); g.wait_for_timeout(2500); ok('many quick clicks: ends on the last',o.locator('.scene-value').all_inner_texts()==['10:00'] and g.locator('#live-stage .scene-value').all_inner_texts()==['10:00'] and n<=8,(n,o.locator('.scene-value').all_inner_texts()))
    # the old slide keeps counting while it goes
    g.click(q(a1)); g.evaluate(f'startTimer({a1})'); g.wait_for_timeout(2300); g.click(q(c)); o.wait_for_timeout(250); x=o.evaluate("document.querySelectorAll('.scene-value')[1].textContent"); o.wait_for_timeout(1300); y=o.evaluate("(document.querySelectorAll('.scene-value')[1]||{}).textContent"); ok('old slide keeps counting while it fades',y and x!=y,(x,y)); g.wait_for_timeout(700)
    # change of look on the same slide, blank, off
    g.click('#tab-edit'); g.select_option('#edit-pick',str(c)); g.click('#edit-form button[title="Red"], #edit-form [aria-label="Red"]') if g.locator('#edit-form [title="Red"], #edit-form [aria-label="Red"]').count() else g.evaluate("setColourField('e-colour','e-colour-picker','red')"); g.click('#edit-form button[type=submit]'); o.wait_for_timeout(900); ok('a new colour fades too',o.locator('.scene').count()==2); o.wait_for_timeout(1900); g.click(q(33)); o.wait_for_timeout(1000); v=peak(o); o.wait_for_timeout(1500); ok('blank slide: fades out to nothing',20<v<250 and peak(o)==0,(v,peak(o))); g.click(q(c)); g.wait_for_timeout(2400); g.click('#output-switch'); o.wait_for_timeout(2500); ok('output off: black',peak(o)==0); L=g.locator('.live-tag:visible').count(); ok('output off: nothing says LIVE',L==0,L); g.click('#output-switch'); o.wait_for_timeout(2400)
    # live and playing
    g.evaluate(f'startTimer({a2})'); g.evaluate('startTimer(10)'); g.wait_for_timeout(400); info=g.evaluate("""()=>{const v=(q)=>[...document.querySelectorAll(q)].filter(e=>e.offsetWidth);const col=e=>getComputedStyle(e).borderTopColor;return {live:v('#preview-list .preview-card.selected').map(e=>e.dataset.id),row:v('#control-rows .control-row.selected').map(e=>e.dataset.id),tags:document.querySelectorAll('.live-tag').length,dots:v('#preview-list .run-dot').map(e=>+e.closest('.preview-card').dataset.id).sort(),rowdots:[...document.querySelectorAll('#control-rows .row-state span')].filter(e=>getComputedStyle(e).backgroundColor==='rgb(21, 128, 61)').length,run:timers.filter(t=>runtime[t.id].isRunning).map(t=>t.id).sort(),orange:v('.preview-card').filter(e=>col(e)==='rgb(255, 178, 36)').length,green:v('.preview-card,.control-row,.control-group').filter(e=>col(e)==='rgb(69, 212, 131)').length}}"""); ok('one orange outline in both lists, no LIVE tag',info['tags']==0 and info['live']==[str(c)]==info['row'] and info['orange']==1,info); ok('dots on exactly the running ones, no green outlines',info['dots']==info['run'] and len(info['run'])==3 and info['rowdots']==3 and info['green']==0,info); g.screenshot(path=T+'/f3.png')
    # cut
    call(A,'fade',{'seconds':0}); g.wait_for_timeout(500); g.click(q(8)); o.wait_for_timeout(250); ok('0 is a cut',o.locator('.scene').count()==1 and o.inner_text('.scene-value').startswith('40')); 
    # linked Macs share it
    code=call(A,'link/start',{})['code']; call(B,'link/join',{'code':code}); call(B,'link/live',{'on':1})
    def relay():
        box={A:None,B:None}
        while not stop[0]:
            for me,ot in((A,B),(B,A)):
                try: r=call(me,'link/exchange',{'beat':True,'status':{'wired':True,'connected':True,'name':'m'},**({'message':box[me]} if box[me] else {})})
                except Exception: continue
                box[me]=None
                if 'message' in r: box[ot]=r['message']
            time.sleep(.05)
    th=threading.Thread(target=relay); th.start(); time.sleep(.6); s0=call(B,'live')['fade']; call(A,'fade',{'seconds':1.5}); time.sleep(.5); ok('other Mac takes it',s0==0 and call(B,'live')['fade']==1.5,(s0,call(B,'live')['fade']));  g.click('#output-gear'); g.wait_for_timeout(700); ok('slider follows',g.input_value('#fade-bar')=='1.5'); stop[0]=True; th.join(); ps[B].terminate(); ps[B].wait(); srv(B); time.sleep(.8); ok('kept after a restart',call(B,'live')['fade']==1.5); ok('no errors',not er,er); b.close()
finally: stop[0]=True; time.sleep(.2); [p.terminate() for p in ps.values()]
print('fails',f)
