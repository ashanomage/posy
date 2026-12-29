// The API indexer is the only writer of the race clock. The browser never submits a score.
const HOLD = 30 * 60_000, WEEK = 7 * 86400_000, TARGET = 50_000, GAP = 30_000;
export function canEnter(l, m, start) {
  if (!l.coin || !l.pool || !m.one || !m.made || l.t < start || l.t >= start + WEEK) return false;
  // A single existing basket must not get credit for its constituents. Ignore automatic reward dust.
  const picks = new Set(m.legs.filter(x => !x.speck && !x.own && x.kind !== "rules").map(x => x.address.toLowerCase()));
  return picks.size >= 3 && picks.size <= 12;
}

// USD mark of both sides of the original, permanent One.sol range. Both assets have 18 decimals.
export function lockedValue(l, [pair,,, lower, liquidity], price, quoteUsd) {
  if (pair.toLowerCase() !== l.quote || !(price > 0 && quoteUsd > 0)) return null;
  const first = l.coin < l.quote, p = Math.sqrt(first ? price : 1 / price);
  const a = 1.0001 ** (Number(lower) / 2), b = 1.0001 ** ((Number(lower) + 200000) / 2);
  const z = Math.max(a, Math.min(p,b)), L = Number(liquidity) / 1e18;
  const x = L * (1/z - 1/b), y = L * (z - a);
  return (first ? x*price + y : y*price + x) * quoteUsd;
}

export function advance(old, sample, swaps, end) {
  if (old?.finished || old?.rejected || old?.block >= sample.block) return old;
  const { at, block, cap, factor, holders, liquidity, buys, sells } = sample;
  if (!Number.isFinite(cap) || !Number.isFinite(factor) || factor <= 0 || at > end) return old;
  const continuous = old && at - old.at <= GAP;
  let streak = continuous ? old.streak : null;
  // Replay *all* indexed swaps in log order. A sell and recovery within one polling interval still reset.
  for (const s of swaps) {
    if (s.price * factor < TARGET) streak = null;
    else if (!streak && s.t >= at-GAP && s.t <= at && (!old || s.t >= old.at))
      streak = { since:s.t, block:s.block, log:s.log };
  }
  if (cap < TARGET) streak = null;
  // A composite can cross on a change in a constituent or the HYPE/USD rate, without a coin trade.
  else streak ??= { since:at, block, log:2147483647 };
  const held = streak && at - streak.since >= HOLD;
  const finished = held && holders >= 20 && liquidity >= 2500 && buys > 0 && sells > 0 ? at : null;
  return { ...sample, streak, finished };
}

export function rank(rows) {
  return rows.filter(x => x.streak && !x.rejected).sort((a,b) =>
    Number(!!b.finished)-Number(!!a.finished) || (a.finished && b.finished ? a.finished-b.finished : 0) ||
    a.streak.since-b.streak.since || a.streak.block-b.streak.block || a.streak.log-b.streak.log ||
    a.launchBlock-b.launchBlock || a.launchLog-b.launchLog || a.address.localeCompare(b.address));
}

