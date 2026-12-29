// Private, operator-only review. Run on the API host with filesystem access to its local SQLite database.
// node club-review.mjs list | node club-review.mjs approve|reject 0x...
// Only changes the board. It never sends funds or touches a wallet.
import { DatabaseSync } from "node:sqlite";
import { existsSync } from "node:fs";
import {rank} from "./club.mjs";
const dbFile = process.env.DB ?? new URL("./posy.db", import.meta.url);
if (!existsSync(dbFile)) throw Error("Set DB to the active POSY database");
const db = new DatabaseSync(dbFile);
const [action = "list", address] = process.argv.slice(2);
db.exec("PRAGMA busy_timeout=3000; BEGIN IMMEDIATE");
try {
  const rows = rank(db.prepare("SELECT data,decision FROM club_run").all()
    .map(x=>({...JSON.parse(x.data),decision:x.decision,rejected:x.decision==="rejected"})));
  if(action==="list"){
    console.table(rows.map((x,i)=>({place:i+1,address:x.address,symbol:x.symbol,cap:x.cap,
      holders:x.holders,liquidity:x.liquidity,buys:x.buys,sells:x.sells,since:new Date(x.streak.since).toISOString(),
      status:x.decision ?? (x.finished?"pending review":"holding")})));
  }else{
    const i=rows.findIndex(x=>x.address===address?.toLowerCase());
    if (i<0 || !["approve","reject"].includes(action)) throw Error("Expected an active coin address and approve or reject");
    const x=rows[i];
    if(x.decision) throw Error("Already reviewed");
    if(action==="approve" && (!x.finished || i>=3)) throw Error("Only a completed top-three hold can be approved");
    const now=Date.now(), decision=action==="approve"?"approved":"rejected";
    db.prepare("UPDATE club_run SET decision=?, reviewed=? WHERE coin=?").run(decision,now,x.address);
    db.prepare("INSERT INTO club_event VALUES(?,?,?,?)").run(x.address,now,decision,JSON.stringify(x));
    console.log(x.address,decision);
  }
  db.exec("COMMIT");
} catch(e) { db.exec("ROLLBACK"); throw e; } finally {db.close();}
