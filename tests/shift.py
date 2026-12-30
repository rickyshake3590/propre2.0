# The red bar comes in just before the press: the slide that moved under the mouse must not be shown
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/sf'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); mk=lambda i:{'id':i,'name':f'S{i}','duration_seconds':300,'type':'countdown','service_id':1}
json.dump({'timers':[mk(i) for i in range(1,10)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w')); U='http://127.0.0.1:3293/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3293','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o'},stdout=subprocess.DEVNULL); time.sleep(.8)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
live=lambda:(json.load(urllib.request.urlopen(U+'api/live'))['timer'] or {}).get('id')
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); g=b.new_page(viewport={'width':1400,'height':900}); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); g.wait_for_timeout(1000)
    bar="h=>{document.getElementById('screen-alert').hidden=h}"; g.evaluate(bar,True); g.wait_for_timeout(600)
    r=g.locator('.preview-card[data-id="4"]').bounding_box(); x,y=r['x']+60,r['y']+8; g.mouse.move(x,y); under=lambda:g.evaluate("([x,y])=>{const c=document.elementFromPoint(x,y).closest('.preview-card');return c&&+c.dataset.id}",[x,y]); a=under()
    g.evaluate(bar,False); g.mouse.click(x,y); c=under(); g.wait_for_timeout(300); ok(f'aimed at {a}, {c} came under the mouse: not shown',a==4 and c==1 and live()!=1,(a,c,live()))
    g.wait_for_timeout(500); g.mouse.click(x,y+45); g.wait_for_timeout(300); ok('a moment later a click works as always',live()==4,live()); b.close()
finally: p.terminate()
print('fails',f)
