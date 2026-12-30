import sys,time,json,subprocess,os,shutil
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/st2'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json')
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3295','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1380,'height':860}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(4000); g.goto('http://127.0.0.1:3295/'); g.wait_for_timeout(900)
    vis=lambda:[n for n in('screen','templates','keys','files','link','phone','help','logs') if g.is_visible('#set-'+n)]; sel=lambda:g.evaluate("[...document.querySelectorAll('.set-tabs [aria-selected=true]')].map(e=>e.innerText.trim())")
    g.click('#output-gear'); g.wait_for_timeout(500); ok('opens on Screen',vis()==['screen'] and sel()==['Big screen'])
    for n,ids in(('phone',['remote-add']),('files',['bundle-export','bundle-import']),('templates',['tm-list','tm-add']),('keys',['key-list']),('screen',['out-screen','out-apply','fade-bar'])): g.click('#set-tab-'+n); ok(n+': only its own parts',vis()==[n] and all(g.is_visible('#'+i) for i in ids),vis())
    g.focus('#set-tab-screen'); g.keyboard.press('ArrowDown'); a=vis(); g.keyboard.press('ArrowUp'); g.keyboard.press('ArrowUp'); ok('arrow keys, going round',a==['templates'] and vis()==['help'],(a,vis()))
    g.click('#out-close'); g.click('#output-gear'); ok('remembers the last tab',vis()==['help']); g.keyboard.press('Escape'); ok('Escape closes',not g.is_visible('#output-panel'))
    g.evaluate("document.getElementById('link-section').hidden=false;SettingsPanel.openAt('link-section')"); ok('a link into it opens the right tab',vis()==['link'] and g.is_visible('#link-start')); g.evaluate("SettingsPanel.openAt('out-screen')"); ok('also when it is already open',vis()==['screen'])
    g.click('#set-tab-phone'); g.click('#remote-add'); g.wait_for_timeout(500); q=g.is_visible('#remote-qr'); g.click('#set-tab-files'); g.click('#set-tab-phone'); ok('phone code stays when changing tabs',q and g.is_visible('#remote-qr')); g.set_viewport_size({'width':800,'height':520}); m=g.locator('#output-panel').bounding_box(); g.click('#set-tab-screen'); ok('small window: fits and scrolls',m['y']+m['height']<=520 and g.evaluate("(()=>{const p=document.querySelector('.set-body');p.scrollTop=9999;return p.scrollTop>0})()"),m); ok('Create/Edit tabs untouched',g.evaluate("document.getElementById('tab-create').getAttribute('aria-selected')")=='true'); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