export function createClub({db, Q, market, weights, flagOf, blockTime, usd, position, clock=Date.now}) {
  db.exec(`CREATE TABLE IF NOT EXISTS club_window (id INTEGER PRIMARY KEY CHECK(id=1), start INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS club_run (coin TEXT PRIMARY KEY, data TEXT NOT NULL, decision TEXT CHECK(decision IN ('approved','rejected')), reviewed INTEGER);
    CREATE TABLE IF NOT EXISTS club_event (coin TEXT, t INTEGER, kind TEXT, data TEXT);`);
  db.prepare("INSERT OR IGNORE INTO club_window VALUES(1,?)").run(clock());
  const {start}=db.prepare("SELECT start FROM club_window").get(), end=start+WEEK;
  const launches=db.prepare("SELECT * FROM launch WHERE coin IS NOT NULL AND t>=? AND t<? ORDER BY block,log");
  const all=db.prepare("SELECT * FROM club_run");
  const write=db.prepare("INSERT INTO club_run(coin,data) VALUES(?,?) ON CONFLICT(coin) DO UPDATE SET data=excluded.data WHERE decision IS NULL");
  const event=db.prepare("INSERT INTO club_event VALUES(?,?,?,?)");
  const trades=db.prepare("SELECT block, log, t, price FROM swap WHERE pool=? AND block>? AND block<=? ORDER BY block,log");
  const counts=db.prepare("SELECT count(*) FILTER (WHERE buy=1) buys,count(*) FILTER (WHERE buy=0) sells FROM swap WHERE pool=? AND block<=? AND q>0 AND a>0");
  const states=()=>all.all().map(x=>({...JSON.parse(x.data),approved:x.decision==='approved',rejected:x.decision==='rejected'}));
  let busy=false, lastTry=0, lastBlock=-1, updated=0;
  const ranges=new Map();
  async function read(l,previous,block,at,rate) {
    const m=JSON.parse(l.meta);
    if (!canEnter(l,m,start) || previous?.finished || previous?.rejected) return;
    const [k,w]=await Promise.all([market(l),weights(l)]);
    const c=k.coin;
    if (w.unpriced || !c?.price || !(c.cap>=0) || c.cap==null) return;
    const cap=c.cap*rate, factor=cap/c.price;
    let liquidity=null;
    if (cap>=TARGET) {
      if (!ranges.has(l.coin)) ranges.set(l.coin,await position(l.coin));
      liquidity=lockedValue(l,ranges.get(l.coin),c.price, factor/(m.coin.supply-c.burned));
    }
    const sample={address:l.coin, name:m.coin.name, symbol:m.coin.symbol, image:m.coin.image,
      launchBlock:l.block,launchLog:l.log,at,block,cap,factor,holders:c.holders,liquidity,...counts.get(l.pool,block)};
    // Never use the last price of a later block to qualify this one.
    if (trades.get(l.pool,block,Number.MAX_SAFE_INTEGER)) return;
    const next=advance(previous,sample,trades.all(l.pool,previous?.block ?? l.block-1,block),end);
    if (!next || next===previous) return;
    const encoded=JSON.stringify(next);
    db.exec('BEGIN IMMEDIATE');
    try {
      if (write.run(l.coin,encoded).changes) {
        if (previous?.streak && previous.streak.since!==next.streak?.since)
          event.run(l.coin,at,'reset',encoded);
        if (next.streak && previous?.streak?.since!==next.streak.since)
          event.run(l.coin,at,'crossed',encoded);
        if (next.finished) event.run(l.coin,at,'review',encoded);
      }
      db.exec('COMMIT');
    } catch(e) { db.exec('ROLLBACK'); throw e; }
  }

  async function tick(block) {
    const now=clock();
    if (busy || now<start || now>end+GAP || now-lastTry<1800 || block<=lastBlock) return;
    busy=true;lastTry=now;
    try {
      const list=launches.all(start,end);
      if (!list.length) {updated=now;lastBlock=block;return;}
      const rate=usd();
      if (!(rate>0) || now-Number(Q.kv.get("d:base:")?.v ? JSON.parse(Q.kv.get("d:base:").v).t : 0)>120000) return;
      const at=await blockTime(block);
      if (at>now+5000 || now-at>GAP || at<start || at>end) return;
      const prev=new Map(states().map(x=>[x.address,x]));
      const result=await Promise.allSettled(list.map(l=>read(l,prev.get(l.coin),block,at,rate)));
      if (result.some(r=>r.status==='rejected')) console.warn('Club sampling incomplete',block);
      updated=at;lastBlock=block;
    } finally {busy=false;}
  }
  function board() {
    const now=clock(), closed=now>=end;
    const hidden=new Set(launches.all(start,end).filter(l=>flagOf(l)?.hidden).map(l=>l.coin));
    const rows=rank(states().filter(x=>!hidden.has(x.address) && (x.finished || (!closed && now-x.at<=GAP))));
    const winners=rows.slice(0,3).filter(x=>x.approved).length;
    return {start,end,now,updated,hold:HOLD,target:TARGET,closed,stale:!closed && now-updated>GAP,
      rows:rows.slice(0,winners===3 ? 3 : undefined).map((x,i)=>({
        address:x.address,name:x.name,symbol:x.symbol,image:x.image,cap:x.cap,holders:x.holders,
        liquidity:x.liquidity,buys:x.buys,sells:x.sells,since:x.streak.since,at:x.at,
        status:x.approved && i<3?'winner':x.finished?'review':x.at-x.streak.since>=HOLD?'checks':'holding'
      }))};
  }
  return {tick,board};
}
