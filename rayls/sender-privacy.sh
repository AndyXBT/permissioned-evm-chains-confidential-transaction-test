#!/usr/bin/env bash
# Rayls Private Network: is the SENDER visible on the shared Hub?
# Bank A pays from a fresh customer account, not from the system key.
# Frees memory by deleting the Paladin kind cluster; reinstalls Rayls if needed.
R=$(cd "$(dirname "$0")/.." && pwd); OUT=$R/results/rayls/sender-privacy.txt; W=/parfin/rayls-privacy-contracts
C=rayls-pn-contracts-1; B=0x70997970C51812dc3A010C7d01b50e0d17dc79C8
mkdir -p "$R/results/rayls"; : > "$OUT"
say(){ echo "$*" | tee -a "$OUT"; }
clean(){ grep --line-buffered -viE "private.?key|secret|password|mnemonic|postgres://" | tr '\r' '\n' | grep --line-buffered -vE '^.{0,4}[-\\|/].?$'; }
run(){ say "### $*"; timeout 300 docker exec $IDS -w $W $C npx hardhat "$@" 2>&1 | clean | grep -vE "^ +at " | cut -c1-300 | tail -14 | tee -a "$OUT"; }
finish(){ say "Finished (UTC): $(date -u +%FT%TZ)"; cd "$R" && git add results rayls && git commit -qm "rayls sender privacy test" && git push -q && echo "=== RESULTS PUSHED TO GITHUB ==="; exit; }
LIB='require("dotenv").config({quiet:true});const{JsonRpcProvider,Wallet,Contract,formatUnits,id,zeroPadValue}=require("ethers");
const P=n=>new JsonRpcProvider(process.env[n==="HUB"?"PNH_RPC_URL":"PRIVACY_NODE_"+n+"_RPC_URL"]);'
node_(){ timeout 120 docker exec $IDS -e SYM="$SYM" -e B=$B -e T="$T" -w $W $C node -e "$LIB$1" 2>&1 | clean; }
HEIGHTS='(async()=>{const o=[];for(const n of ["A","B","C","HUB"])o.push(await P(n).getBlockNumber());console.log(o.join(" "));process.exit(0)})()'
CID='(async()=>{for(const n of ["A","B","C"])console.log("-e PRIVACY_NODE_"+n+"_CHAIN_ID="+Number(await P(n).send("eth_chainId",[])));process.exit(0)})()'
BALB='(async()=>{const p=P("B");const logs=await p.getLogs({fromBlock:0,toBlock:"latest",topics:[id("Transfer(address,address,uint256)"),null,zeroPadValue(process.env.B,32)]});let out="0.0";
for(const l of logs){const t=new Contract(l.address,["function balanceOf(address) view returns (uint256)","function symbol() view returns (string)"],p);try{if(await t.symbol()===process.env.SYM){out=formatUnits(await t.balanceOf(process.env.B),18);break}}catch{}}
console.log("Bank B balance:",out);process.exit(0)})()'
balances(){ say "$(node_ "$BALB" | tail -1)"; say "Bank A $(docker exec $IDS -w $W $C npx hardhat tokens:enygma:get-balance --symbol $SYM --pn A --address $SA 2>&1 | grep -ai balance | tail -1)"; }
send(){ run tokens:enygma:send-cross --symbol $SYM --pnorigin A --pndest B --to $B --amount $1; sleep 150; balances; }

kind delete cluster --name paladin >/dev/null 2>&1
cd ~/rayls-pn || exit 1
IDS=""; SYM=""; T=""
say "Time (UTC): $(date -u +%FT%TZ)"
docker compose up -d >/dev/null 2>&1; sleep 30
H1=$(node_ "$HEIGHTS" | tail -1); sleep 20; H2=$(node_ "$HEIGHTS" | tail -1); say "blocks: $H1 -> $H2"
if [ -z "$H2" ] || [ "${H1% *}" = "${H2% *}" ]; then
  say "== chains stalled: reinstalling"
  ./rayls down -v >/dev/null 2>&1; docker compose down -v >/dev/null 2>&1; rm -f docker-compose.yaml .env
  ./rayls init --full --members 3 --no-blockscout --public-chain local 2>&1 | tee init.log
