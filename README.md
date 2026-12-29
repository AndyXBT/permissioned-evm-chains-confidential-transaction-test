# Confidential transactions on EVM chains for institutions: test scripts and results

Companion repository for the article *Which EVM chains offer confidential transactions for institutions?* It records what was run, what came out, and what was not tested.

Written for The Rail, the Rayls community program. All tests used local networks and test values.

## Results

| Test | Setup | What was observed | Output |
|---|---|---|---|
| Rayls Private Network, Enygma transfer | 3 bank chains and a Hub, CLI v2.1.0 | Bank A 1,000,003 → 575,786, Bank B 424,217. Amount and receiving address not found on the Hub; Bank C's chain had no transactions | [search](results/rayls/payment-and-search.txt), [balance](results/rayls/receiver-balance.txt) |
| Rayls sender, customer account | Fresh account on Bank A pays 737,373 | The account address was not found on the Hub, including its whole history. This does not show that the sending bank is hidden | [output](results/rayls/sender-privacy.txt) |
| Rayls token freeze | Same setup | With the token frozen for Bank A its payment was refused; it worked again after unfreezing. Delivered amounts appeared in the operator's governance database | [output](results/rayls/stop-and-operator.txt) |
| Paladin node stopped | Paladin 1.0.0 | Noto payment waited for the notary; Zeto payment succeeded without the issuer | [output](results/paladin/stop-node.txt) |
| Paladin Noto, third-party notary | Paladin 1.0.0, 3 nodes | The notary read the amount and the sender's change | [output](results/paladin/noto-third-party-notary.txt) |
| Paladin Zeto_AnonNullifier | Paladin 1.0.0, 3 nodes | The issuer could read neither the amount nor the change | [output](results/paladin/zeto-third-party-issuer.txt) |
| Paladin Noto, bystander | Notary and sender on one node | An uninvolved node had a receipt but not the contents | [output](results/paladin/noto-notary-is-sender.txt) |
| Prividium Core access rules | Commit 4f1347d in front of Besu 26.7.0 | Rules held through the proxy and did not apply to direct node access | script in [prividium/](prividium/), no saved raw output |

## Run it

The scripts were written for a 4-core GitHub Codespace. New runs write to `out/`, so the recorded results are not overwritten.

**Paladin**

```bash
bash paladin/setup.sh
npm ci
node paladin/noto-third-party-notary.js
node paladin/zeto-third-party-issuer.js
bash paladin/stop-test.sh   # removes the Rayls stack and stops a Paladin node
```

**Rayls Private Network** (remove the Paladin cluster first to free memory: `kind delete cluster --name paladin`)

```bash
mkdir -p ~/rayls-pn && curl -fL https://cli.rayls.com/rayls-linux-amd64 -o ~/rayls-pn/rayls && chmod +x ~/rayls-pn/rayls
bash rayls/private-payment.sh
bash rayls/receiver-balance.sh
bash rayls/stop-and-operator.sh
bash rayls/sender-privacy.sh
```

The script installs with `--public-chain local`. It deletes and reinstalls the stack in `~/rayls-pn` if the chains are not producing blocks. The CLI and its images are not pinned here, so later versions may behave differently.

**Prividium**

Needs Node 22, pnpm, PostgreSQL, Java 25, a built [prividium-core](https://github.com/matter-labs/prividium-core) checkout at commit 4f1347d and Besu 26.7.0.

```bash
cd prividium && npm ci
PRIVIDIUM_DIR=/path/to/prividium-core BESU_HOME=/path/to/besu-26.7.0 bash run.sh
```

The script expects a local PostgreSQL with user and password `postgres`, and it drops and recreates a database named `probe`.

## Reading the raw output

The recorded outputs were produced before the scripts were translated, so they contain Indonesian labels. They are left unchanged.

| In the output | Meaning |
|---|---|
| `ADA` / `ada` / `YA` | found / yes |
| `tidak`, `tidak ada` | not found / no |
| `nilai` | amount |
| `alamat penerima` / `pengirim` | receiver / sender address |
| `blok`, `transaksi` | blocks, transactions |
| `saldo` | balance |
| `nilaiTransferTerbaca` | transfer amount readable |

## Limits

- All nodes ran on machines controlled by one person, so this shows where data appeared, not security between organisations.
- Each successful scenario was run once. Searches looked for plain values in transactions and logs, not other encodings, and no cryptography or code was audited.
- Not tested: a notary that refuses a payment, freezing on other options, whether the sending bank is hidden in Rayls, and ZKsync OS.
- Rayls CLI v2.1.0 needed `--public-chain local` and a governance database password fix ([pending upstream](https://github.com/raylsnetwork/rayls-sovereign-cli/pull/7)).
- After translation and path changes, the earlier scripts were syntax-checked but not run again. The versions that produced the results are in the git history.
- The Besu access-control results mentioned in related writing have no scripts in this repository.

`results/troubleshooting/` keeps the logs of failed attempts.
