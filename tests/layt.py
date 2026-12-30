import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/ly'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json')
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3094','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8); f=0; U='http://127.0.0.1:3094/'
get=lambda n:[t for t in json.load(urllib.request.urlopen(U+'api/timers')) if t['name']==n][0]
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1400,'height':1000}); g.set_default_timeout(4000); g.on('pageerror',lambda x:er.append(str(x))); g.goto(U); time.sleep(.8)
    pick=lambda q,v:(g.locator(f'.layout-pick:has(input[name={q}-layout][value={v}])').click(),time.sleep(.2)); mode=lambda q:g.evaluate(f"document.querySelector('input[name={q}-layout]:checked').value"); sizes=lambda q:g.locator(f'.pick[data-for={q}-size] button:visible').all_inner_texts()
    ok('starts big',mode('f')=='big' and not g.is_visible('#s-duration') and not g.is_checked('#f-small-on'),sizes('f'))
    pick('f','small'); ok('small only: corner, XS and S',g.input_value('#f-size')=='extra-small' and g.input_value('#f-position')=='bottom-right' and 'small timer' in g.inner_text('#f-layout-note'),sizes('f'))
    g.fill('#f-name','My 3MOF'); g.fill('#f-duration','0300'); g.screenshot(path=T+'/y1.png'); g.click('#create-form button[type=submit]'); time.sleep(.5); t=get('My 3MOF'); o=get('3mof'); ok('same as the 3mof made by hand',all(t[k]==o[k] for k in('type','size','position','inset_id','duration_seconds','show_title')),t); ok('form back to big',mode('f')=='big' and g.input_value('#f-size')=='large')
    c=lambda i:g.inner_text(f".preview-card[data-id='{i}'] .preview-footer"); ok('cards say it','Small only' in c(t['id']) and 'Small only' in c(o['id']) and 'Small' not in c(8),c(o['id'])); ok('controls say it','Small only' in g.inner_text(f".control-row[data-id='{o['id']}']"))
    g.check('#f-small-on'); ok('both opens small section',g.is_visible('#f-small-section') and g.is_visible('#s-duration')); g.fill('#f-name','Big one'); g.fill('#f-duration','1000'); g.fill('#s-duration','0200'); g.screenshot(path=T+'/y2.png',full_page=True); g.click('#create-form button[type=submit]'); time.sleep(.6); B=get('Big one'); L=get('Big one small'); ok('both created',B['inset_id']==L['id'] and B['size']=='large' and g.locator(f".preview-card[data-id='{B['id']}'] .inset-value").count()==1,B); ok('section closed again',not g.is_visible('#s-duration') and not g.is_checked('#f-double'))
    g.click('#tab-edit'); g.select_option('#edit-pick',str(o['id'])); time.sleep(.2); ok('edit shows 3mof as small only',mode('e')=='small' and not g.is_visible('#e-inset-fields')); g.screenshot(path=T+'/y3.png')
    pick('e','big'); ok('to big, previewed',g.locator('#edit-preview .size-large').count()==1 and g.input_value('#e-size')=='large'); pick('e','small'); ok('and back is no change',g.is_disabled('#edit-revert') and g.evaluate('unsavedEdits().length')==0,g.evaluate('unsavedEdits()'))
    g.select_option('#edit-pick','10'); time.sleep(.2); ok('big in edit',mode('e')=='big'); g.check('#e-small-on'); ok('both starts with a new one',g.input_value('#e-inset')=='new'); time.sleep(.2); g.screenshot(path=T+'/y4.png'); g.click('#edit-form button[type=submit]'); time.sleep(.5); N=get('BF Annc small'); ok('saved both',get('BF Annc')['inset_id']==N['id'])
    ok('the small one is not in the list',str(N['id']) not in g.evaluate("[...document.querySelectorAll('#edit-pick option')].map(o=>o.value)")); ok('goes to it',g.input_value('#edit-pick')=='10' and g.is_checked('#e-small-on')); g.uncheck('#e-small-on'); g.click('#edit-form button[type=submit]'); time.sleep(.5); ok('small one taken out',get('BF Annc')['inset_id'] is None)
    g.locator(".preview-card[data-id='8']").click(button='right'); g.screenshot(path=T+'/y6.png'); ok('no small timer line in the menu',g.locator('#ctx-small').count()==0 and 'Small timer only' not in g.inner_text('#ctx-menu')); g.keyboard.press('Escape')
    g.click('#tab-create'); pick('f','small'); g.select_option('#f-type','altar-call'); time.sleep(.2); ok('altar call is big',mode('f')=='big'); g.locator('#f-message').click(); time.sleep(.2); ok('a message has no small timer',not g.is_visible('#f-small-on'),mode('f'))
    g.set_viewport_size({'width':900,'height':800}); time.sleep(.3); bad=g.evaluate("[...document.querySelectorAll('.layout-pick,.layout-tag')].filter(e=>e.offsetParent&&e.scrollWidth>e.clientWidth+1).map(e=>e.textContent)"); ok('fits narrow',not bad,bad); g.screenshot(path=T+'/y7.png'); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
