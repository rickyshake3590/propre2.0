import sys,subprocess,os,shutil,time,json
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/tr'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(R+'/timers.json',d+'/timers.json'); f=0
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3198','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); kept=json.dumps(json.load(open(R+'/starter-settings.json')))
    def page(fresh,vw=1400,vh=860,extra=''):
        g=b.new_page(viewport={'width':vw,'height':vh}); g.er=[]; g.on('pageerror',lambda e:g.er.append(str(e)))
        g.add_init_script("window.keptSettings=%s;window.calls=[];window.webkit={messageHandlers:{setup:{postMessage:async m=>{calls.push(m.action);if(m.action==='status')return {installed:true,network:'unknown',fresh:%s};if(m.action==='update')return {version:'2.12',state:'unpublished',latest:''};return null}}}}"%(kept,str(fresh).lower())+extra); g.goto('http://127.0.0.1:3198/'); g.wait_for_timeout(1200); return g
    title=lambda:g.inner_text('#tour-title'); up=lambda:g.is_visible('#tour-card')
    g=page(True); ok('new Mac: guide first, tour not yet',g.is_visible('#setup-guide') and not up())
    for _ in range(3): g.click('#setup-next'); g.wait_for_timeout(150)
    g.screenshot(path=T+'/t_done.png'); ok('last page offers the tour',g.inner_text('#setup-next')=='Show me around'); g.click('#setup-next'); g.wait_for_timeout(400); ok('tour starts, guide is done',up() and title()=='Click a slide 👆' and 'done' in g.evaluate('calls')); g.screenshot(path=T+'/t1.png')
    ok('nothing on the screen yet',g.evaluate('selectedId')in(None,0,''),g.evaluate('selectedId')); g.mouse.click(1330,30); g.wait_for_timeout(200); g.keyboard.press('Space'); g.keyboard.press('Meta+z'); 
    ok('other buttons are out of reach',not g.is_visible('#output-panel') and up())
    pass
    ok('still at the first step',title()=='Click a slide 👆',title())
    g.click('#preview-list .preview-card >> nth=0'); g.wait_for_timeout(1300); ok('real click shows it and goes on',g.evaluate('selectedId')==29 and title()=='The main character 🌟',(g.evaluate('selectedId'),title())); g.screenshot(path=T+'/t2.png')
    g.click('#tour-next'); g.wait_for_timeout(250); g.screenshot(path=T+'/t3.png'); bin=g.locator('.control-row[data-id="29"] .row-icons button').last.bounding_box(); g.mouse.click(bin['x']+8,bin['y']+8); g.wait_for_timeout(300); ok('the bin does nothing in the tour',not g.is_visible('#app-modal') and g.evaluate('timers.length')==17); g.click('.control-row[data-id="29"] .row-icons button >> nth=0'); g.wait_for_timeout(1300); ok('real play starts it and goes on',g.evaluate('runtime[29].isRunning') and title()=='Make your own ✨',title()); g.screenshot(path=T+'/t4.png')
    g.keyboard.press('Enter'); g.wait_for_timeout(250); ok('Enter goes on',title()=='The panic button 😱',title()); g.screenshot(path=T+'/t5.png'); g.click('#output-switch',force=True); g.wait_for_timeout(200); ok('only shown, not pressed',g.evaluate('outputOff')in(False,0,None)); g.keyboard.press('ArrowRight'); g.wait_for_timeout(250); g.screenshot(path=T+'/t6.png'); ok('last: Done, no Skip',g.inner_text('#tour-next')=="Let's go" and not g.is_visible('#tour-skip')); g.click('#tour-next'); g.wait_for_timeout(200); ok('closed, everything works again',not up()); g.click('#output-gear'); g.wait_for_timeout(200); g.click('#set-tab-help'); g.wait_for_timeout(100); g.screenshot(path=T+'/t7.png'); g.click('#tour-open'); g.wait_for_timeout(300); ok('again from Settings',up() and not g.is_visible('#output-panel')); g.keyboard.press('Escape'); g.wait_for_timeout(200); ok('Esc closes it',not up()); ok('no errors',not g.er,g.er)
    g=page(False); ok('a Mac that was used before: no guide, no tour',not g.is_visible('#setup-guide') and not up()); ok('starts with the chosen slide size',g.evaluate("document.getElementById('slide-size').value")=='280'); ok('two services',g.locator('#service-bar button:has-text("Service")').count()>=2)
    g=page(True); g.click('#setup-skip'); g.wait_for_timeout(300); ok('Skip setup still gives the tour',up()); g.click('#tour-skip'); ok('Skip tour',not up())
    g=page(False,800,560); g.evaluate('Tour.start()'); bad=[]
    for i in range(6):
        g.wait_for_timeout(250); c=g.locator('#tour-card').bounding_box()
        if not c or c['x']<0 or c['y']<0 or c['x']+c['width']>800 or c['y']+c['height']>560: bad.append((i,c))
        g.click('#tour-next')
    ok('small window: always inside',not bad,bad); b.close()
finally: p.terminate()
print('fails',f)
