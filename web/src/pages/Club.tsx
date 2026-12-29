import { useEffect, useState } from "react";
import { motion, AnimatePresence } from "motion/react";
import { useApi } from "../store";
import { Go, LinkButton, Tok } from "../ui/kit";
import { FlagI } from "../ui/icons";
import "./club.css";

type Entry = {
  address: string; symbol: string; name: string; image: string | null;
  cap: number; holders: number; liquidity: number | null; buys: number; sells: number;
  since: number; at: number; status: "holding" | "checks" | "review" | "winner";
};
type Race = { now: number; start: number; end: number; hold: number; target: number; stale: boolean; closed: boolean; rows: Entry[] };
const pad = (n: number) => String(n).padStart(2, "0");
function time(ms: number, long = false) {
  const s = Math.max(0, Math.ceil(ms / 1000));
  const short = pad(Math.floor(s / 60) % 60) + ":" + pad(s % 60);
  return long ? Math.floor(s / 86400) + "d " + pad(Math.floor(s / 3600) % 24) + ":" + short : short;
}
const amount = (n:number) => "$" + Math.floor(n).toLocaleString("en-US");
const date = (t:number) => new Date(t).toLocaleString(undefined,{month:"short",day:"numeric",hour:"numeric",minute:"2-digit",timeZoneName:"short"});

function Place({item, rank, now, race, paused}: { item?: Entry; rank: number; now: number; race: Race; paused: boolean }) {
  const num = <span className="club-no num">{pad(rank)}</span>;
  if (!item) return <li className="club-place">{num}<div className="club-row vacant">
    <span className="club-bud"><FlagI size={21}/></span>
    <span className="club-id">{race.closed ? "Unclaimed" : "Open spot"}</span>
    <span className="club-empty">{race.closed ? "Competition ended" : "Waiting for $50K"}</span><strong className="club-prize">$100</strong>
  </div></li>;
  const { status } = item;
  const done = status === "review" || status === "winner";
  const left = Math.max(0,item.since + race.hold - Math.min(now,race.end));
  const label = status === "winner" ? "Winner" : status === "review" ? "Under review" :
    paused || now-item.at>30000 ? "Updating…" : status === "checks" ? "Checking criteria" : left ? time(left) : "Confirming…";
  return <motion.li layout="position" transition={{type:"spring",stiffness:320,damping:34}} className="club-place"
    initial={{opacity:0,y:8}} animate={{opacity:1,y:0}} exit={{opacity:0}}>
    {num}
    <Go className="club-row occupied" to={"/t/"+item.address}>
      <Tok size={46} src={item.image} sym={item.symbol}/>
      <span className="club-id"><b className="cut">{item.symbol}</b><small className="cut">{item.name}</small></span>
      <span className="club-value num">{amount(item.cap)}<small>{done ? "Cap at finish" : "Market cap"}</small></span>
      <span className="club-clock num">
        <span>{label}</span><small>{done ? "30 min held" : status==="checks" ? "30 min held" : "remaining"}</small>
        <i><i style={{width:(done ? 100 : 100*(1-left/race.hold))+"%"}}/></i>
      </span>
      <strong className="club-prize">{rank<=3 ? "$100" : "In line"}</strong>
    </Go>
  </motion.li>;
}

export default function Club() {
  const {data, error, reload} = useApi<Race>("/api/club", 3000);
  const [clock, setClock] = useState(0);
  useEffect(() => {
    if (!data) return;
    const start = performance.now();
    const update = () => setClock(data.now + performance.now()-start);
    update();
    const id = setInterval(update, 250);
    return () => clearInterval(id);
  }, [data]);
  useEffect(() => {
    const visible = () => { if (!document.hidden) reload(); };
    document.addEventListener("visibilitychange", visible);
    return () => document.removeEventListener("visibilitychange", visible);
  }, [reload]);
  const now = data ? Math.max(data.now,clock) : 0;
  const paused = !!error || !!data?.stale || !!data && now-data.now>15000;
  const won = data?.rows.filter(x => x.status==="winner").length === 3;
  const closed = !!data && (now >= data.end || data.closed);
  const first = data?.rows.slice(0,3) ?? [];
  return <main className="wrap club">
    <section className="club-hero">
      <div className="club-picture" aria-hidden="true">
        <img src="/real/parrot.webp" alt=""/><img src="/real/cup-gold.webp" alt=""/><img src="/real/lily-violet.webp" alt=""/>
      </div>
      <div className="club-lead">
        <div className="club-line num">{!data ? "7-day launch competition" : closed || won ? "Competition closed" :
          <><i/>Ends in {time(data.end-now,true)}</>}</div>
        <h1 className="disp">$50K Club</h1>
        <p>Hold a $50,000 market cap for 30 straight minutes. The first three qualifying projects win <b>$100 each.</b></p>
        {!closed && !won && <LinkButton kind="main" to="/launch">Launch a coin</LinkButton>}
      </div>
    </section>
    <div className="club-heading">
      <h2>Leaderboard</h2>
      <span role="status">{!data ? "" : closed || won ? "Final standings" : paused ? "Updating standings…" : <><i/> Live</>}</span>
    </div>
    {error ? <p role="alert">Standings could not refresh. <button onClick={reload} className="underline">Retry</button></p> : null}
    {data ? <>
      <ol className="club-table">
        <AnimatePresence initial={false} mode="popLayout">
          {[0,1,2].map(i=><Place key={first[i]?.address ?? i} item={first[i]} rank={i+1} race={data} now={now} paused={paused}/>)}
        </AnimatePresence>
      </ol>
      {data.rows.length>3 && <><h3>Next in line</h3><ol start={4} className="club-table">
        {data.rows.slice(3).map((item,i)=><Place key={item.address} item={item} rank={i+4} race={data} now={now} paused={paused}/>)}
      </ol></>}
    </> : !error && <p className="bone h-32" aria-label="Loading standings"/>}
    <p className="club-footnote">Rank follows the start of each uninterrupted hold. A drop below $50K before completion resets the clock and moves the next project up. POSY verifies results before awarding prizes.</p>
    <div className="club-rules">
      <section><h3>How to enter</h3><p>Launch on POSY during the competition. Choose <b>Coin against many</b> and pair with <b>3 or more tokens</b>, up to 12. Mix stocks, crypto, memecoins and baskets.</p>
      {data && <p>{date(data.start)} – {date(data.end)}</p>}</section>
      <section><h3>How to qualify</h3><p>Complete the hold before the deadline with at least $2,500 in liquidity, 20 unique holders and genuine buys and sells. Artificial volume and manipulation disqualify a project.</p></section>
      <section><h3>What winners get</h3><p>Each winner gets $100, a verified badge, a seven-day Hall of Fame pin and a shoutout on X. Total cash prizes are $300.</p></section>
    </div>
  </main>;
}