fi
say "$(./rayls version 2>/dev/null | grep -i 'cli v')"

IDS=$(node_ "$CID" | grep '^-e' | tr '\n' ' '); say "chain ids: $IDS"
SYM=P$(date +%H%M)
SA=$(node_ 'console.log(new Wallet(process.env.PRIVATE_KEY_SYSTEM).address)' | tail -1)
# fresh demo accounts; the customer key is never printed or saved
NEW=$(docker exec -w $W $C node -e 'const{Wallet}=require("ethers");const a=Wallet.createRandom(),b=Wallet.createRandom();console.log(a.privateKey,a.address,b.address)')
read -r KEY SENDER B <<< "$NEW"
[ -z "$B" ] && { say "STOPPED: could not create accounts"; finish; }
say "system account=$SA"; say "customer (sender)=$SENDER"; say "receiver=$B"

say "== token $SYM"
run tokens:enygma:deploy --pn A --name $SYM --symbol $SYM
T=$(docker exec -w $W $C sh -c "grep ^TOKEN_${SYM}_ADDRESS= .env | tail -1 | cut -d= -f2" | tr -d "\"'")
[ -z "$T" ] && { say "STOPPED: token not deployed"; finish; }
run tokens:register --pn A --token-address $T; sleep 15
run tokens:approve-last-pn --pn A; sleep 60
run submitTokenToHub --pn A --token-address $T; sleep 90
run tokens:approve-last-hub; sleep 60
run tokens:enygma:mint --pn A --symbol $SYM --to $SENDER --amount 1000003; sleep 45
grep -q "Minted 1000003" "$OUT" || { say "STOPPED: mint failed"; finish; }
FROM=$(node_ "$HEIGHTS" | tail -1); say "blocks before sending (A B C HUB): $FROM"

say "== customer pays 737373"
SYS_IDS=$IDS; IDS="$SYS_IDS -e PRIVATE_KEY_SYSTEM=$KEY"
run tokens:enygma:send-cross --symbol $SYM --pnorigin A --pndest B --to $B --amount 737373
IDS=$SYS_IDS; sleep 150
grep -q "Transaction successful" "$OUT" || { say "STOPPED: send failed, search not run"; finish; }
grep -qi "Signer address: $SENDER" "$OUT" || { say "STOPPED: payment was not signed by the customer account"; finish; }
BAL=$(node_ "$BALB" | tail -1); say "$BAL"
echo "$BAL" | grep -q "737373" || { say "STOPPED: payment did not arrive"; finish; }

say "== search"
timeout 900 docker exec -e FROM="$FROM" -e S=$SENDER -e B=$B -w $W $C node -e "$LIB"'
(async()=>{const from=process.env.FROM.split(" ").map(Number);const w=x=>x.toString(16).padStart(64,"0");
const need={"customer address":[process.env.S.slice(2)],"receiver address":[process.env.B.slice(2)],"amount 737373":[w(737373n),w(737373n*10n**18n)]};
async function scan(n,start){const p=P(n),end=await p.getBlockNumber();let blob="",txs=0;
 for(let i=start;i<=end;i+=25){const ids=[];for(let j=i;j<Math.min(i+25,end+1);j++)ids.push(p.send("eth_getBlockByNumber",["0x"+j.toString(16),true]));
  for(const b of await Promise.all(ids))for(const t of b.transactions){txs++;blob+=" "+t.from+" "+t.to+" "+t.input;const r=await p.send("eth_getTransactionReceipt",[t.hash]);for(const l of r.logs)blob+=" "+l.address+" "+l.topics.join(" ")+" "+l.data}}
 blob=blob.toLowerCase();
 console.log("chain "+n+": blocks "+start+"-"+end+", "+txs+" transactions | "+Object.entries(need).map(([k,v])=>k+"="+(v.some(s=>blob.includes(s.toLowerCase()))?"FOUND":"not found")).join(", "))}
await scan("HUB",from[3]+1);await scan("C",from[2]+1);await scan("A",from[0]+1);await scan("B",from[1]+1);
console.log("-- whole Hub history, including token setup and mint");await scan("HUB",0);process.exit(0)})().catch(e=>{console.log("FAILED",e.message.slice(0,200));process.exit(1)})' 2>&1 | clean | tee -a "$OUT"
finish
