# Dragging a whole group: between two rows of slides, and further than what is in view
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/gd'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); P='3498'; U=f'http://127.0.0.1:{P}/'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300],flush=True)
names=[('A',''),('B',''),('C',''),('D',''),('E',''),('F',''),('G',''),('H','')]+[(c,'Mid') for c in 'mnopqr']+[(c,'Low') for c in 'uvwxyz']+[('1','End'),('2','End')]
json.dump({'timers':[{'id':i+1,'name':n,'duration_seconds':60,'type':'countdown','service_id':1,'group_name':g} for i,(n,g) in enumerate(names)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':P,'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
START='ABCDEFGHmnopqruvwxyz12'
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1440,'height':760}); g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(4000); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); g.wait_for_timeout(1200)
    order=lambda s='#preview-list .preview-card':g.evaluate("s=>[...document.querySelectorAll(s)].map(e=>timers.find(t=>t.id==e.dataset.id).name).join('')",s)
    card=lambda n:g.locator(f'.preview-card[data-id="{[x for x,_ in names].index(n)+1}"]').bounding_box(); lst=lambda:g.locator('#preview-list').bounding_box()
    line=lambda:g.evaluate("(()=>{const l=document.getElementById('drop-line');if(l.hidden)return null;const r=l.getBoundingClientRect();return [r.x,r.y,r.width,r.height]})()"); top=lambda v:g.evaluate("v=>{document.getElementById('preview-list').scrollTop=v}",v)
    def grab(name,where='.group-box'):
        h=g.locator(f'{where}[data-group="{name}"] .group-head'); h.scroll_into_view_if_needed(); g.wait_for_timeout(150); r=h.bounding_box(); g.mouse.move(r['x']+30,r['y']+8); g.mouse.down(); g.mouse.move(r['x']+36,r['y']+13,steps=2)
    def to(x,y): g.mouse.move(x,y,steps=6); g.mouse.move(x+1,y); g.wait_for_timeout(80)
    def drop(): g.mouse.up(); g.wait_for_timeout(350)
    def reset(): g.evaluate("s=>{reorderTop([...s].map(n=>timers.find(t=>t.name===n)));saveOrder();renderAll()}",START); top(0); g.wait_for_timeout(200)
    ok('starts as it should',order()==START,order()); n=sum(abs(card(c)['y']-card('A')['y'])<3 for c in 'ABCDEFGH'); two='ABCDEFGH'[n]; print('    in a row:',n)
    grab('Mid'); g.evaluate("1"); a,c=card('A'),card(two); y=(a['y']+a['height']+c['y'])/2; to(a['x']+90,y); l=line(); g.screenshot(path=T+'/gd1.png'); ok('between two rows: a line across',l and l[3]<=5 and l[2]>n*100 and abs(l[1]+2-y)<=3,(l,y)); drop(); ok('and it lands between them',order()==START[:n]+'mnopqr'+START[n:8]+START[14:],order()); ok('Timer Controls the same',order('#control-rows .control-row')==order())
    reset(); grab('Mid'); a=card('A'); to(a['x']+a['width']*1.6,a['y']+8); l=line(); ok('top of the first row: a line above everything',l and l[3]<=5 and l[1]<=a['y'],(l,a)); drop(); ok('and it is first',order()=='mnopqrABCDEFGHuvwxyz12',order())
    reset(); grab('Mid'); q=card('B'); to(q['x']+12,q['y']+q['height']/2); l=line(); ok('middle of a slide: still beside it, as before',l and l[2]<=5,l); drop(); ok('lands there',order()=='AmnopqrBCDEFGHuvwxyz12',order())
    reset(); grab('End'); far=g.evaluate("document.getElementById('preview-list').scrollTop"); ok('the last group is out of view of the first row',far>150,far); L=lst(); to(L['x']+140,L['y']+12); g.wait_for_timeout(1700); now=g.evaluate("document.getElementById('preview-list').scrollTop"); ok('it scrolls to the top by itself',now<=1,now); l=line(); ok('with a line at the top',l and l[3]<=5,l); g.screenshot(path=T+'/gd2.png'); to(L['x']+144,L['y']+13); drop(); ok('from the very bottom to the very top',order()=='12'+START[:-2],order())
    grab('End'); L=lst(); to(L['x']+140,L['y']+L['height']-8); g.wait_for_timeout(1900); to(L['x']+144,L['y']+L['height']-9); drop(); ok('and all the way down again',order()==START,order())
    g.wait_for_timeout(300); s=g.evaluate("document.getElementById('preview-list').scrollTop"); g.wait_for_timeout(300); ok('it stops scrolling after letting go',s==g.evaluate("document.getElementById('preview-list').scrollTop") and line() is None and not g.evaluate('scrolling'))
    top(0); g.wait_for_timeout(200); r=card('H'); q=card('A'); g.mouse.move(r['x']+60,r['y']+40); g.mouse.down(); g.mouse.move(r['x']+70,r['y']+46,steps=2); to(q['x']+12,q['y']+50); drop(); ok('one slide moves as before',order()=='HABCDEFG'+START[8:],order())
    g.keyboard.press('Meta+a'); g.wait_for_timeout(200); ok('Cmd+A picks every slide of the tab',g.evaluate('Clip.picked()')==22,g.evaluate('Clip.picked()')); g.screenshot(path=T+'/gd3.png'); g.keyboard.press('Escape'); g.wait_for_timeout(150); ok('Esc lets them go',g.evaluate('Clip.picked()')==0)
    g.click('#f-name'); g.keyboard.type('abc'); g.keyboard.press('Meta+a'); ok('while typing it picks the words, not the slides',g.evaluate("[Clip.picked(),document.activeElement.selectionEnd-document.activeElement.selectionStart]")==[0,3]); g.fill('#f-name','')
    g.reload(); g.wait_for_timeout(900); ok('kept',order()=='HABCDEFG'+START[8:],order()); ok('nothing went on the big screen',json.load(urllib.request.urlopen(U+'api/live'))['timer'] is None); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
