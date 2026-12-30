import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/dg'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3301/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300],flush=True)
def call(x,b=None,m=None): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=None if b is None else json.dumps(b).encode(),method=m)))
open(d+'/timers.json','w').write('{"next_id":1,"timers":[]}')
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3301','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
try:
  with sync_playwright() as w:
    ids={n:call('timers',{'name':n,'duration_seconds':60,'type':'countdown','position':'middle-center','group_name':g})['id'] for n,g in(('A',''),('B',''),('C',''),('D',''),('E',''),('X','G'),('Y','G'))}
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1380,'height':900}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(4000); g.add_init_script("window.LOG=[];['dragstart','dragover','dragleave','drop','dragend'].forEach(k=>document.addEventListener(k,e=>{LOG.push(k+':'+(e.target.className||e.target.id||'').toString().slice(0,18)+'@'+e.clientX+','+e.clientY)},true))"); g.goto(U); g.wait_for_timeout(900)
    order=lambda:''.join(g.locator('#preview-list .editable-name, #preview-list .preview-name').all_inner_texts()) or g.evaluate("[...document.querySelectorAll('#preview-list .preview-card')].map(e=>timers.find(t=>t.id==e.dataset.id).name).join('')")
    order=lambda:g.evaluate("[...document.querySelectorAll('#preview-list .preview-card')].map(e=>timers.find(t=>t.id==e.dataset.id).name).join('')"); box=lambda n,s='.preview-card':g.locator(f'{s}[data-id="{ids[n]}"]').first.bounding_box(); line=lambda:g.evaluate("(()=>{const l=document.getElementById('drop-line');if(l.hidden)return null;const r=l.getBoundingClientRect();return [r.x,r.y,r.width,r.height]})()")
    def drag(n,x,y,shot=None,drop=True):
        r=box(n); g.mouse.move(r['x']+r['width']/2,r['y']+30); g.mouse.down(); g.mouse.move(r['x']+r['width']/2+8,r['y']+34); g.mouse.move(x,y,steps=6); g.mouse.move(x+1,y); g.mouse.move(x,y); g.wait_for_timeout(80); l=line(); 
        if shot: g.screenshot(path=T+'/'+shot)
        if drop: g.mouse.up(); g.wait_for_timeout(350)
        return l
    r=box('C'); q=box('B'); l=drag('A',r['x']+20,r['y']+40,'d1.png'); mid=(q['x']+q['width']+r['x'])/2; ok('left half of C: line in the gap between B and C',l and abs(l[0]+l[2]/2-mid)<=2 and l[2]<=5 and l[3]>100,(l,mid)); ok('lands there',order()=='BACDEXY',order()); ok('no box highlight left',g.locator('.drop-target').count()==0 and line() is None)
    r=box('C'); drag('B',r['x']+r['width']-15,r['y']+40); ok('right half: goes after',order()=='ACBDEXY',order())
    r=box('A'); q=box('C'); l=drag('E',(r['x']+r['width']+q['x'])/2,r['y']+50); ok('dropped right in the gap works',order()=='AECBDXY' and l,(order(),l))
    r=box('E'); l=drag('A',r['x']+15,r['y']+40); ok('beside itself: no line, no change',l is None and order()=='AECBDXY',(l,order())); ok('and it did not go live',(call('live')['timer'] is None))
    r=box('Y'); l=drag('A',r['x']+15,r['y']+40,'d2.png'); ok('into a group, between X and Y',l and order()=='ECBDXAY' and call('timers') and next(t for t in call('timers') if t['name']=='A')['group_name']=='G',order())
    r=box('E'); drag('A',r['x']+10,r['y']+40); ok('out of the group again, to the front',order()=='AECBDXY' and not next(t for t in call('timers') if t['name']=='A')['group_name'],order())
    r=box('B'); g.mouse.move(r['x']+50,r['y']+40); g.mouse.down(); g.mouse.move(r['x']+56,r['y']+43,steps=3); g.mouse.up(); g.wait_for_timeout(300); ok('a shaky click still shows the slide',(call('live')['timer'] or {}).get('id')==ids['B'])
    # Timer Controls: a flat line. The screen warning moves the page, so let it come first
    g.wait_for_selector('#screen-alert:not([hidden])',timeout=9000); g.wait_for_timeout(300)
    lb=g.locator('#control-rows').bounding_box(); bb=box('B','.control-row'); ok('live row stays in view when the red bar comes',bb['y']+bb['height']<=lb['y']+lb['height']+2,(bb,lb)); g.evaluate("document.getElementById('control-rows').scrollTop=0"); g.wait_for_timeout(200)
    h=lambda n:g.locator(f'.control-row[data-id="{ids[n]}"] .drag-handle').bounding_box(); a=h('A'); r=box('C','.control-row'); g.mouse.move(a['x']+4,a['y']+6); g.mouse.down(); g.mouse.move(a['x']+8,a['y']+14); g.mouse.move(r['x']+80,r['y']+r['height']-12,steps=6); g.mouse.move(r['x']+81,r['y']+r['height']-12); g.mouse.move(r['x']+80,r['y']+r['height']-12); g.wait_for_timeout(80); l=line(); g.screenshot(path=T+'/d3.png'); g.mouse.up(); g.wait_for_timeout(350); ok('Timer Controls: flat line under the row, lands there',l and l[3]<=5 and l[2]>200 and order()=='ECABDXY',(l,order()))
    r=box('C'); drag('D',r['x']+10,r['y']+40,drop=False); g.keyboard.press('Escape'); g.wait_for_timeout(100); g.mouse.up(); g.mouse.move(5,5); g.wait_for_timeout(200); ok('no line left behind',line() is None and g.evaluate('dragId')is None)
    g.reload(); g.wait_for_timeout(800); print('    order after reload',order()); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
