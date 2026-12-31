# Close big screen: the server, the button, the right-click menu, Settings, the phone, and what opens it again
import sys,json,os,shutil,subprocess,time,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/sc'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); f=0; PT=3486; U=f'http://127.0.0.1:{PT}'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
def call(p,b=None): return json.load(urllib.request.urlopen(urllib.request.Request(U+'/api/'+p,data=None if b is None else json.dumps(b).encode()),timeout=5))
json.dump({'timers':[{'id':i,'name':n,'title':n,'show_title':1,'duration_seconds':600,'type':'countdown','service_id':1,'position':'middle-center'} for i,n in((1,'One'),(2,'Two'))],'services':[{'id':1,'name':'S'}]},open(d+'/timers.json','w'))
env={**os.environ,'PROPRE_PORT':str(PT),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'}
go=lambda:subprocess.Popen(['perl',R+'/server.pl'],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
p=go(); time.sleep(.8); S={'screens':[{'id':'A','name':'Mac','builtin':True,'main':True,'mode':'','modes':[]},{'id':'B','name':'BMD HDMI','builtin':False,'main':False,'mode':'','modes':[]}],'output':'B','mirrored':False,'fps':60,'cover':False,'error':''}
shut=[False]
def beat(plug=True,**k):   # what the output window sends
    a=call('output/status',{**S,'output':'B' if plug else '','screens':S['screens'][:2 if plug else 1],'closed':shut[0],**k}); shut[0]=a['closed']; return a
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); g=b.new_page(viewport={'width':1300,'height':860}); er=[]; g.on('pageerror',lambda e:er.append(str(e))); beat(); g.goto(U); 
    def wait(n=6,plug=True):
        for _ in range(n): beat(plug); g.wait_for_timeout(300)
    wait(); word=lambda:g.inner_text('#output-switch b')
    ok('opens with the screen open',word()=='Output on' and not shut[0],word()); g.evaluate('selectTimer(1);startTimer(1)'); wait(2)
    g.click('#output-switch',button='right'); g.wait_for_timeout(100); ok('right click offers it',g.is_visible('#output-menu-close') and g.inner_text('#output-menu-close')=='Close big screen'); g.screenshot(path=T+'/sc1.png'); g.keyboard.press('Escape'); ok('Escape closes the menu',not g.is_visible('#output-menu'))
    g.click('#output-switch',button='right'); g.click('#output-menu-close'); wait(); ok('closed: button, note, window',word()=='Screen closed' and shut[0] and 'Big screen is closed' in g.inner_text('#off-note'),(word(),shut)); g.screenshot(path=T+'/sc2.png')
    ok('the timer runs on',g.evaluate('runtime[1].isRunning')); g.locator('.preview-card').nth(1).click(); wait(4); ok('a click on a slide does not open it',shut[0] and word()=='Screen closed' and g.evaluate('getShownTimer().name')=='Two')
    code=call('remote/code',{})['code']; h=b.new_page(viewport={'width':390,'height':844}); h.goto(f'{U}/remote.html#pair={code}'); h.wait_for_timeout(1200); ok('the phone says it',h.is_visible('#off') and 'closed' in h.inner_text('#off'),h.inner_text('#off'))
    p.kill(); p.wait(); p=go(); time.sleep(.8); wait(8); ok('still closed when only the server was started again',shut[0] and word()=='Screen closed',(shut,word()))
    wait(5,False); ok('cable out while closed: no Mirror by itself',not call('output')['cover'] and shut[0]); wait(5); ok('cable back: still closed',shut[0])
    g.click('#output-switch'); wait(4); ok('one press opens it',not shut[0] and word()=='Output on',(shut,word()))
    g.click('#output-switch'); wait(2); ok('Output off is still only black',word()=='Output off' and not shut[0]); g.click('#output-switch',button='right'); g.click('#output-menu-close'); wait(3); g.click('#output-switch'); wait(3); ok('closed while black: opening shows the slide',word()=='Output on' and not shut[0] and not call('live').get('off'),word())
    g.click('#output-gear'); g.click('#set-tab-screen'); wait(2); ok('in Settings',g.inner_text('#screen-close')=='Close big screen' and g.is_enabled('#screen-close')); g.screenshot(path=T+'/sc3.png'); g.click('#screen-close'); wait(3); ok('closed from Settings',shut[0] and g.inner_text('#screen-close')=='Open big screen'); g.click('#out-test'); wait(3); ok('the test pattern opens it, to be seen',not shut[0]); g.click('#out-test'); wait(1); g.click('#out-close')
    try: g.wait_for_function("typeof Commands==='undefined'||Commands?.state?.().titles.screen==='Close Big Screen'",timeout=6000)
    except Exception: pass
    ok('the menu bar has it',g.evaluate("Commands?.state?.().titles.screen")=='Close Big Screen' if g.evaluate("typeof Commands!=='undefined'") else True)
    wait(5,False); g.click('#output-switch',button='right'); ok('nothing to close without a big screen',g.is_disabled('#output-menu-close')); ok('no errors',not er,er)
finally: p.kill()
print('fails',f)
