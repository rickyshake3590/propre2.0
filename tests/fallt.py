import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/fb'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); f=0; U='http://127.0.0.1:3115/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3115','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
def post(a,b): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+a,data=json.dumps(b).encode(),headers={'Content-Type':'application/json'})))
HD={'id':'HD','name':'BMD HDMI','builtin':False,'main':False,'mode':'','modes':[]}
def app(sec,g,**st):
    r={}
    for _ in range(int(sec/.2)): r=post('link/exchange',{'status':{'wired':True,'connected':False,'name':'','address':'192.168.1.10',**st}}); post('output/status',{'screens':[HD],'output':'HD','fps':60,'error':''}); g.wait_for_timeout(200)
    return r
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1280,'height':800}); g.on('pageerror',lambda x:er.append(str(x))); g.set_default_timeout(4000)
    g.add_init_script("window.sent=[];window.webkit={messageHandlers:{saveFile:{postMessage:async()=>null},setup:{postMessage:async m=>{sent.push(m.action);return {installed:true,network:'ok',fresh:false}}}}}"); g.goto(U); post('link/start',{})
    r=app(1,g,searching=True); ok('searching: no warning',not g.is_visible('#link-alert') and r['attempt']==0); app(.8,g,gave_up=True); ok('stopped: warning flashes',g.is_visible('#link-alert') and 'Could not pair' in g.inner_text('#link-alert') and g.evaluate("getComputedStyle(document.getElementById('link-alert')).animationName")=='alert-flash'); g.screenshot(path=T+'/f1.png')
    g.click('#link-alert-hide'); app(.8,g,gave_up=True); ok('hide stays hidden',not g.is_visible('#link-alert')); app(.6,g,searching=True); app(.8,g,gave_up=True); ok('shows again after another try',g.is_visible('#link-alert')); g.click('#link-alert-retry'); r=app(.8,g,searching=True); ok('try again searches',r['attempt']==1 and not g.is_visible('#link-alert'),r)
    app(.8,g,gave_up=True); g.click('#link-alert-ip'); ok('IP box is ready to type',g.evaluate("document.activeElement.id")=='link-ip'); app(.6,g,gave_up=True); g.screenshot(path=T+'/f2.png'); g.fill('#link-ip','999.1.1.1'); g.keyboard.press('Enter'); g.wait_for_timeout(300); ok('bad IP explained','not an IP address' in g.inner_text('#link-note')); g.fill('#link-ip','192.168.1.10'); g.keyboard.press('Enter'); g.wait_for_timeout(300); ok('own IP explained','address of this Mac' in g.inner_text('#link-note'))
    g.fill('#link-ip',' 192.168.1.20 '); g.keyboard.press('Enter'); g.wait_for_timeout(300); r=app(.6,g,searching=True); ok('IP is used',r['host']=='192.168.1.20' and r['attempt']==2 and g.inner_text('#link-note')=='',r); app(.8,g,gave_up=True); ok('says which IP failed','192.168.1.20' in g.inner_text('#link-alert')); r=app(.8,g,wired=False,problem='The network cable is not plugged in.'); ok('no cable: cable text instead',not g.is_visible('#link-alert') and 'cable is not plugged in' in g.inner_text('#link-state'))
    g.click('#out-close'); g.set_viewport_size({'width':800,'height':600}); app(.8,g,gave_up=True); ok('fits a small window',g.evaluate("document.documentElement.scrollWidth<=innerWidth")); g.screenshot(path=T+'/f3.png'); n=g.evaluate("sent.filter(x=>x=='zoom').length"); g.dblclick('header h1'); g.dblclick('#output-switch'); ok('double-click on the header fills the screen, not on a button',g.evaluate("sent.filter(x=>x=='zoom').length")==n+1); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
