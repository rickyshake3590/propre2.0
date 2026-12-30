# All slides one size, inside and outside groups; more fit in a bigger window; the slider; remembered
import sys,time,json,subprocess,os,shutil
from playwright.sync_api import sync_playwright
from PIL import Image
R,T=sys.argv[1:3]; f=0; d=T+'/sz'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(os.path.expanduser('~/Library/Application Support/ProPre2.0/timers.json'),d+'/timers.json'); U='http://127.0.0.1:3280/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3280','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; c=b.new_context(viewport={'width':1440,'height':900}); g=c.new_page(); g.on('pageerror',lambda e:er.append(str(e))); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); g.wait_for_timeout(900)
    M="()=>{const w=[...document.querySelectorAll('#preview-list .preview-card')].map(e=>e.getBoundingClientRect()),l=document.getElementById('preview-list');return {sizes:[...new Set(w.map(r=>Math.round(r.width)))],lefts:[...new Set(w.map(r=>Math.round(r.left)))].sort((a,b)=>a-b),wide:l.scrollWidth>l.clientWidth}}"
    size=lambda v:g.evaluate("v=>{const s=document.getElementById('slide-size');s.value=v;s.dispatchEvent(new Event('input',{bubbles:true}))}",v)
    same=lambda r:max(r['sizes'])-min(r['sizes'])<=1 and all(b-a>50 for a,b in zip(r['lefts'],r['lefts'][1:])) and not r['wide']
    cols={}
    for W,H,side in((900,800,1),(1100,800,0),(1440,900,1),(1512,950,0),(1920,1080,0),(2560,1410,0)):
        g.set_viewport_size({'width':W,'height':H}); g.evaluate("o=>document.body.classList.toggle('no-side',!o)",bool(side)); g.wait_for_timeout(250); r=g.evaluate(M); cols[W]=(len(r['lefts']),r['sizes'][0]); ok(f'{W} wide: all slides the same size, in line, in and out of groups ({len(r["lefts"])} across)',same(r),r)
        if W in(1512,): g.screenshot(path=T+'/z1.png')
    fit=lambda:g.evaluate("getComputedStyle(document.getElementById('preview-list')).gridTemplateColumns.split(' ').length")
    got=[]
    for W,H,side in((900,800,1),(1380,900,1),(1512,950,0),(1920,1080,0),(2560,1410,0)):
        g.set_viewport_size({'width':W,'height':H}); g.evaluate("o=>document.body.classList.toggle('no-side',!o)",bool(side)); g.wait_for_timeout(200); got.append(fit())
    print('  fit across at the usual size',got); ok('never fewer than 2, 3 in a normal window, more in full screen',got[0]>=2 and got[1]==3 and got[2]>got[1] and got[4]>got[3]>got[2],got)
    g.set_viewport_size({'width':1512,'height':950}); g.wait_for_timeout(200); n0=len(g.evaluate(M)['lefts'])
    for v in(110,150,260,440): size(v); g.wait_for_timeout(150); r=g.evaluate(M); ok(f'slider at {v}: same size everywhere, {len(r["lefts"])} across',same(r),r); (v==110) and g.screenshot(path=T+'/z2.png')
    size(130); g.wait_for_timeout(500); g.reload(); g.wait_for_timeout(900); g.evaluate("document.body.classList.add('no-side')"); ok('remembered',g.input_value('#slide-size')=='130')
    q=g.locator('#slide-size').bounding_box(); g.mouse.click(q['x']+q['width']*.7,q['y']+q['height']/2); g.wait_for_timeout(200); ok('mouse on the slider works, and the keys go back to the slides',int(g.input_value('#slide-size'))>300 and g.evaluate("document.activeElement.id")!='slide-size',g.input_value('#slide-size'))
    g.dblclick('#slide-size'); g.wait_for_timeout(100); ok('double-click: the usual size',g.input_value('#slide-size')=='170',g.input_value('#slide-size'))
    g.evaluate("startTimer(topTimers()[0].id);startTimer(topTimers().find(t=>t.type=='countdown').id)"); g.wait_for_timeout(300); t=g.inner_text('#control-rows'); ok('no start or end times in Timer Controls','Started' not in t and 'Ends' not in t,t[:200]); ok('no errors',not er,er); b.close()
finally: p.terminate()
o=Image.new('RGB',(1512*2+20,950),'white')
for i,n in enumerate(('z1','z2')): o.paste(Image.open(f'{T}/{n}.png').convert('RGB'),(i*1532,0))
o.save(T+'/zz.png'); print('fails',f)
