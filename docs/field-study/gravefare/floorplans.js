// Schematic plans use a shared 720 by 310 drawing grid. Vertical breaks are marked separately.
const layouts=[
{
 rooms:'M42 266V49H286V91H92V204H341V243H92V266Z M247 37H328V151H395V26H630V103H451V205H270V104H247Z M396 87H439V172H674V273H588V214H396Z',
 wet:[[100,105,540,85],[80,258,470,39]],
 rails:['M28 243H686'],
 points:[[119,223],[64,131],[198,69],[300,68],[522,65],[627,234]],
 a:'M119 223H64V69H300V171H414V68H522',
 b:'M522 65H442V191H627V234',
 threats:[[102,257,151,217],[327,119,291,152],[465,124,488,70],[647,137,587,191]],
 cover:[[142,201,18,15],[69,94,16,19],[212,71,26,12],[348,153,21,12],[458,37,32,13],[565,68,17,28],[504,181,21,12],[608,216,12,25]],
 labels:[[219,287,'DEPARTING TRAIN','驶离的客车'],[195,146,'FLOOD','水区'],[537,260,'SOUTH','南岸'],[660,40,'+6 m','+6 米']],
 names:['Coach / Elbow / Fuse / Winch / Relay / Exit','客车 / 转角 / 分电 / 绞盘 / 中继 / 出口']
},
{
 rooms:'M50 137H120V34H493V112H609V134H689V182H609V204H493V278H120V183H50Z',
 wet:[[160,105,262,106]],
 rails:['M89 160H148V59H456V248H148V160','M407 79L201 230'],
 points:[[84,160],[254,62],[235,248],[462,158],[562,156],[649,155]],
 a:'M84 160H146V62H437L235 248H462V158H649',
 b:'M84 160H146V248H235L365 63H460V158H649',
 threats:[[298,21,266,72],[508,235,441,238],[173,192,175,251],[501,76,416,73]],
 cover:[[196,46,15,27],[334,66,27,12],[190,228,13,25],[346,248,35,13],[448,103,18,16],[495,139,15,18],[520,165,15,17]],
 labels:[[228,134,'COOLING JACKET','冷却夹套'],[384,53,'+8 m','+8 米'],[405,275,'−4 m','−4 米'],[651,207,'ORE LINE','矿线']],
 names:['Fork / High / Low / Return / Latch / Station','分流 / 高阀 / 低阀 / 回水 / 门锁 / 站台']
},
{
 rooms:'M39 121H115V28H591V126H689V190H494V274H115V191H39Z',
 wet:[[39,39,50,50],[533,219,150,54]],
 rails:['M44 159H684','M128 60H572','M131 242H484','M208 60V240M441 60V240'],
 points:[[62,155],[157,155],[209,61],[440,244],[538,155],[653,155]],
 a:'M62 155H653',
 b:'M157 155H209V61H440V244H483V155H653',
 threats:[[166,27,208,85],[293,279,287,235],[395,100,325,153],[582,197,530,156]],
 cover:[[183,96,15,38],[244,42,27,11],[300,63,58,13],[289,121,48,15],[231,183,50,14],[377,232,18,19],[407,175,17,26],[479,106,26,17],[586,132,22,14]],
 labels:[[70,103,'REEF','贝床'],[640,52,'RACK →','卸货架 →'],[608,256,'PEN','暂养箱'],[327,207,'MAIL ROAD','邮轨']],
 names:['Coupling / Escort / West / East / Raft / Lift','挂钩 / 护送 / 西岔 / 东岔 / 卵筏 / 邮梯']
},
{
 rooms:'M37 41H571V117H679V177H575V276H118V103H37Z M197 102V207H499V102Z M269 112H441V225H269Z M332 73H386V127H332Z',
 wet:[[220,111,42,77],[454,120,35,70],[18,214,77,60]],
 rails:['M69 67H536V235H312L287 192','M338 94V217M376 94V217'],
 points:[[71,71],[531,235],[292,177],[410,182],[358,131],[642,148]],
 a:'M71 71H149V240H531L435 192H292V149H410V182',
 b:'M410 182H358V68H546V148H642',
 threats:[[104,178,149,141],[586,218,534,200],[205,140,285,162],[483,124,417,158]],
 cover:[[179,119,14,41],[196,224,43,18],[440,229,21,24],[523,174,26,12],[367,199,38,15],[297,126,20,15],[432,73,34,14],[552,133,22,15]],
 labels:[[231,28,'BAKERY  0 m','面包铺  0 米'],[295,294,'OLD STREET  −12 m','旧街  −12 米'],[632,102,'GRATE','回程栅'],[82,293,'TIDE','外海']],
 names:['Entry / Buffer / Shoe / Test / Freight lift / Grate','入口 / 车挡 / 止逆靴 / 试索 / 货梯 / 格栅']
},
{
 rooms:'M38 224H99V36H348V107H502V27H621V169H688V249H512V197H349V263H38Z',
 wet:[[353,208,142,69],[26,61,61,121],[573,251,125,36]],
 rails:['M220 237H335L560 173H677','M555 48V183'],
 points:[[70,240],[183,68],[304,157],[471,145],[562,83],[632,203]],
 a:'M70 240H129V68H305V157H471L562 83V203H632',
 b:'M70 240H210L304 157',
 threats:[[224,15,190,62],[362,98,380,154],[461,225,436,148],[628,117,558,129]],
 cover:[[125,119,24,15],[251,72,29,14],[194,206,18,23],[331,164,18,18],[375,124,19,29],[431,151,17,25],[518,78,12,35],[600,172,12,16],[648,210,23,12]],
 labels:[[49,110,'PIT','井下'],[427,258,'BRIDGE ↓','桥 ↓'],[572,18,'BELL ↑','钟 ↑'],[640,279,'WALL','城墙']],
 names:['Lookout / Brake / Cradle / Shield / Lever / Deck','瞭望 / 制动 / 筒座 / 钢盾 / 拉杆 / 车尾']
}];
function floor(p){
 const s=layouts[p.n-1], key='grid'+p.n;
 const road=(d,c,w,more='')=>'<path d="'+d+'" stroke="'+c+'" stroke-width="'+w+'" fill="none" stroke-linejoin="round" '+more+'/>';
 let shape='<defs><pattern id="'+key+'" width="20" height="20" patternUnits="userSpaceOnUse">'+road('M0 20V0H20','#26474b',1)+'</pattern></defs><path fill="url(#'+key+')" d="M0 0H720V310H0Z"/>';
 shape+='<path fill="#344c4c" fill-rule="evenodd" stroke="#b7c2ac" stroke-width="2" d="'+s.rooms+'"/>';
 for(const [x,y,w,h] of s.wet){
    shape+='<rect fill="#145960" x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'" opacity=".8"/>';
    for(let k=y+6;k<y+h;k+=10)shape+=road('M'+x+' '+k+'h'+w,'#25818a',1);
 }
 for(const d of s.rails)shape+=road(d,'#0d2428',12)+road(d,'#8da29b',10,'stroke-dasharray="2 8"');
 for(const [x,y,x2,y2] of s.threats){
   shape+=road('M'+x+' '+y+' L'+x2+' '+y2,'#ff9076',2,'stroke-dasharray="3 4"');
   shape+='<path fill="#ff8668" d="M'+x+' '+y+'l-7 12h14z"/>';
 }
 shape+=road(s.a,'#eeca7b',4)+road(s.b,'#a4f8ef',4,'stroke-dasharray="8 4"');
 for(const [x,y,w,h] of s.cover)shape+='<rect fill="#152629" stroke="#d3d3ba" stroke-width="1.5" x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'"/>';
 for(const [x,y,en,cn] of s.labels)shape+='<text text-anchor="middle" font-size="12" font-weight="600" fill="#e2ebdf" x="'+x+'" y="'+y+'">'+l(en,cn)+'</text>';
 s.points.forEach(([x,y],i)=>{shape+='<circle fill="#f4e5bf" stroke="#0b2729" stroke-width="2.5" cx="'+x+'" cy="'+y+'" r="15"/><text text-anchor="middle" font-size="13" font-weight="700" fill="#163135" x="'+x+'" y="'+(y+4.6)+'">'+pad(i+1)+'</text>'});
 const legend=[['Outward','High first','Mail cart','Descent','West route'],['Return','Low first','One escort path','Ascent','Shortcut']];

 const cn=[['去程','先高阀','邮车','下行','西翼'],['回程','先低阀','护送一例','上行','捷径']];
 return '<div class="plan tactical"><svg viewBox="0 0 720 310" role="img" aria-label="'+text(s.names)+'">'+shape+'</svg><div class="legend"><span>━ '+l(legend[0][p.n-1],cn[0][p.n-1])+'</span><span>┄ '+l(legend[1][p.n-1],cn[1][p.n-1])+'</span><span>▲ '+l('Threat','敌口')+'</span><span>▭ '+l('Cover','掩体')+'</span><span>'+l('Not to scale','示意比例')+'</span></div></div><div class="keys">'+text(s.names).split(' / ').map((a,i)=>'<span><b>'+pad(i+1)+'</b> '+a+'</span>').join('')+'</div>'
}
