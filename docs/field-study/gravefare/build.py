"""Assemble the bilingual, offline narrative reader from the current game assets."""
import base64
import csv
import json
from pathlib import Path
import re

BASE=Path(__file__).resolve().parent
ROOT=BASE.parents[2]

def sections(name):
    pages=[]
    for part in (BASE/name).read_text().strip().split('\n\n'):
        header, lead, *lines = part.splitlines()
        assert header.startswith('@'),header
        t,en,zh,*pic=header[1:].split('|')
        blocks=[]
        n=int(t[-1]) if t[-1].isdigit() else 0
        p=dict(t=t,title=[en,zh],lead=lead.split('|'),pic=pic[0] if pic else '',blocks=blocks,n=n,ab=[])
        it=iter(lines)
        for line in it:
            sign=line[0]
            if sign not in '#>=!?+':
                text=line.split('|')
                assert len(text)==2,line
                blocks.append(['p',*text])
                continue
            text=line[1:].split('|')
            assert len(text)==2,line
            if sign=='=':
                p['place']=[v.split(',') for v in text]
                assert [len(a) for a in p['place']]==[7,7]
            elif sign=='!':p['metric']=text
            elif sign in '?+':
                p['ab'].append(dict(h=text,b=next(it).split('|')))
                if sign=='?':blocks.append(['?'])
            else:blocks.append([sign,*text])
        pages.append(p)
    return pages

def lines():
    result=[]
    with (BASE/'dialogue.tsv').open(encoding='utf-8-sig') as f:
        for r in csv.DictReader(f,delimiter='\t'):
            result.append(dict(chapter=int(r['chapter']),order=int(r['order']),id=r['id'],seconds=r['seconds'],speaker=r['speaker'],line=[r['en'],r['zh']],dir=[r['direction_en'],r['direction_zh']],extra=bool(r['direction_en'])))
    assert len(result)==len({r['id'] for r in result})==72
    ref=[]
    for file in ('game/induction/last_train_story.gd','game/greyline/through/mail_run.gd'):
        for order,seq in re.findall(r'\n\s*(\d+): \[(.*?)\n\s*\],',(ROOT/file).read_text(),re.S):
            for key,sec,role in re.findall(r'Beat.new\(\s*"(\w+)",\s*([\d.]+),\s*&"\w+",\s*&"(\w+)"',seq):
                ref.append((int(order),key,sec,dict(driver='Lan',child='Kit',seven='Seven')[role]))
    assert len(ref)==64 and ref==[(r['order'],r['id'],r['seconds'],r['speaker']) for r in result if not r['extra']]
    return result

def fixed(t,title,lead,notes,n=0):
    return dict(t=t,title=title,n=n,lead=lead,blocks=[['>',*a] for a in notes])

