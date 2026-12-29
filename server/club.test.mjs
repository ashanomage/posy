import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {canEnter, rank, lockedValue, advance, createClub} from './club.mjs';
const t=1800000000000, hold=1800000, week=604800000;
const meta={one:true,made:true,coin:{name:'Example',symbol:'ABC',supply:1e6},legs:['a','b','c'].map(address=>({address}))};
const launch={coin:'0x01',quote:'0x02',pool:'x',t};
test('campaign window, three actual selections, no repeated assets, hidden dust or single-basket shortcuts',()=>{
  assert.ok(canEnter(launch,meta,t));
  for(const x of [{...meta,made:false},{...meta,one:false},{...meta,legs:[{address:'a'},{address:'b'},{address:'c',speck:true}]},{...meta,legs:[...meta.legs.slice(0,2),meta.legs[0]]}])
    assert.equal(canEnter(launch,x,t),false);
  for(const n of [-1,week]) assert.equal(canEnter({...launch,t:t+n},meta,t),false);
});
function row(address,at,cap=50000){
  return advance(null,{block:1,at,cap,address,holders:20,buys:5,sells:1,liquidity:2500,factor:1},[],t+week);
}
test('rank by first crossing, a dip moves everyone up, re-entry starts in last place',()=>{
  const a=row('A',t),b=row('B',t+1000,95000),c=row('C',t+2500,51000),d=row('D',t+3100);
  const order=x=>rank([c,d,x,b]).map(x=>x.address).join('');
  assert.equal(order(a),'ABCD');
  const out=advance(a,{...a,block:2,at:t+4000,cap:49999.99},[],t+week);
  assert.equal(order(out),'BCD');
  const back=advance(out,{...a,block:3,at:t+6500},[],t+week);
  assert.equal(order(back),'BCDA');assert.equal(back.streak.since,t+6500);
});
test('same-block dip and recovery, event order, USD-only moves, and gaps',()=>{
  const a=row('A',t);
  const swaps=[{t:t+5000,block:2,log:2,price:49000},{t:t+5000,block:2,log:5,price:51000}];
  const b=advance(a,{...a,at:t+5100,block:2},swaps,t+week);
  assert.equal(b.streak.since,t+5000);
  const other=advance(null,{...b,address:'B'},[{...swaps[1],log:4}],t+week);
  assert.equal(rank([b,other])[0].address,'B');
  const c=advance(b,{...b,block:3,at:t+6000,cap:47000},[],t+week);
  assert.equal(c.streak,null);
  const d=advance(b,{...b,block:4,at:t+hold},[],t+week);
  assert.equal(d.finished,null);assert.equal(d.streak.since,t+hold);
});
test('the clock alone cannot award a prize, verified criteria lock a completed run',()=>{
  const a=row('A',t), ready={...a,at:t+hold-1000};
  const next=x=>advance(ready,{...a,at:t+hold,block:2,...x},[],t+week);
  for(const x of [{at:t+hold-1},{holders:19},{buys:0},{sells:0},{liquidity:2499.99},{liquidity:null},{cap:49999}]) assert.equal(next(x).finished,null);
  const done=next({});
  assert.equal(done.finished,t+hold);
  assert.equal(advance(done,{...a,cap:1,block:3,at:t+hold+50},[],t+week),done);
  assert.equal(advance(ready,{...a,at:t+hold,block:2},[],t+hold-1),ready);
});
test('locked liquidity valuation treats inverted pair order symmetrically',()=>{
  const range=[launch.quote,0,0,-100000,10n**21n];
  const x=lockedValue(launch,range,2,100);
  assert.ok(x>2500);assert.ok(Math.abs(x-lockedValue({...launch,coin:'0x03'},range,2,100))<1e-7);
});
test('SQLite persists first hits, rank, campaign date and final review through restarts',async()=>{
  const db=new DatabaseSync(':memory:');
  db.exec('CREATE TABLE launch(coin,quote,pool,t,block,log,meta); CREATE TABLE swap(pool,block,log,t,price,buy,q,a)');
  db.prepare('insert into launch values(?,?,?,?,?,?,?)').run('0x01','0x02','x',t,1,1,JSON.stringify(meta));
  db.exec("insert into swap values ('x',1,1,"+t+",.05,1,1,1),('x',1,2,"+t+",.05,0,1,1)");
  let now=t,cap=50000;
  const init=()=>createClub({db,clock:()=>now,blockTime:async()=>now,usd:()=>1,flagOf:()=>null,
    Q:{kv:{get:()=>({v:JSON.stringify({t:now})})}},market:async()=>({coin:{cap,price:.05,burned:0,holders:20}}),
    weights:async()=>({unpriced:false}),position:async()=>['0x02',0,0,-100000,10n**24n]});
  let club=init();await club.tick(1);
  assert.equal(club.board().rows[0].since,t);
  for(let i=1;i<=90;i++){now=t+i*20000;if(i===15)club=init();await club.tick(i+1)}
  assert.equal(club.board().rows[0].status,'review');
  assert.equal(club.board().start,t);
  db.exec("update club_run set decision='approved'");
  cap=1;now=t+week+100;
  assert.equal(init().board().rows[0].status,'winner');
  db.exec("update club_run set decision='rejected'");assert.deepEqual(init().board().rows,[]);
  db.close();
});
