# The page or the list moves by itself just before the press: what came under the mouse must not be shown
import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; d=T+'/s2'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3281/'
json.dump({'timers':[{'id':i,'name':f'S{i}','duration_seconds':300,'type':'countdown','service_id':1} for i in range(1,31)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3281','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
live=lambda:(json.load(urllib.request.urlopen(U+'api/live'))['timer'] or {}).get('id')
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); g=b.new_page(viewport={'width':1400,'height':760}); g.route('**/api/output*',lambda r:r.abort()); g.goto(U); g.wait_for_timeout(900); bar="h=>{document.getElementById('screen-alert').hidden=h}"
    under=lambda x,y:g.evaluate("([x,y])=>{const c=document.elementFromPoint(x,y)?.closest('.preview-card,.control-row');return c&&+c.dataset.id}",[x,y]); wrong=[]; n=0
    for liv in(5,8,11):
        for dy in range(200,740,36):
            g.evaluate(bar,True); g.evaluate(f"selectTimer({liv})"); g.wait_for_timeout(120); g.evaluate("i=>{const l=document.getElementById('preview-list'),c=l.querySelector(`[data-id=\"${i}\"]`);l.scrollTop+=c.getBoundingClientRect().bottom-l.getBoundingClientRect().bottom+8}",liv); g.wait_for_timeout(300)
            x=560; aim=under(x,dy); g.mouse.move(x,dy); g.evaluate(bar,False); g.wait_for_timeout(40); now=under(x,dy); g.mouse.click(x,dy); g.wait_for_timeout(130); L=live(); n+=1
            if L not in(liv,aim): wrong.append((f'live {liv}, aimed {aim}, under the mouse {now}, shown {L}'))
    ok(f'{n} clicks as the bar comes in and the list scrolls: never a slide that was not aimed at',not wrong,wrong[:6]); g.evaluate(bar,True); g.wait_for_timeout(400)
    # a quick double click on a slide at the lower edge: the first click shows it and may scroll the list
    bad=[]
    for k in range(8):
        g.evaluate("document.getElementById('preview-list').scrollTop=0;selectTimer(1)"); g.wait_for_timeout(320); y=g.evaluate("document.getElementById('preview-list').getBoundingClientRect().bottom")-4-k*7; aim=under(560,y)
        if aim is None: continue
        g.mouse.move(560,y); g.mouse.click(560,y); g.wait_for_timeout(90); g.mouse.click(560,y); g.wait_for_timeout(200); L=live(); 
        if L!=aim: bad.append((aim,L))
        g.keyboard.press('Escape')
    ok('double click at the lower edge shows only that slide',not bad,bad); b.close()
finally: p.terminate()
print('fails',f)