def render():
    story=sections('book.txt')
    routes=sections('layout.txt')
    plans=sections('plans.txt')
    after=sections('end.txt')
    index=fixed('Index',['A reader’s route','从海湾到末班车'],['Read from the tide floor up. Each chapter pairs a scene with its playable route. The recording sheets at the back contain spoilers.','从潮底读起。每一章的故事与路线相邻，书末附带完整剧透的对白台本。'],[
        ['A proposal for the next revision of GRAVEFARE. The illustrations are existing in-game backdrops. New encounters, outcomes and recordings are design work.','《冥票》下一版创作提案。画面取自现有游戏背景。新遭遇、分支与对白为设计稿，尚待游戏实现与录制。']])
    pages=[story[0],index]
    for p in story[1:]:
        pages.append(p)
        if p['t'].startswith('Act'):pages.extend((routes[p['n']-1],plans[p['n']-1]))
    pages.append(fixed('Choices',['One night, thirty-two routes','一夜，三十二种走法'],['Choose one action at each stop. The five letters below record the run from west to east. They have no effect on a game save.','每站选一项。下方五个字母依次记录五关的走法。这里的推演独立于游戏存档。'],[
        ['The paper edition shows one example. In the offline reader select either entry on each row to recalculate the final encounter. All five switches remain editable.','纸版显示一例。离线交互版中，点选任意一行即可重算末战，五个选择都能随时更改。'],
        ['The bridge and the rescue stay possible on every route. The cost moves between visibility, exposure, the mother’s behaviour and the time spent under fire.','所有路线都能过桥和救人。代价体现在视野、站位、母兽行为和守桥时长。']]))
    pages.extend(after)
    titles=[['Belfry calls','钟楼通话'],['The furnace line','炉房通话'],['Dead letters','退信'],['The recorded knock','刻下的敲击'],['A place by the glass','靠窗的位置'],['Eight additional takes','八条新增录音']]
    leads=[
      ['Keep the knock under Lan’s voice. Let the bell sound before Seven says “There.”','把敲击压在许岚的声音下面。钟先响，再让七号说“听见了吧”。'],
      ['Record both valve orders. A run plays either 21 or 22. The last line is interrupted by the coupling.','两种阀序都录。单局只播 21 或 22。最后一句让挂钩声打断。'],
      ['Let the words “the whole shift” land before the child speaks. Hold the letter by the unpainted corner.','“一整班人”说完再让孩子开口。手指捏住纸上没画过的那一角。'],
      ['Play 42 as the needle catches, before the loaded test. Unclip the drum only when the player has a trace.','刻针挂上时播 42，随后才带载试抬。玩家拿到刻线后才能取筒。'],
      ['Record the four lines of 53 without the radio filter. Let the last knocks travel through glass.','53 的四句改收车内近声，去掉无线电滤镜。最后的敲击要透过玻璃。'],
      ['Add these moments to the specified sequence. The times are targets. Leave the existing knock and lamp markers on their own local clocks.','按下面的节点插入演出。时长为目标值，敲击和灯光保留各自的局部时间。']]
    notes=[
      ['Seven speaks like a tradesman on a bad line. Lan always leaves room for a reply.','七号像在嘈杂线上报工的技工。许岚说完总给对方留半拍。'],
      ['The reunion is real. Remove the old journey-end cue and show the blocked freight points.','重逢是真的。去掉旧版终章收束，接上货线被堵的画面。'],
      ['Do not lock the exchange to a particular switch. The first and second switches can trade places.','对白绑定第几次扳动，不绑定某一侧开关。两岔顺序可以交换。'],
      ['Knocks at 2.66, 2.90 and 3.20 seconds inside code. The mother’s voice remains in the prologue.','在 code 句内 2.66、2.90、3.20 秒敲铜。母亲本人的台词只放在序幕。'],
      ['Glass at 2.62, 2.86 and 3.16 seconds inside answerme. Seat lamp at 1.50 seconds inside fortyeight.','在 answerme 句内 2.62、2.86、3.16 秒敲玻璃。fortyeight 句内 1.50 秒亮座灯。'],
      ['Use both spoken and captioned testimony. A skipped sequence leaves the corrected manifest visible on the results screen.','证词配字幕。跳过演出后，结算页仍完整显示纠正过的清单。']]
    for i,title in enumerate(titles):
        pages.append(fixed('Script',title,leads[i],[notes[i]],i+1))
    vo=lines()
    art={name:'data:image/png;base64,'+base64.b64encode((ROOT/'assets/client/seven'/f'{name}.png').read_bytes()).decode('ascii') for name in set(p.get('pic') for p in pages) if name}
    payload=json.dumps(dict(pages=pages,vo=vo,art=art),ensure_ascii=False,separators=(',',':')).replace('</','<\\/')
    out=BASE/'GRAVEFARE.html'
    out.write_text((BASE/'reader.html.in').read_text().replace('__BOOKDATA__',payload).replace('__FLOORS__',(BASE/'floorplans.js').read_text()))
    print('BUILT',out.name,'pages',len(pages),'lines',len(vo),'art',len(art))

if __name__=='__main__':render()
