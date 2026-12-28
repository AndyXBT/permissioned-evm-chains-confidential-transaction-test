export JAVA_HOME=$(ls -d /usr/lib/jvm/java-25*|head -1)
P=$(cd "$(dirname "$0")" && pwd)
: "${PRIVIDIUM_DIR:?set to a prividium-core checkout}" "${BESU_HOME:?set to an unpacked Besu 26.7.0}"
A=$PRIVIDIUM_DIR/apps/permissions-api
[ -d $P/net ] || $BESU_HOME/bin/besu operator generate-blockchain-config --config-file=$P/qbft.json --to=$P/net --private-key-file-name=key
service postgresql start >/dev/null
su postgres -c "psql -q -c 'drop database if exists probe with (force)' -c 'create database probe'"
rm -rf $P/data
$BESU_HOME/bin/besu --data-path=$P/data --genesis-file=$P/net/genesis.json --node-private-key-file=$(ls $P/net/keys/*/key) --rpc-http-enabled --rpc-http-api=ETH,NET,WEB3 --min-gas-price=0 --discovery-enabled=false --data-storage-format=FOREST >$P/besu.log 2>&1 & B=$!
cd $A
sed -e 's#^DATABASE_URL=.*#DATABASE_URL=postgres://postgres:postgres@localhost:5432/probe#' -e 's#^SEQUENCER_RPC_URL=.*#SEQUENCER_RPC_URL=http://localhost:8545#' -e 's#^TARGET_CHAIN_TYPE=.*#TARGET_CHAIN_TYPE=besu#' -e 's#^AUTH_METHODS=.*#AUTH_METHODS=crypto_native#' -e 's#^SIWE_CHAIN_ID=.*#SIWE_CHAIN_ID=1337#' -e 's#^FAUCET_ENABLED=.*#FAUCET_ENABLED=false#' -e 's#^LOG_LEVEL=.*#LOG_LEVEL=warn#' .env.example > .env
for i in $(seq 40); do curl -s localhost:8545 -X POST -d '{"jsonrpc":"2.0","id":1,"method":"eth_blockNumber","params":[]}' -H 'content-type: application/json' >/dev/null && break; sleep 1; done
(pnpm db:migrate && pnpm db:seed) >$P/mig.log 2>&1 || tail $P/mig.log
node_modules/.bin/tsx src/main.ts >$P/api.log 2>&1 & S=$!
[ -f src/main.ts ] || echo nomain
for i in $(seq 40); do curl -s localhost:8000/rpc >/dev/null && break; sleep 1; done
cd $P && timeout 120 node probe.mjs; echo exit $?
kill $B; pkill -f "src/main.ts"; true
