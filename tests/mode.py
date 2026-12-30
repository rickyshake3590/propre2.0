import sys,time,threading,json,urllib.request; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300],flush=True)
P=Pair(R,T+'/d8',3450,[mk(i,f'S{i}') for i in range(1,5)],[{'id':1,'name':'S'}],[]); A=P.a; A.call('link/leave',{}); P.b.call('link/leave',{}); time.sleep(.4)
LAP={'id':'AAAA-1','name':'Laptop','builtin':True,'main':True,'mode':'1800x1169@120.00','modes':['1800x1169@120.00']}; HD={'id':'BBBB-2','name':'BMD HDMI','builtin':False,'main':False,'mode':'1920x1080@60.00','modes':['1920x1080@60.00']}
st={'hd':False,'cover':False,'go':True,'pause':False}
def helper():
    while st['go']:
        if not st['pause']:
            try: st['cover']=A.call('output/status',{'screens':[LAP]+([HD] if st['hd'] else []),'output':HD['id'] if st['hd'] else '','mirrored':False,'fps':60,'error':'','cover':st['cover']})['cover']
            except Exception: pass
        time.sleep(.25)
threading.Thread(target=helper,daemon=True).start()
try:
  with sync_playwright() as w:
    br=w.chromium.launch(); er=[]
    def page():
        g=br.new_context(viewport={'width':1300,'height':860}).new_page(); g.set_default_timeout(3000); g.on('pageerror',lambda e:er.append(str(e))); g.goto(f'http://127.0.0.1:{A.p}/'); time.sleep(1); return g
    g=page(); K=g.keyboard.press; z=time.sleep; shown=lambda:g.evaluate("(getShownTimer()||{}).name"); mode=lambda:g.evaluate("document.querySelector('#out-modes [aria-pressed=true]').dataset.mode"); card=lambda n:g.locator('.preview-card',has_text=n).first
    z(4); ok('no display: Mirror by itself, but the dashboard stays until a slide is shown',mode()=='mirror' and not st['cover'],(mode(),st)); ok('says so','This Mac becomes the screen' in g.inner_text('#screen-alert')); g.screenshot(path=T+'/m1.png')
    g.click('#f-name'); A.call('live',{}) if False else None
    card('S1').click(); z(.8); ok('first slide: fills this Mac',st['cover'] and g.evaluate('Cover.on()')); z(1.2); ok('no warning under it',not g.is_visible('#screen-alert'),g.inner_text('#screen-alert'))
    K('ArrowRight'); z(.2); ok('arrow',shown()=='S2'); K('PageDown'); z(.2); ok('clicker',shown()=='S3'); K('Space'); z(.3); ok('Space',g.evaluate('runtime[3].isRunning')); n=len(A.call('timers')); [K(x) for x in('Meta+d','Backspace','Meta+n','Meta+t','Tab','Enter')]; z(.5); ok('other keys do nothing',len(A.call('timers'))==n and st['cover'] and not g.is_visible('#app-modal') and shown()=='S3')
    K('Escape'); z(.7); ok('Esc: off, timer goes on',not st['cover'] and g.evaluate('runtime[3].isRunning') and g.evaluate('outputOff')==False); card('S4').click(); z(.8); ok('stays off for the next slide',not st['cover']); g.locator('#toast button').click() if g.is_visible('#toast button') else ok('toast button',False); z(.7); ok('Mirror again',st['cover'])
    A.call('output/cover',{'on':False}); z(2.4); ok('X (told by the window): page knows',not g.evaluate('Cover.on()') and mode()=='extend',mode()); K('Meta+Shift+m'); z(.7); ok('shortcut on',st['cover']); g.evaluate("askConfirm('x').then(()=>{});1"); z(.7); ok('a question uncovers',not st['cover'] and g.is_visible('#app-modal')); K('Escape'); z(.3)
    g.click('#output-gear'); g.click('#set-tab-screen'); z(.7); g.screenshot(path=T+'/m2.png'); g.click('[data-mode=mirror]'); z(.8); ok('Settings: Mirror',st['cover'] and not g.is_visible('#output-panel')); K('Escape'); z(.6); g.click('#output-gear'); z(.7); g.select_option('#out-screen','AAAA-1'); z(.8); ok('Settings: laptop in the list',st['cover']); ok('no 15 s trial',A.call('output')['trial'] is None and A.call('output')['settings']['screen']==''); K('Escape'); z(.6)
    st['hd']=True; z(1.6); K('Meta+Shift+m'); z(.7); ok('with a big screen too: both',st['cover']); z(1.2); ok('chosen by hand: stays',st['cover']); st['hd']=False; z(1.6); ok('cable out: warned, nothing jumps',st['cover'] and 'disconnected' in g.inner_text('#screen-alert'),g.inner_text('#screen-alert')); K('Escape'); z(.6); card('S1').click(); z(1); ok('cable out in Extend: dashboard is never covered',not st['cover'])
    # opened again, without a display; a slide is on already (after a crash, or from the linked Mac)
    g.close(); g=page(); K=g.keyboard.press; z(4.5); ok('slide already on: fills by itself',st['cover']); st['hd']=True; z(2); ok('big screen plugged in: this Mac is the dashboard again',not st['cover'] and g.evaluate('Cover.on()')==False)
    st['hd']=False; g.close(); g=page(); K=g.keyboard.press; card=lambda n:g.locator('.preview-card',has_text=n).first; g.click('#f-name'); z(4.5); ok('not while somebody types',not st['cover'] and g.evaluate('document.activeElement.id')=='f-name'); g.click('#output-gear'); g.click('#set-tab-screen'); z(.3); g.click('[data-mode=extend]'); K('Escape'); z(.3); card('S2').click(); z(1.5); ok('Extend chosen: off for good',not st['cover'])
    g.close(); st['hd']=True; g=page(); g.locator('.preview-card',has_text='S3').first.click(); z(4); ok('normal, with a big screen: never',not st['cover'] and g.evaluate("document.querySelector('#out-modes [aria-pressed=true]').dataset.mode")=='extend' and not g.is_visible('#screen-alert')); ok('no errors',not er and not P.err,(er,P.err))
finally: st['go']=False; time.sleep(.4); P.stop()
print('fails',f)
