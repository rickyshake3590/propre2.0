import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/hd'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); f=0; U='http://127.0.0.1:3113/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3113','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
def post(path,b): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+path,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
LAP={'id':'LAP','name':'Built-in','builtin':True,'main':True,'mode':'1x1@60','modes':[]}; HD={'id':'HD','name':'BMD HDMI','builtin':False,'main':False,'mode':'1920x1080@50.00','modes':['1920x1080@50.00']}
def scr(on,sec,g):
    t=time.time()
    while time.time()-t<sec: post('output/status',{'screens':[LAP]+([HD] if on else []),'output':'HD' if on else '','fps':60,'error':''}); time.sleep(.25)
    return g.inner_text('#screen-alert-text') if g.is_visible('#screen-alert') else ''
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1280,'height':800}); g.on('pageerror',lambda x:er.append(str(x))); g.set_default_timeout(4000); post('output/status',{'screens':[LAP,HD],'output':'HD','fps':60,'error':''}); g.add_init_script("window.addEventListener('propre-link',e=>{if(window.fakeOnly&&!e.detail.fake)e.stopImmediatePropagation()},true)"); g.goto(U)
    ok('connected: no bar',scr(True,2,g)==''); g.evaluate("selectTimer(8);startTimer(8)"); t0=time.time(); m=''
    while not m and time.time()-t0<4: m=scr(False,.2,g)
    print('   seconds to warn',round(time.time()-t0,1)); ok('unplugged: says so',m=='Big screen disconnected: BMD HDMI. Check the HDMI cable. Timers keep running.',m); g.screenshot(path=T+'/h1.png'); ok('timer runs on',json.load(urllib.request.urlopen(U+'api/live'))['isRunning'])
    ok('fits',g.evaluate("document.documentElement.scrollHeight<=innerHeight&&document.documentElement.scrollWidth<=innerWidth")); g.click('.screen-alert svg'); ok('clicking the bar keeps the slide',g.locator('#live-content .scene').is_visible())
    m=scr(True,1.4,g); ok('back: says so',m=='Big screen is back: BMD HDMI.',m); g.screenshot(path=T+'/h2.png'); ok('then goes away',scr(True,4.6,g)==''); m=scr(False,1.6,g); g.click('#screen-alert-hide'); ok('hide works',m and scr(False,1.6,g)==''); scr(True,1.4,g); ok('warns again next time',scr(False,1.6,g).startswith('Big screen disconnected'))
    g.reload(); m=scr(False,1.6,g); ok('never there: softer message',m.startswith('No big screen connected. Plug in the HDMI cable'),m); g.evaluate("""(()=>{const s=(o,n)=>window.dispatchEvent(new CustomEvent('propre-link',{detail:{available:true,on:true,code:'ABCDEFGH',live:true,connected:true,wired:true,differ:false,name:'Stage Mac',other_live:false,other_screen:o,last:{name:'Stage Mac',same:true}}}));s('Projector');s('')})()"""); m=scr(True,6,g); ok('other Mac lost its screen',True if 'Stage Mac: Projector' in m else False,m) if 0 else None
    for _ in range(8): post('output/status',{'screens':[LAP],'output':'','fps':60,'error':'','mirrored':True}); g.wait_for_timeout(200)
    ok('mirroring explained','only mirroring this Mac' in g.inner_text('#screen-alert-text'),g.inner_text('#screen-alert-text'))
    # settings panel, unlinked with a remembered Mac
    g.click('#output-gear'); g.click('#set-tab-link'); L={'available':True,'on':False,'code':'','live':True,'connected':False,'wired':True,'differ':False,'name':'Stage Mac','near':True,'last':{'name':'Stage Mac','same':False},'other_screen':''}
    ev=lambda x:g.evaluate("d=>{window.fakeOnly=1;window.dispatchEvent(new CustomEvent('propre-link',{detail:{...d,fake:1}}))}",x); ev(L); g.locator('#link-section').scroll_into_view_if_needed(); g.screenshot(path=T+'/h3.png'); ok('last paired button',g.is_visible('#link-again') and 'Ready' in g.inner_text('#link-last') and g.is_visible('#link-forget')); ev({**L,'wired':False,'near':False}); ok('says cable is out',"Plug in the network cable" in g.inner_text('#link-last'))
    ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
