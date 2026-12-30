# The public web page (GitHub Pages) has no server behind it: everything must still work in the browser alone
import sys,subprocess,os,shutil,time
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/web'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copytree(R,d+'/propre2.0'); f=0
p=subprocess.Popen([sys.executable,'-m','http.server','3196','--bind','127.0.0.1','-d',d],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); time.sleep(1)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
try:
  with sync_playwright() as w:
    c=w.chromium.launch().new_context(viewport={'width':1300,'height':820}); g=c.new_page(); er=[]; g.on('pageerror',lambda e:er.append(str(e))); g.goto('http://127.0.0.1:3196/propre2.0/'); g.wait_for_timeout(1500)
    g.click('#template-list button >> nth=0'); g.wait_for_timeout(200); g.click('#create-form button[type=submit]'); g.wait_for_timeout(500); n=g.evaluate('timers.length'); ok('it opens, and a slide can be made',n>0,n); ok('no guide or tour here',not g.is_visible('#setup-guide') and not g.is_visible('#tour-card'))
    o=c.new_page(); o.on('pageerror',lambda e:er.append('output '+str(e))); o.goto('http://127.0.0.1:3196/propre2.0/output.html'); g.bring_to_front(); i=g.evaluate("timers.find(t=>t.type==='countdown').id"); g.evaluate(f'selectTimer({i});startTimer({i})'); g.wait_for_timeout(1500); ok('a slide shows on the output page and runs',':' in o.inner_text('#stage'),o.inner_text('#stage'))
    g.evaluate(f"showTab('edit');editTarget={i};renderEditor(true)"); g.wait_for_timeout(200); g.fill('#e-duration','50:00'); g.wait_for_timeout(100); g.evaluate("document.getElementById('edit-form').requestSubmit()"); g.wait_for_timeout(300); ok('it asks about the time here too',g.is_visible('#app-modal')); g.click('#modal-actions button:has-text("Keep going")'); g.wait_for_timeout(500); ok('saved',g.evaluate(f'timers.find(t=>t.id=={i}).duration_seconds')==3000); g.reload(); g.wait_for_timeout(1200); ok('kept after a reload',g.evaluate(f'timers.find(t=>t.id=={i}).duration_seconds')==3000); ok('no errors',not er,er)
finally: p.terminate()
print('fails',f)
