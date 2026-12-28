#!/usr/bin/env bash
# Local three-bank Rayls Private Network: send one Enygma payment A -> B, then search every chain.
# WARNING: if the chains are not producing blocks, this deletes and reinstalls the stack in ~/rayls-pn.
# The CLI binary must already be at ~/rayls-pn/rayls (see README).
R=$(cd "$(dirname "$0")/.." && pwd); OUT=$R/out/rayls-payment-and-search.txt; W=/parfin/rayls-privacy-contracts
C=rayls-pn-contracts-1; B=0x70997970C51812dc3A010C7d01b50e0d17dc79C8; AMT=424217
mkdir -p "$R/out" ~/rayls-pn; : > "$OUT"
say(){ echo "$*" | tee -a "$OUT"; }
clean(){ grep --line-buffered -viE "private.?key|secret|password|mnemonic|postgres://" | tr '\r' '\n' | grep --line-buffered -vE '^.{0,4}[-\\|/].?$'; }
run(){ say "### $*"; timeout 300 docker exec $IDS -w $W $C npx hardhat "$@" 2>&1 | clean | tail -25 | tee -a "$OUT"; }
js(){ timeout 600 docker exec -w $W -e B=$B -e AMT=$AMT -e SA="$SA" -e FROM="$FROM" $C node -e "$1" 2>&1 | clean | tee -a "$OUT"; }
finish(){ echo "Output saved to $OUT"; exit; }

LIB='require("dotenv").config({quiet:true});const{JsonRpcProvider,Wallet,parseUnits}=require("ethers");
const P=n=>new JsonRpcProvider(process.env[n==="HUB"?"PNH_RPC_URL":"PRIVACY_NODE_"+n+"_RPC_URL"]);'
HEIGHTS="$LIB"'(async()=>{const o={};for(const n of ["A","B","C","HUB"])o[n]=await P(n).getBlockNumber();console.log(JSON.stringify(o));process.exit(0)})()'

say "Time (UTC): $(date -u +%FT%TZ)"
cd ~/rayls-pn
alive(){ H1=$(timeout 60 docker exec -w $W $C node -e "$HEIGHTS" 2>/dev/null | tail -1); sleep 20; H2=$(timeout 60 docker exec -w $W $C node -e "$HEIGHTS" 2>/dev/null | tail -1); say "start    $H1"; say "20s later $H2"; [ -n "$H2" ] && [ "$H1" != "$H2" ]; }
say "== 1/4 check the existing stack"
if ! alive; then
  say "== reinstall"
  ./rayls down -v >/dev/null 2>&1; docker compose down -v >/dev/null 2>&1; rm -f docker-compose.yaml .env
  ./rayls init --full --members 3 --no-blockscout --public-chain local 2>&1 | tee init.log
  say "== 2/4 check that chains produce blocks"
  alive || { say "STOPPED: chains are not producing blocks"; finish; }
fi
say "$(./rayls version 2>/dev/null | grep -i 'cli v')"
CID="$LIB"'(async()=>{for(const n of ["A","B","C"])console.log("-e PRIVACY_NODE_"+n+"_CHAIN_ID="+Number(await P(n).send("eth_chainId",[])));process.exit(0)})()'
IDS=$(docker exec -w $W $C node -e "$CID" | grep '^-e' | tr '\n' ' ')
say "chain id: $IDS"
SYM=U$(date +%H%M)

say "== 3/4 token and payment"
SA=$(docker exec -w $W $C node -e "$LIB"'console.log(new Wallet(process.env.PRIVATE_KEY_SYSTEM).address)' | tail -1)
say "sender=$SA receiver=$B"
run tokens:enygma:deploy --pn A --name $SYM --symbol $SYM
T=$(docker exec -w $W $C sh -c "grep ^TOKEN_${SYM}_ADDRESS= .env | tail -1 | cut -d= -f2" | tr -d "\"'")
[ -z "$T" ] && { say "STOPPED: token was not deployed"; finish; }
run tokens:register --pn A --token-address $T; sleep 15
run tokens:approve-last-pn --pn A; sleep 60
run submitTokenToHub --pn A --token-address $T; sleep 90
run tokens:approve-last-hub; sleep 60
run tokens:enygma:mint --pn A --symbol $SYM --to $SA --amount 1000003; sleep 30
grep -q "Minted 1000003" "$OUT" || { say "STOPPED: mint failed, payment not tested"; finish; }
FROM=$(docker exec -w $W $C node -e "$HEIGHTS" | tail -1)
say "blocks before sending: $FROM"
run tokens:enygma:send-cross --symbol $SYM --pnorigin A --pndest B --to $B --amount $AMT
grep -q "Transaction successful" "$OUT" || { say "STOPPED: send failed, search not run"; finish; }
sleep 150
run tokens:enygma:get-balance --symbol $SYM --pn B --address $B
run tokens:enygma:get-balance --symbol $SYM --pn A --address $SA

say "== 4/4 search each chain for the amount and addresses (since before sending)"
js "$LIB"'(async()=>{const from=JSON.parse(process.env.FROM);
const w=x=>x.toString(16).padStart(64,"0");
const need={"amount 424217":[w(BigInt(process.env.AMT)),w(parseUnits(process.env.AMT,18))],"receiver address":[process.env.B.slice(2)],"sender address":[process.env.SA.slice(2)]};
for(const n of ["HUB","C","B","A"]){const p=P(n);const end=await p.getBlockNumber();let blob="",txs=0;
 for(let i=from[n]+1;i<=end;i+=25){const ids=[];for(let j=i;j<Math.min(i+25,end+1);j++)ids.push(p.send("eth_getBlockByNumber",["0x"+j.toString(16),true]));
  for(const b of await Promise.all(ids)){for(const t of b.transactions){txs++;blob+=" "+t.from+" "+t.to+" "+t.input;const r=await p.send("eth_getTransactionReceipt",[t.hash]);for(const l of r.logs)blob+=" "+l.address+" "+l.topics.join(" ")+" "+l.data}}}
 blob=blob.toLowerCase();
 console.log("chain "+n+": blocks "+(from[n]+1)+"-"+end+", "+txs+" transactions | "+Object.entries(need).map(([k,v])=>k+"="+(v.some(s=>blob.includes(s.toLowerCase()))?"FOUND":"not found")).join(", "));}
process.exit(0)})().catch(e=>{console.log("FAILED",e.message.slice(0,200));process.exit(1)})'
say "Finished (UTC): $(date -u +%FT%TZ)"
finish
