import sys,time,json,subprocess,os,shutil,urllib.request,threading
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; D=T+'/s2'; shutil.rmtree(D,ignore_errors=True); A,B=3323,3324; P=(A,B); go=True
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
def call(p,x,b=None,m=None):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{p}/api/{x}',data=None if b is None else json.dumps(b).encode(),method=m),timeout=3))
    except urllib.error.HTTPError as e: return json.load(e)
def srv(p):
    d=f'{D}/{p}'; os.makedirs(d); open(d+'/timers.json','w').write('{"timers":[]}'); return subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(p),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL)
ps=[srv(p) for p in P]; time.sleep(1); box={A:None,B:None}
def relay():
    while go:
        for me,ot in((A,B),(B,A)):
            try:
                r=call(me,'link/exchange',{'beat':True,'status':{'connected':True,'wired':True,'name':'Mac B' if me==A else 'Mac A'},**({'message':box[me]} if box[me] else {})}); box[me]=None
                if 'message' in r: box[ot]=r['message']
            except Exception as e: print('relay',e)
        time.sleep(.05)
mk=lambda p,n,s=None,l=600:call(p,'timers',{'name':n,'duration_seconds':l,'type':'countdown','position':'middle-center','service_id':s})['id']
S=lambda p:call(p,'session',{}); tabs=lambda p:[s['name'] for s in S(p)['services']]
def slides(p,tab): r=S(p); i=[s['id'] for s in r['services'] if s['name']==tab]; return sorted(t['name'] for t in r['timers'] if i and t['service_id']==i[0])
name=lambda p:(call(p,'live')['timer'] or {}).get('name'); lk=lambda p:S(p)['link']
try:
  with sync_playwright() as w:
    a1=mk(A,'Sermon'); call(A,'services',{'action':'rename','id':1,'name':'Sunday'}); y=call(A,'services',{'action':'add','name':'Youth'})['id']; mk(A,'Games',y); mk(A,'Talk',y)
    mk(B,'own1'); call(B,'services',{'action':'rename','id':1,'name':'Rehearsal'}); mk(B,'own2')
    code=call(A,'link/start',{})['code']; call(B,'link/join',{'code':code}); call(B,'link/live',{'on':1}); threading.Thread(target=relay,daemon=True).start(); time.sleep(1)
    ok('linking copies nothing',tabs(B)==['Rehearsal'] and tabs(A)==['Sunday','Youth'] and lk(A)['differ'] and lk(B)['differ'])
    b=w.chromium.launch(); er=[]; pg={}
    for p in P: pg[p]=b.new_page(viewport={'width':1380,'height':900}); pg[p].on('pageerror',lambda e:er.append(str(e))); pg[p].set_default_timeout(4000); pg[p].goto(f'http://127.0.0.1:{p}/')
    a,c=pg[A],pg[B]; a.wait_for_timeout(900); ok('header offers Sync','Unsynced' in a.inner_text('#link-chip')); a.click('#link-chip'); a.wait_for_timeout(200); a.screenshot(path=T+'/y0.png'); a.locator('#modal-actions .btn',has_text='Send mine').click(); a.wait_for_timeout(200); ok('all: says what goes away','Rehearsal will be removed' in a.inner_text('#pick-all-note'),a.inner_text('#pick-all-note')); a.click('#pick-some'); a.check('.group-line:has-text("Youth") .pick-tab'); a.screenshot(path=T+'/y1.png'); a.click('#pick-ok'); a.wait_for_timeout(900)
    ok('only that tab was sent',tabs(B)==['Rehearsal','Youth'] and slides(B,'Youth')==['Games','Talk'] and slides(B,'Rehearsal')==['own1','own2'],(tabs(B),slides(B,'Youth'))); ok('and it says so','Sent to' in a.inner_text('#link-note'),a.inner_text('#link-note')); ok('this Mac unchanged',tabs(A)==['Sunday','Youth']); a.evaluate('SettingsPanel.close()')
    # shared slide: followed
    a.click('.service-tab:has-text("Youth")'); a.locator('.preview-card:has-text("Talk") .scene').click(); a.wait_for_timeout(200); ok('shared slide: no question',not a.is_visible('#app-modal')); a.wait_for_timeout(500); ok('other Mac follows it',name(A)=='Talk' and name(B)=='Talk',(name(A),name(B))); tk=[t['id'] for t in call(A,'timers') if t['name']=='Talk'][0]; a.evaluate(f'startTimer({tk})'); a.wait_for_timeout(700); ok('and its time',call(B,'live')['isRunning'] and abs(call(A,'live')['elapsed']-call(B,'live')['elapsed'])<.15,(call(A,'live')['elapsed'],call(B,'live')['elapsed']))
    ok('standby page shows it too',c.evaluate('(getShownTimer()||{}).name')=='Talk')
    # own slide: asks
    a.click('.service-tab:has-text("Sunday")'); a.locator('.preview-card:has-text("Sermon") .scene').click(); a.wait_for_timeout(300); ok('own slide: asks first','not on Mac B' in a.inner_text('#modal-message') and name(A)=='Talk',a.inner_text('#modal-message')); a.screenshot(path=T+'/y2.png'); a.locator('#modal-actions button').first.click(); a.wait_for_timeout(400); ok('Cancel: nothing changes',name(A)=='Talk'); a.locator('.preview-card:has-text("Sermon") .scene').click(); a.locator('#modal-actions button').last.click(); a.wait_for_timeout(800); ok('yes: here only, other Mac does nothing',name(A)=='Sermon' and name(B)=='Talk' and call(B,'live')['isRunning'],(name(A),name(B)))
    a.locator('.preview-card:has-text("Sermon") .scene').click(); a.wait_for_timeout(200); ok('already live: not asked again',not a.is_visible('#app-modal'))
    # phone asks too
    k=call(A,'remote/pair',{'code':call(A,'remote/code',{})['code'],'name':'x'})['key']; h=b.new_context(**w.devices['iPhone 13']).new_page(); h.on('pageerror',lambda e:er.append('phone '+str(e))); h.goto(f'http://127.0.0.1:{A}/remote.html#key={k}'); h.wait_for_timeout(900); h.locator('#services button').nth(1).tap(); h.locator('.slide:has-text("Games") .show').tap(); h.wait_for_timeout(300); ok('phone: the slides differ, so it asks once',h.is_visible('#ask')); h.locator('#ask-yes').tap(); h.wait_for_timeout(800); ok('phone: shared slide goes to both',name(A)==name(B)=='Games',(name(A),name(B))); h.locator('#services button').nth(0).tap(); h.locator('.slide:has-text("Sermon") .show').tap(); h.wait_for_timeout(500); ok('phone: asks first',h.is_visible('#ask') and name(A)=='Games'); h.screenshot(path=T+'/y3.png'); h.locator('#ask-yes').tap(); h.wait_for_timeout(700); ok('phone: yes',name(A)=='Sermon' and name(B)=='Games',(name(A),name(B)))
    # edits never travel by themselves
    call(A,f'timers/{tk}',{'name':'Talk 2','duration_seconds':900},'PUT'); mk(A,'Extra',y); time.sleep(.8); ok('an edit stays on its own Mac',slides(B,'Youth')==['Games','Talk'],slides(B,'Youth'))
    c.wait_for_timeout(300); c.click('#link-chip'); c.wait_for_timeout(200); c.locator('#modal-actions .btn',has_text='Get theirs').click(); c.click('#pick-some'); c.check('.group-line:has-text("Youth") .pick-tab'); c.click('#pick-ok'); c.wait_for_timeout(700); ok('Get replaces that tab only',slides(B,'Youth')==['Extra','Games','Talk 2'] and slides(B,'Rehearsal')==['own1','own2'],(slides(B,'Youth'),c.inner_text('#link-note'))); ok('replaced tab was backed up',any('before-link' in x for x in os.listdir(f'{D}/{B}')))
    # both live, the other one shows a slide from the tab that is sent
    call(B,'link/live',{'on':1}); time.sleep(.4); c.evaluate('SettingsPanel.close()'); c.wait_for_timeout(200); c.click('.service-tab:has-text("Youth")'); c.locator('.preview-card:has-text("Extra") .scene').click(); time.sleep(.6); call(A,'link/send',{'tabs':[y]}); time.sleep(.6); ok('a live slide is never pulled away',lk(A)['push']=='done' and name(B)=='Extra',(lk(A)['push'],name(B)))
    call(B,'link/live',{'on':0}); time.sleep(.3)
    call(A,'services',{'action':'colour','id':y,'colour':'teal'}); [call(A,'services',{'action':'group','id':y,'group':n,'colour':q}) for n,q in(('One','blue'),('Two','pink'),('Three','olive'),('Four','teal'))]; time.sleep(.5); ok('colours wait for Sync too',not any(s['colour'] or s['groups'] for s in S(B)['services']))
    c.wait_for_timeout(200); c.click('#link-chip'); c.locator('#modal-actions .btn',has_text='Get theirs').click(); c.wait_for_timeout(150); c.click('#pick-ok'); c.wait_for_timeout(900); ok('all tabs: both the same and in step',tabs(A)==tabs(B) and not lk(A)['differ'] and not lk(B)['differ'],(tabs(B),lk(B))); ok('no more Sync button','Unsynced' not in c.inner_text('#link-chip'),c.inner_text('#link-chip'))
    ok('Sync brings the colours',S(A)['services']==S(B)['services'] and any(s['colour']=='teal' and len(s['groups'])==4 for s in S(B)['services']),S(B)['services'])
    s=mk(A,'New'); time.sleep(.5); ok('after an edit: Sync again, B unchanged',lk(B)['news']=='theirs' and lk(A)['news']=='mine' and 'New' not in [t['name'] for t in call(B,'timers')],lk(B)); a.wait_for_timeout(300); a.click('.service-tab:has-text("Youth")'); a.locator('.preview-card:has-text("Games") .scene').click(); a.wait_for_timeout(700); ok('B is unlinked: not touched',name(A)=='Games' and name(B)=='Extra',(name(A),name(B)))
    call(A,'link/live',{'on':0}); call(B,'link/live',{'on':1}); time.sleep(.5); c.evaluate('SettingsPanel.close()'); c.click('.service-tab:has-text("Youth")'); c.locator('.preview-card:has-text("Talk 2") .scene').click(); c.wait_for_timeout(700); ok('takeover: the backup goes on alone',name(B)=='Talk 2' and name(A)=='Games',(name(A),name(B))); ok('no errors',not er,er); b.close()
finally: go=False; time.sleep(.2); [p.terminate() for p in ps]
print('fails',f)
