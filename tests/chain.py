import sys,time,json,subprocess,os,shutil,threading,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; D=T+'/ch'; shutil.rmtree(D,ignore_errors=True); A,B=3191,3192; f=0; stop=[False]; ps=[]
def call(p,x,b=None,m=None):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{p}/api/{x}',data=None if b is None else json.dumps(b).encode(),method=m),timeout=3))
    except urllib.error.HTTPError as e: return json.load(e)
for p in(A,B):
    d=f'{D}/{p}'; os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); ps.append(subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(p),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL))
time.sleep(.9)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
def mk(n,s,**k): return call(A,'timers',{'name':n,'duration_seconds':s,'type':'countdown','position':'middle-center',**k})['id']
key=call(A,'remote/pair',{'code':call(A,'remote/code',{})['code'],'name':'x'})['key']; do=lambda a,i:call(A,'remote/do',{'key':key,'action':a,'id':i}); live=lambda p=A:call(p,'live'); nm=lambda p=A:(live(p)['timer'] or {}).get('name')
def until(c,s=4):
    t=time.time()
    while time.time()-t<s:
        if c(): return time.time()-t
        time.sleep(.02)
    return None
try:
    red=mk('Red',0,type='countup',colour='red'); alt=mk('AC',2,type='altar-call',colour='yellow',then_id=red); wh=mk('White',2,then_id=alt); other=mk('Other',60); hid=mk('Hidden',1,then_id=red); txt=mk('ToBlank',1,then_id=33)
    # nobody has the Mac window open
    do('show',wh); t0=time.time(); do('start',wh); a=until(lambda:nm()=='AC'); ok('white goes to altar call at 0:00',a and 1.85<time.time()-t0<2.3,(a,nm())); L=live(); ok('altar call starts by itself from the top',L['isRunning'] and L['elapsed']<.4,L['elapsed']); t1=time.time(); b=until(lambda:nm()=='Red'); ok('then red counts up',b and 1.7<b<2.2 and live()['isRunning'],b); time.sleep(1); ok('red keeps counting',live()['elapsed']>.9 and nm()=='Red'); s=call(A,'remote/state',{'key':key})['slides']; w=next(x for x in s if x['id']==wh); ok('white is ready again',w['e']==0 and not w['r'] and w['then']=='AC',w)
    do('show',other); do('start',hid); do('show',other); time.sleep(1.6); h=next(x for x in call(A,'remote/state',{'key':key})['slides'] if x['id']==hid); ok('a hidden timer never changes the screen',nm()=='Other' and not h['r'] and h['e']==1,(nm(),h))
    do('show',hid); time.sleep(.5); ok('showing an ended one stays at 0:00',nm()=='Hidden'); do('show',wh); do('start',wh); time.sleep(.6); do('pause',wh); time.sleep(2); ok('paused does not go on',nm()=='White'); do('start',wh); time.sleep(.3); do('show',other); time.sleep(2); ok('choosing another slide cancels it',nm()=='Other'); do('restart',wh)
    do('show',txt); do('start',txt); time.sleep(1.4); ok('can go to a blank slide',nm()=='Blank' and not live()['isRunning'],nm())
    ok('bad links refused',all('error' in call(A,f'timers/{wh}',{'then_id':x},'PUT') for x in(wh,9999,'x',[1])))
    call(A,'link/start',{}) ; 
    with sync_playwright() as w:
        br=w.chromium.launch(); g=br.new_page(viewport={'width':1380,'height':860}); er=[]; g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(4000); g.goto(f'http://127.0.0.1:{A}/'); g.wait_for_timeout(900)
        code=call(A,'link/status').get('code') or json.load(open(f'{D}/{A}/l.json')).get('code'); call(B,'link/join',{'code':code}); call(B,'link/live',{'on':1})
        def relay():
            box={A:None,B:None}
            while not stop[0]:
                for me,ot in((A,B),(B,A)):
                    try: r=call(me,'link/exchange',{'beat':True,'status':{'wired':True,'connected':True,'name':'m'},**({'message':box[me]} if box[me] else {})})
                    except Exception: continue
                    box[me]=None
                    if 'message' in r: box[ot]=r['message']
                time.sleep(.05)
        threading.Thread(target=relay,daemon=True).start(); g.wait_for_timeout(500); call(B,'link/fetch',{}); g.wait_for_timeout(500)
        q=lambda i:f'#preview-list .preview-card[data-id="{i}"] .scene'
        g.click(q(wh)); g.wait_for_timeout(300); g.evaluate(f'startTimer({wh})'); seen=[]; t=time.time()
        while time.time()-t<5:
            x=(nm(A),nm(B)); 
            if not seen or seen[-1]!=x: seen.append(x)
            time.sleep(.03)
        ok('with the Mac window open and a linked Mac: same order on both',[a for a,b in seen if a==b]==['White','AC','Red'],seen); ok('window follows',g.evaluate('getShownTimer().name')=='Red' and g.evaluate('selectedId')==red and g.evaluate(f'runtime[{red}].isRunning')); ok('window: white is ready again',g.evaluate(f'getElapsed({wh})')==0); a,b=live(A)['elapsed'],live(B)['elapsed']; ok('same time on both',abs(a-b)<.15,(a,b))
        ok('chip says what comes next',g.locator(f'#control-rows .control-row[data-id="{wh}"] .over-chip').inner_text()=='then AC')
        # edit form
        g.evaluate(f"setEditorTimer?.({wh})") if g.evaluate("typeof setEditorTimer==='function'") else None
        stop[0]=True; time.sleep(.3); call(A,'link/leave',{}); g.click('#tab-edit') if g.locator('#tab-edit').count() else g.get_by_role('tab',name='Edit').click(); g.click(q(wh)); g.wait_for_timeout(400); ok('edit shows the link',g.input_value('#e-at-zero')==str(alt),g.input_value('#e-at-zero')); opts=g.locator('#e-at-zero option').all_inner_texts(); ok('not itself in the list','Go to White' not in opts and 'Go to Red' in opts and opts[:2]==['Stay at 0:00','Count up in red'],opts); ok('nothing counts as changed',g.evaluate('unsavedEdits().length')==0)
        g.select_option('#e-at-zero',str(red)); g.wait_for_timeout(400); ok('says what will happen','goes to "Red", which starts by itself' in g.inner_text('#draft-note'),g.inner_text('#draft-note')); g.screenshot(path=T+'/chain1.png'); g.click('#edit-form button[type=submit]'); g.wait_for_timeout(500); W=lambda:next(x for x in call(A,'timers') if x['id']==wh); ok('saved',W()['then_id']==red and W()['count_over']==0); g.select_option('#e-at-zero','over'); g.click('#edit-form button[type=submit]'); g.wait_for_timeout(500); ok('count up in red instead',W()['then_id'] is None and W()['count_over']==1); g.select_option('#e-at-zero',str(alt)); g.click('#edit-form button[type=submit]'); g.wait_for_timeout(500)
        # create form
        g.get_by_role('tab',name='Create').click(); g.fill('#f-name','New one'); g.fill('#f-duration','05:00'); g.select_option('#f-at-zero',str(alt)); g.click('#create-form > .btn-primary'); g.wait_for_timeout(600); n=[x for x in call(A,'timers') if x['name']=='New one']; ok('create with a link',n and n[0]['then_id']==alt,n)
        # bundle: links follow to the new ids
        call(A,'timers/import',{'timers':call(A,'timers'),'mode':'add'}) if False else None
        L_=call(A,'timers'); r=g.evaluate("async l=>{for(const b of [{timers:l,replace:false},{timers:l}]){const r=await fetch('/api/timers/import',{method:'POST',body:JSON.stringify(b)});if(r.ok)return true}return false}",L_); N=call(A,'timers')[len(L_):]; k=[x for x in N if x['name']=='White']; ok('import keeps the link, to the new slide',r and k and next(x for x in N if x['id']==k[0]['then_id'])['name']=='AC',(r,k))
        call(A,f'timers/{alt}',None,'DELETE'); ok('deleting the next slide ends the link',W()['then_id'] is None); ok('no errors',not er,er); br.close()
finally: stop[0]=True; time.sleep(.2); [p.terminate() for p in ps]
print('fails',f)
