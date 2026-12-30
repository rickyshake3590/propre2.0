# Pairing with the buttons in the settings: the Mac that joins asks about the slides and links by itself
import sys,time; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
P=Pair(R,T+'/d3',3350,[mk(1,'Main one')],[{'id':1,'name':'S'}],[mk(1,'Old',uid='f'*16)]); A,B=P.a,P.b; A.call('link/leave',{}); B.call('link/leave',{}); B.call('link/forget',{}); time.sleep(.5)
try:
  with sync_playwright() as w:
    br=w.chromium.launch(); er=[]
    def page(m):
        g=br.new_context(viewport={'width':1300,'height':900}).new_page(); g.on('pageerror',lambda e:er.append(m.name+str(e))); g.set_default_timeout(4000); g.route('**/api/output*',lambda r:r.abort()); g.goto(f'http://127.0.0.1:{m.p}/'); return g
    a,b=page(A),page(B); time.sleep(1.2); ok('no box before pairing',not a.is_visible('#live-switch')); word=lambda g:g.inner_text('#live-word'); names=lambda m:[t['name'] for t in m.call('timers')]
    def sett(g): g.click('#output-gear'); g.click('#set-tab-link'); time.sleep(.3)
    sett(a); a.click('#link-start'); time.sleep(.4); code=a.inner_text('#link-show'); ok('waiting: not called linked',word(a)=='NO LINK',word(a)); a.screenshot(path=T+'/p0.png'); sett(b); b.fill('#link-code',code); b.click('#link-form button'); time.sleep(2)
    ok('asks about the slides','Sync the slides first' in (b.inner_text('#app-modal') if b.is_visible('#app-modal') else ''),b.inner_text('#link-note')); b.screenshot(path=T+'/p1.png'); b.locator('#modal-actions .btn',has_text='Get theirs').click(); time.sleep(.5); b.screenshot(path=T+'/p2.png'); b.get_by_role('button',name='Get',exact=True).click(); time.sleep(1.5)
    ok('same slides, linked',names(B)==['Main one'] and word(b)==word(a)=='LINKED',(names(B),word(b),word(a))); ok('no question left',not b.is_visible('#app-modal')); b.screenshot(path=T+'/p3.png'); b.keyboard.press('Escape'); b.click('#live-switch'); time.sleep(.8); b.screenshot(path=T+'/p4.png'); ok('unlinked',word(b)=='UNLINKED'); ok('the other one says so','Other Mac unlinked' in a.inner_text('#link-chip'),a.inner_text('#link-chip'))
    b.reload(); time.sleep(1.5); ok('stays unlinked after opening again',word(b)=='UNLINKED' and not b.is_visible('#app-modal'))
    sett(b); b.click('#link-leave'); time.sleep(1); ok('unpaired',not b.is_visible('#live-switch')); b.click('#link-again'); time.sleep(2.5); ok('pair again: links by itself',word(b)=='LINKED',(word(b),b.inner_text('#link-state'))); ok('no errors',not er and not P.err,(er,P.err)); br.close()
finally: P.stop()
print('fails',f)
