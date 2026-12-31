# What people try by habit: every one of these has to do what they expect
import sys,time,os; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
sl=[mk(1,'Welcome'),mk(2,'Sermon',inset_id=3),mk(3,'Small',duration_seconds=300),mk(4,'Altar'),mk(5,'Closing')]
P=Pair(R,T+'/d4',3370,sl,[{'id':1,'name':'S'}],[]); A=P.a; A.call('link/leave',{}); P.b.call('link/leave',{}); time.sleep(.4)
try:
  with sync_playwright() as w:
    br=w.chromium.launch(); g=br.new_context(viewport={'width':1300,'height':900}).new_page(); er=[]; g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(3000); g.route('**/api/output*',lambda r:r.abort())
    g.add_init_script("window.sent=[];window.webkit={messageHandlers:{setup:{postMessage(m){sent.push(m);return Promise.resolve(m.action==='status'?{installed:true,network:'ok',fresh:false}:null)}}}}")
    g.goto(f'http://127.0.0.1:{A.p}/'); time.sleep(1.5); K=g.keyboard.press; z=lambda s=.5:time.sleep(s)
    names=lambda:[t['name'] for t in A.call('timers')]; shown=lambda:g.evaluate("(getShownTimer()||{}).name"); toast=lambda:g.inner_text('#toast') if g.is_visible('#toast') else ''; tab=lambda:g.get_attribute('#tab-edit','aria-selected')=='true'
    card=lambda n:g.locator('.preview-card',has_text=n).first
    card('Welcome').click(); z(); ok('click shows',shown()=='Welcome'); K('PageDown'); z(.2); ok('clicker next',shown()=='Sermon',shown()); K('PageUp'); z(.2); ok('clicker back',shown()=='Welcome'); K('ArrowRight'); z(.2); ok('arrow',shown()=='Sermon')
    # Cmd S
    K('Meta+s'); z(); ok('save says so','All slides are saved' in toast(),toast()); ok('the app is told',g.evaluate("sent.some(m=>m.action==='saved')"))
    # edit by double-click, then Cmd S saves it
    card('Altar').locator('.scene').first.dblclick(); z(); ok('double-click opens Edit',tab() and g.input_value('#e-name')=='Altar'); ok('and shows it',shown()=='Altar'); g.fill('#e-name','Altar call'); K('Meta+s'); z(.8); ok('Cmd S in the box saves the edit','Altar call' in names() and '"Altar" is saved' in toast() or 'Altar call' in names(),(names(),toast())); ok('says which',"saved" in toast(),toast()); g.screenshot(path=T+'/h1.png')
    ok('Cmd S leaves nothing unsaved',g.evaluate('unsavedEdits().length')==0)
    # Escape leaves the box, then arrows work
    g.click('#e-name'); K('Escape'); K('ArrowLeft'); z(.3); ok('Escape, then arrows work again',shown()=='Sermon',shown())
    # after choosing in a list / pressing a switch the keys still work
    K('Meta+n'); z(.3); ok('Cmd N: Create, in the name box',g.evaluate("document.activeElement.id")=='f-name' and not tab()); g.keyboard.type('Offering'); K('Meta+s'); z(); ok('Cmd S with a slide not created','not created yet' in toast(),toast()); g.screenshot(path=T+'/h2.png'); g.click('#toast button'); z(.3); 
    ok('needs a length: says so',g.evaluate("document.body.innerText.includes('MM:SS')")); g.fill('#f-duration','5:00') if g.locator('#f-duration').count() else None; K('Enter'); z(.3); ok('Enter does not create','Offering' not in names()); g.locator('#pane-create .btn-primary').last.click(); z(.8); ok('created','Offering' in names(),names())
    # duplicate keeps the small timer
    n=len(names()); card('Sermon').click(); z(.3); K('Meta+d'); z(.8); d=[t for t in A.call('timers') if t['name']=='Sermon (copy)']; ok('Cmd D: copy with its small timer',len(names())==n+2 and d and d[0]['inset_id'] not in (None,3),names()); ok('copy sits right behind',g.evaluate("topTimers().map(t=>t.name).indexOf('Sermon (copy)')-topTimers().map(t=>t.name).indexOf('Sermon')")==1); ok('live slide stays',shown()=='Sermon'); K('Meta+z'); z(1); ok('undo takes it away',len(names())==n,names())
    # delete
    card('Closing').click(modifiers=['Meta']); z(.2); ok('Cmd-click does not show',shown()=='Sermon'); K('Backspace'); z(.8); ok('Delete key',  'Closing' not in names() and 'Undo' in toast(),(names(),toast())); K('Meta+z'); z(1); ok('back','Closing' in names())
    K('Backspace'); z(); ok('Delete on the live slide asks',g.is_visible('#app-modal')); g.screenshot(path=T+'/h3.png'); K('Meta+n'); z(.2); ok('keys do nothing behind a question',g.is_visible('#app-modal')); K('Escape'); z(.3); ok('Escape cancels','Sermon' in names() and not g.is_visible('#app-modal'))
    g.click('#side-btn') if False else None; K('Meta+n'); g.fill('#f-name','abc'); K('Backspace'); z(.3); ok('Backspace in a box only types',g.input_value('#f-name')=='ab' and not g.is_visible('#app-modal')); K('Meta+d'); z(.4); ok('Cmd D while typing does nothing',len(names())==n); g.fill('#f-name',''); K('Escape')
    K('Meta+e'); z(.4); ok('Cmd E',tab() and g.input_value('#e-name')=='Sermon',g.input_value('#e-name')); K('Meta+t'); z(.6); ok('Cmd T: a tab with its name ready',g.locator('.service-name').count()==1); K('Escape'); z(.6); K('Meta+z'); z(1); ok('undo the tab',g.locator('.service-tab').count()==1,g.locator('.service-tab').count())
    a=g.evaluate("$s=document.getElementById('slide-size').value"); K('Meta+='); z(.1); b=g.evaluate("document.getElementById('slide-size').value"); K('Meta+-'); K('Meta+0'); z(.1); ok('bigger, usual',int(b)>int(a) and g.evaluate("document.getElementById('slide-size').value")=='170',(a,b))
    g.locator('.middle-panel').click(button='right',position={'x':300,'y':700}); z(.3); ok('right-click on empty space',all(x in g.inner_text('#paste-menu') for x in('New slide','New group','Select all')),g.inner_text('#paste-menu')); g.screenshot(path=T+'/h4.png'); g.locator('#paste-menu .ctx-item',has_text='Select all').click(); z(.3); ok('select all',g.locator('.preview-card.is-picked').count()==5,g.locator('.preview-card.is-picked').count())
    m=lambda:g.evaluate('Commands.state()'); ok('menu words for several',m()['titles']['delete']=='Delete 5 Slides' and not m()['can']['edit'],m()); K('Escape'); z(.2); ok('menu: one',m()['titles']['delete']=='Delete Slide' and m()['can']['edit']); K('Space'); z(.3); ok('Space starts; menu says Pause',m()['titles']['play']=='Pause Timer'); K('Meta+r'); z(.2); K('Space'); z(.2); ok('menu says Resume',m()['titles']['play']=='Resume Timer',m()['titles'])
    g.click('#output-switch'); z(.2); ok('menu: output',m()['titles']['output']=='Turn Output On'); K('ArrowRight'); z(.2); ok('arrows work after pressing a button',shown()=='Altar call',shown()); g.click('#output-switch'); K('Space'); z(.3); ok('Space after pressing a button is still the timer',g.evaluate('outputOff')==False and m()['titles']['play']=='Pause Timer',(g.evaluate('outputOff'),m()['titles'])); K('Space')
    K('Meta+/'); z(.4); ok('shortcuts list',g.is_visible('.key-fixed')); g.screenshot(path=T+'/h5.png'); K('Meta+n'); z(.3); ok('Cmd N closes the settings',not g.is_visible('#output-panel') and g.evaluate("document.activeElement.id")=='f-name')
    K('Escape'); card('Altar call').locator('.editable-name').dblclick(); z(.3); g.keyboard.type(' 2'); K('Meta+s'); z(.8); ok('Cmd S while renaming',any(x.endswith(' 2') for x in names()) and 'saved' in toast(),(names(),toast()))
    card('Welcome').click(button='right'); z(.3); g.screenshot(path=T+'/h6.png'); ok('right-click menu shows keys',all(x in g.inner_text('#ctx-menu') for x in('⌘E','⌫'))); g.hover('#ctx-more'); z(.35); ok('and the ones under More',all(x in g.inner_text('#ctx-more-list') for x in('⌘D','⌘X','⌘C','⌘V'))); K('Escape')
    ok('no errors',not er and not P.err,(er,P.err)); br.close()
finally: P.stop()
print('fails',f)
