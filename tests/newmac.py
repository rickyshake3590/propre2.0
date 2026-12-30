import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/nm'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json')
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3091','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8); U='http://127.0.0.1:3091/'; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
STUB="""window.M={installed:false,network:'unknown',fresh:true};window.calls=[];window.webkit={messageHandlers:{saveFile:{postMessage:async()=>null},setup:{postMessage:async m=>{calls.push(m.action+(m.page||''));if(m.action==='status')return{...M};if(m.action==='network')M.network='asking';if(m.action==='done')M.fresh=false;return null}}}};"""
OVER="""()=>[...document.querySelectorAll('button,label,h2,h3,p,select,input,.scene-name,.row-name')].filter(e=>e.offsetParent&&!e.closest('.sr-only')&&(()=>{const b=e.getBoundingClientRect();return b.width>1&&(b.left<-1||b.right>innerWidth+1)||(e.tagName==='BUTTON'&&e.scrollWidth>e.clientWidth+2)})()).map(e=>e.id||e.className||e.textContent.slice(0,20))"""
NAMES="""()=>[...document.querySelectorAll('button')].filter(e=>!e.textContent.trim()&&!e.title&&!e.getAttribute('aria-label')).map(e=>e.outerHTML.slice(0,80))"""
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]
    g=b.new_page(viewport={'width':1200,'height':800}); g.set_default_timeout(4000); g.on('pageerror',lambda x:er.append(str(x))); g.add_init_script(STUB); g.goto(U); time.sleep(.8)
    title=lambda:g.inner_text('#setup-title'); body=lambda:g.inner_text('#setup-body')
    ok('opens by itself',g.is_visible('#setup-guide') and 'Applications' in title()); g.screenshot(path=T+'/s1.png')
    g.click('[data-act=move]'); g.evaluate('M.installed=true'); time.sleep(.9); ok('step updates by itself','calls' and g.evaluate("calls.includes('move')") and 'is in your Applications' in body(),body())
    g.click('#setup-next'); time.sleep(.3); ok('waits for output','Starting' in body(),body())
    def screens(n):
        s=[{'id':'a','name':'Color LCD','builtin':True,'main':True,'modes':[],'mode':''}]+([{'id':'b','name':'BMD HDMI','modes':[],'mode':''}] if n else [])
        g.evaluate("s=>{Store.getOutput=async()=>({running:true,settings:{},status:{screens:s,output:s[1]?'b':''}})}",s); time.sleep(.9)
    screens(0); ok('no screen explained','No second screen' in body(),body()); g.screenshot(path=T+'/s2.png'); g.click('[data-act=displays]'); ok('opens Displays',g.evaluate("calls.includes('settingsdisplays')"))
    screens(1); ok('screen noticed by itself','BMD HDMI' in body(),body())
    g.click('#setup-next'); time.sleep(.3); g.screenshot(path=T+'/s3.png'); ok('says why first','permission' in g.inner_text('#setup-why') and not g.evaluate("calls.includes('network')"))
    g.click('[data-act=network]'); time.sleep(.3); ok('asking','Click Allow' in body(),body()); g.evaluate("M.network='denied'"); time.sleep(.9); g.screenshot(path=T+'/s4.png'); ok('refused has steps','Switch on' in body()); g.evaluate("M.network='allowed'"); time.sleep(.9); ok('allowed','may use' in body())
    g.click('#setup-next'); time.sleep(.3); g.screenshot(path=T+'/s5.png')
    with g.expect_file_chooser() as fc: g.click('[data-act=import]')
    ok('import opens',True); g.click('[data-act=empty]'); time.sleep(.3); g.locator('#modal-actions button').last.click(); time.sleep(1.5); n=len(json.load(urllib.request.urlopen(U+'api/timers'))); ok('start with none',n==0 and 'no timers' in body(),(n,body()))
    g.keyboard.press('Tab'); ok('focus stays inside',g.evaluate("!!document.activeElement.closest('#setup-guide')||document.activeElement===document.body")); g.click('#setup-next'); time.sleep(.3); g.screenshot(path=T+'/s6.png'); g.click('#setup-next'); time.sleep(.3)
    ok('tour without slides: only what is there',g.is_visible('#tour-card') and 'of 4' in g.inner_text('#tour-count'),g.inner_text('#tour-count')); g.click('#tour-skip'); ok('finished',not g.is_visible('#setup-guide') and g.evaluate("calls.includes('done')")); g.screenshot(path=T+'/s7.png')
    g.click('#output-gear'); g.click('#set-tab-help'); g.locator('#setup-open').scroll_into_view_if_needed(); time.sleep(.3); g.screenshot(path=T+'/s8.png'); g.click('#setup-open'); time.sleep(.4); ok('gear opens it again',g.is_visible('#setup-guide')); g.click('#setup-skip')
    # preview
    ok('preview shown with nothing typed',g.is_visible('#form-preview .scene') and g.inner_text('#form-preview .scene-value')=='0:00'); g.fill('#f-duration','0500'); ok('follows length without title',g.inner_text('#form-preview .scene-value')=='5:00',g.inner_text('#form-preview .scene-value'))
    g.fill('#f-name','A very long timer name that somebody typed for the whole combined service'); g.fill('#f-title','Title'); ok('and title','Title' in g.inner_text('#form-preview')); g.click('#create-form button[type=submit]'); time.sleep(.5); ok('preview stays after create',g.is_visible('#form-preview .scene'))
    g.fill('#f-name','Q'); g.fill('#f-duration','0002'); g.click('#create-form button[type=submit]'); time.sleep(.4)
    q=[t['id'] for t in json.load(urllib.request.urlopen(U+'api/timers')) if t['name']=='Q'][0]; g.evaluate(f'startTimer({q})'); time.sleep(3.3); g.evaluate(f'startTimer({q})'); time.sleep(.3); v=g.inner_text(f".control-row[data-id='{q}'] .row-time"); ok('play after finishing starts again',v in('0:01','0:02'),v)
    for x,y in((1920,1080),(1200,800),(900,700)):
        g.set_viewport_size({'width':x,'height':y}); time.sleep(.3)
        for tab in('#tab-create','#tab-edit'): g.click(tab); time.sleep(.2); o=g.evaluate(OVER); ok(f'nothing cut off {x} {tab}',not o,o)
    g.screenshot(path=T+'/s9.png'); ok('every button has a name',not g.evaluate(NAMES),g.evaluate(NAMES)); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
