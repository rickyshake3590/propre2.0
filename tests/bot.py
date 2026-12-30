import sys,time,json,subprocess,os,shutil
from playwright.sync_api import sync_playwright
from PIL import Image
R,T=sys.argv[1:3]; d=T+'/bt'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); U='http://127.0.0.1:3285/'
json.dump({'timers':[{'id':i,'name':f'Slide {i}','duration_seconds':300,'type':'countdown','service_id':1,'group_name':'G' if 4<i<10 else ''} for i in range(1,25)],'services':[{'id':1,'name':'One'}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3285','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l','PROPRE_OUTPUT_DATA':d+'/o','PROPRE_REMOTE_DATA':d+'/r'},stdout=subprocess.DEVNULL); time.sleep(.8)
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); g=b.new_page(viewport={'width':1512,'height':950}); g.goto(U); g.wait_for_timeout(900)
    M="""()=>{const o={};for(const s of ['.app-layout','#preview-list','#control-rows','.middle-panel']){const r=document.querySelector(s).getBoundingClientRect();o[s]=[Math.round(r.top),Math.round(r.bottom),'gap '+Math.round(innerHeight-r.bottom)]}
     for(const s of ['#preview-list','#control-rows']){const l=document.querySelector(s);l.scrollTop=1e6;const e=[...l.querySelectorAll('.preview-card,.control-row')].pop().getBoundingClientRect();o['last in '+s]='ends '+Math.round(innerHeight-e.bottom)+' above the bottom'}
     o.page=[document.documentElement.scrollHeight,innerHeight];return o}"""
    g.wait_for_timeout(300); print('open  ',g.evaluate(M)); g.screenshot(path=T+'/b1.png'); g.locator('header button').first.click(); g.wait_for_timeout(500); print('closed',g.evaluate(M)); g.screenshot(path=T+'/b2.png')
    g.wait_for_selector('#screen-alert:not([hidden])',timeout=15000); g.wait_for_timeout(300); print('closed+bar',g.evaluate(M)); g.evaluate("document.querySelectorAll('#preview-list,#control-rows').forEach(l=>l.scrollTop=0)"); g.wait_for_timeout(200); g.screenshot(path=T+'/b3.png'); 
    f=0
    def ok(n,c,x=''):
        global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
    for W,H in((1512,950),(1920,1080),(1440,860),(2560,1410)):
      for side in(True,False):
        g.set_viewport_size({'width':W,'height':H}); g.evaluate("o=>document.body.classList.toggle('no-side',!o)",side); g.wait_for_timeout(250)
        for l,c in(('#preview-list','.preview-card'),('#control-rows','.control-row')):
            top=g.evaluate("([l])=>{const e=document.querySelector(l);e.scrollTop=0;return 1}",[l]); g.wait_for_timeout(80); more=g.evaluate("l=>{const e=document.querySelector(l);return [e.classList.contains('has-more'),e.scrollHeight>e.clientHeight+45]}",l)
            e=g.evaluate("([l,c])=>{const x=document.querySelector(l);x.scrollTop=1e6;const k=[...x.querySelectorAll(c)].pop().getBoundingClientRect();return innerHeight-k.bottom}",[l,c]); g.wait_for_timeout(80); end=g.evaluate("l=>document.querySelector(l).classList.contains('has-more')",l)
            ok(f'{W}x{H} side {"open" if side else "closed"} {l}: fades when there is more, last one whole with room',more[0]>=more[1] and e>=40 and not end,(more,e,end))
        ok('   page itself never scrolls',g.evaluate("document.documentElement.scrollHeight<=innerHeight"))
    g.set_viewport_size({'width':1512,'height':950}); 
    for i in(9,17,24):
        g.evaluate(f"selectTimer({i})"); g.wait_for_timeout(250); z=g.evaluate("i=>['#preview-list .preview-card','#control-rows .control-row'].map(q=>{const e=document.querySelector(q+`[data-id=\"${i}\"]`),r=e.getBoundingClientRect(),l=e.closest('#preview-list,#control-rows').getBoundingClientRect();return l.bottom-r.bottom})",i); ok(f'live slide {i} is clear of the soft edge in both lists',min(z)>=34,z)
    b.close()
finally: p.terminate()
o=Image.new('RGB',(1512*2+20,950),'white'); o.paste(Image.open(T+'/b2.png').convert('RGB'),(0,0)); o.paste(Image.open(T+'/b3.png').convert('RGB'),(1532,0)); o.save(T+'/bb.png')
print('fails',f)
