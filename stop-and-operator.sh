#!/usr/bin/env bash
# Rayls Private Network: (1) can the operator stop a payment by freezing the token?
# (2) do the payment amounts appear in the operator's governance database?
# Needs the stack from private-payment.sh in ~/rayls-pn (reinstalls it if the chains have stalled).
R=$(cd "$(dirname "$0")/.." && pwd); OUT=$R/results/rayls/stop-and-operator.txt; W=/parfin/rayls-privacy-contracts
C=rayls-pn-contracts-1; B=0x70997970C51812dc3A010C7d01b50e0d17dc79C8
mkdir -p "$R/results/rayls"; : > "$OUT"
say(){ echo "$*" | tee -a "$OUT"; }
clean(){ grep --line-buffered -viE "private.?key|secret|password|mnemonic|postgres://" | tr '\r' '\n' | grep --line-buffered -vE '^.{0,4}[-\\|/].?$'; }
run(){ say "### $*"; timeout 300 docker exec $IDS -w $W $C npx hardhat "$@" 2>&1 | clean | grep -vE "^ +at " | cut -c1-300 | tail -14 | tee -a "$OUT"; }
finish(){ say "Finished (UTC): $(date -u +%FT%TZ)"; cd "$R" && git add results rayls && git commit -qm "rayls stop and operator test" && git push -q && echo "=== RESULTS PUSHED TO GITHUB ==="; exit; }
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

say "== apply moderator workaround for governance services (CLI PR #7)"
docker compose exec -T postgres psql -U governance -d governance -c "ALTER USER governance PASSWORD 'dev-only-not-a-secret';" 2>&1 | tail -1 | tee -a "$OUT"
docker compose restart governance-api governance-listener governance-flagger >/dev/null 2>&1; sleep 60
docker compose ps -a --format 'table {{.Service}}\t{{.Status}}' | grep -E "SERVICE|governance" | tee -a "$OUT"

IDS=$(node_ "$CID" | grep '^-e' | tr '\n' ' '); say "chain ids: $IDS"
CHAIN_A=$(echo "$IDS" | grep -oE "NODE_A_CHAIN_ID=[0-9]+" | cut -d= -f2)
SYM=S$(date +%H%M)
SA=$(node_ 'console.log(new Wallet(process.env.PRIVATE_KEY_SYSTEM).address)' | tail -1)

say "== token $SYM"
run tokens:enygma:deploy --pn A --name $SYM --symbol $SYM
T=$(docker exec -w $W $C sh -c "grep ^TOKEN_${SYM}_ADDRESS= .env | tail -1 | cut -d= -f2" | tr -d "\"'")
[ -z "$T" ] && { say "STOPPED: token not deployed"; finish; }
run tokens:register --pn A --token-address $T; sleep 15
run tokens:approve-last-pn --pn A; sleep 60
run submitTokenToHub --pn A --token-address $T; sleep 90
run tokens:approve-last-hub; sleep 60
run tokens:enygma:mint --pn A --symbol $SYM --to $SA --amount 1000003; sleep 30
RID=$(node_ '(async()=>{const t=new Contract(process.env.T,["function resourceId() view returns (bytes32)"],P("A"));console.log(await t.resourceId());process.exit(0)})()' | grep -oE "^0x[0-9a-f]{64}" | tail -1)
say "resourceId: $RID"
[ -z "$RID" ] && { say "STOPPED: no resourceId"; finish; }

say "== A. payment before freeze (111111)"
send 111111
grep -q "Bank B balance: 111111" "$OUT" || { say "STOPPED: baseline payment did not arrive, freeze not tested"; finish; }
say "== B. operator freezes the token for Bank A, then Bank A pays 222222"
run freeze-token --participants $CHAIN_A --resource-id $RID; sleep 90
send 222222
say "== C. operator unfreezes, then Bank A pays 333333"
run unfreeze-token --participants $CHAIN_A --resource-id $RID; sleep 90
send 333333

say "== D. operator view: rows in the governance database containing each value"
sleep 60
docker compose exec -T postgres pg_dump -U governance -d governance --data-only 2>/dev/null > /tmp/gov.sql
say "dump lines: $(wc -l < /tmp/gov.sql)"
for v in 111111 222222 333333 ${B#0x}; do
  say "value $v:"
  awk -v a="$v" -v w="${v}000000000000000000" 'BEGIN{a=tolower(a)} /^COPY /{t=$2;next} /^\\\./{t="";next} t!=""{l=tolower($0); if (l ~ ("(^|[^0-9a-f])" a "([^0-9a-f]|$)") || index(l,w)) n[t]++} END{for(k in n){print "  " k ": " n[k] " rows"; f=1} if(!f)print "  not found"}' /tmp/gov.sql | tee -a "$OUT"
done
rm -f /tmp/gov.sql
finish
