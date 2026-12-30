# The Sync button in the header, and pulled cables, with both dashboards open
import sys,time; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
P=Pair(R,T+'/d5',3480,[mk(1,'Main'),mk(2,'Two')],[{'id':1,'name':'S'}],[mk(1,'Main',uid='e'*16)]); A,B=P.a,P.b; time.sleep(.5)
try:
  with sync_playwright() as w:
    br=w.chromium.launch(); er=[]
    def page(m,wd=1300):
        g=br.new_context(viewport={'width':wd,'height':800}).new_page(); g.on('pageerror',lambda e:er.append(m.name+str(e))); g.set_default_timeout(4000); g.route('**/api/output*',lambda r:r.abort()); g.goto(f'http://127.0.0.1:{m.p}/'); return g
    a,b=page(A),page(B,1024); time.sleep(1.5); word=lambda g:g.inner_text('#live-word'); chip=lambda g:g.inner_text('#link-chip') if g.is_visible('#link-chip') else ''
    for g,m in((a,A),(b,B)):
        if word(g)!='LINKED': m.call('link/live',{'on':1})
    time.sleep(1.2); ok('linked, one short word',word(a)==word(b)=='LINKED' and chip(a)=='Unsynced' and a.locator('#link-chip svg').count()==1,(word(a),word(b),chip(a),chip(b))); a.screenshot(path=T+'/n1.png'); b.screenshot(path=T+'/n2.png')
    a.click('#link-chip'); time.sleep(.3); a.screenshot(path=T+'/n3.png'); ok('asks which way','Sync slides' in a.inner_text('#app-modal')); a.locator('#modal-actions .btn',has_text='Send mine').click(); time.sleep(.3); a.click('#pick-ok'); time.sleep(2)
    n=lambda m:sorted(t['name'] for t in m.call('timers')); ok('same slides',n(A)==n(B),(n(A),n(B))); ok('says it',True if 'Sent' in a.inner_text('#toast') else False,a.inner_text('#toast')); ok('both say Synced',chip(a)==chip(b)=='Synced',(chip(a),chip(b))); a.screenshot(path=T+'/nl5.png'); a.click('#link-chip'); time.sleep(.3); ok('pressing it answers','same slides' in a.inner_text('#toast') and not a.is_visible('#app-modal'))
    a.locator('.preview-card').nth(1).click(); time.sleep(.8); ok('click goes across',b.evaluate("getShownTimer().name")=='Two'); P.cable=False; time.sleep(4.5); ok('cable out',word(a)=='NO LINK' and chip(a) in('● No cable','● Searching…','● Not found'),(word(a),chip(a))); a.screenshot(path=T+'/n4.png'); b.locator('.preview-card').nth(0).click(); time.sleep(.5); P.cable=True; time.sleep(5); s=lambda g:g.evaluate("getShownTimer().name"); ok('cable back: the newest click wins, by itself',s(a)==s(b)=='Main' and word(a)=='LINKED',(s(a),s(b),word(a)))
    a.click('#live-switch'); [time.sleep(.2) for _ in range(20) if chip(a)!='Synced' or chip(b)=='Synced']; ok('other Mac is told',chip(b)=='● Other Mac unlinked' and chip(a)=='Synced',(chip(a),chip(b))); a.screenshot(path=T+'/nl6.png'); ok('no errors',not er and not P.err,(er,P.err)); br.close()
finally: P.stop()
print('fails',f)
